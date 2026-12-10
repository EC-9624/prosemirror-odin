package state

import "../model"
import "core:fmt"

@(private = "file")
MAX_APPEND_TRANSACTIONS :: 500

Plugin_Keys :: map[string]int

plugin_key :: proc(keys: ^Plugin_Keys, name: string) -> string {
	n := keys^[name]
	keys^[name] = n + 1
	if n == 0 {
		return fmt.aprintf("%s$", name)
	}
	return fmt.aprintf("%s$%d", name, n)
}

Plugin_Prop :: proc(self: ^Plugin, args: rawptr) -> rawptr

call_prop :: proc(plugin: ^Plugin, name: string, args: rawptr = nil) -> rawptr {
	if fn := plugin.props[name]; fn != nil {
		return fn(plugin, args)
	}
	return nil
}

// Plugins own the type of their immutable field. Allocate retained field data
// with the state allocator. An appended transaction is based on new_state.
Plugin :: struct {
	key: string,
	user_data: rawptr,
	init: proc(self: ^Plugin, state: State) -> rawptr,
	apply: proc(self: ^Plugin, tr: Transaction, previous: rawptr, old_state, new_state: State) -> rawptr,
	filter: proc(self: ^Plugin, tr: Transaction, state: State) -> bool,
	append_transactions: proc(
		self: ^Plugin,
		unseen: []Transaction,
		old_state, new_state: State,
	) -> (Transaction, bool),
	props: map[string]Plugin_Prop,
	to_value: proc(self: ^Plugin, field: rawptr) -> model.Attr_Value,
	from_value: proc(self: ^Plugin, v: model.Attr_Value, state: State) -> rawptr,
}

// Use one key registry for plugins that may be configured together.
// A plugin gets its identity at construction and keeps it across states.
create_plugin :: proc(keys: ^Plugin_Keys, spec: Plugin) -> Plugin {
	plugin := spec
	if plugin.key == "" {
		plugin.key = plugin_key(keys, "plugin")
	}
	return plugin
}

Plugin_Slot :: struct {
	spec: Plugin,
	field: rawptr,
}

plugin_slot :: proc(state: State, key: string) -> ^Plugin_Slot {
	for &slot in state.plugins {
		if slot.spec.key == key {
			return &slot
		}
	}
	return nil
}

write_plugin_fields :: proc(state: State, names: map[string]string, allocator := context.allocator) -> model.Attrs {
	values := make(model.Attrs, allocator = allocator)
	for name, key in names {
		slot := plugin_slot(state, key)
		if slot != nil && slot.spec.to_value != nil {
			values[name] = slot.spec.to_value(&slot.spec, slot.field)
		}
	}
	return values
}

read_plugin_fields :: proc(state: State, names: map[string]string, values: model.Attrs) -> State {
	next := state
	next.plugins = make([]Plugin_Slot, len(state.plugins))
	copy(next.plugins, state.plugins)
	for name, key in names {
		slot := plugin_slot(next, key)
		if v, ok := values[name]; ok && slot != nil && slot.spec.from_value != nil {
			slot.field = slot.spec.from_value(&slot.spec, v, next)
		}
	}
	return next
}

configure :: proc(state: State, plugins: []Plugin) -> (State, bool) {
	return configure_fields(state, plugins, nil, nil)
}

@(private = "package")
configure_fields :: proc(
	state: State,
	plugins: []Plugin,
	names: map[string]string,
	values: model.Attrs,
) -> (State, bool) {
	for spec, i in plugins {
		if spec.key == "" {
			return state, false
		}
		for prev in plugins[:i] {
			if prev.key == spec.key {
				return state, false
			}
		}
	}
	next := state
	next.plugins = make([]Plugin_Slot, len(plugins))
	for spec, i in plugins {
		next.plugins[i] = Plugin_Slot {
			spec = spec,
		}
		slot := &next.plugins[i]
		found := false
		for previous in state.plugins {
			if previous.spec.key == spec.key {
				slot.field, found = previous.field, true
				break
			}
		}
		if !found && spec.from_value != nil {
			for field, key in names {
				if key != spec.key {
					continue
				}
				if value, present := values[field]; present {
					slot.field, found = spec.from_value(&slot.spec, value, next), true
					break
				}
			}
		}
		if !found && spec.init != nil {
			slot.field = spec.init(&slot.spec, next)
		}
	}
	return next, true
}

Applied :: struct {
	state: State,
	transactions: []Transaction,
}

@(private = "file")
allowed :: proc(state: State, tr: Transaction, except := -1) -> bool {
	for &slot, i in state.plugins {
		if i != except && slot.spec.filter != nil && !slot.spec.filter(&slot.spec, tr, state) {
			return false
		}
	}
	return true
}

@(private = "file")
apply_fields :: proc(state: State, tr: Transaction) -> State {
	next := tr.current
	next.plugins = make([]Plugin_Slot, len(state.plugins))
	for slot, i in state.plugins {
		next.plugins[i] = slot
		if slot.spec.apply != nil {
			next.plugins[i].field = slot.spec.apply(&next.plugins[i].spec, tr, slot.field, state, next)
		}
	}
	return next
}

apply_transactions :: proc(state: State, root: Transaction) -> (Applied, bool) {
	if !matches_before(state, root) {
		return {state = state}, false
	}
	if !allowed(state, root) {
		return {state = state}, true
	}
	next := apply_fields(state, root)
	log: [dynamic]Transaction
	append(&log, root)
	// Each plugin sees only new transactions. If a later plugin appends, an
	// earlier one runs again against the state it last observed.
	Seen :: struct {
		count: int,
		state: State,
	}
	seen := make([]Seen, len(state.plugins), context.temp_allocator)
	for &s in seen {
		s.state = state
	}
	root_ref: ^Transaction
	for {
		appended := false
		for &slot, i in state.plugins {
			hook := slot.spec.append_transactions
			if hook == nil || seen[i].count == len(log) {
				continue
			}
			tr, produced := hook(&slot.spec, log[seen[i].count:], seen[i].state, next)
			if produced && allowed(next, tr, i) {
				if !matches_before(next, tr) || len(log) >= MAX_APPEND_TRANSACTIONS {
					return {state = state}, false
				}
				if root_ref == nil {
					root_ref = new_clone(root, context.temp_allocator)
				}
				meta := make(map[string]Meta_Value)
				for key, value in tr.metadata {
					meta[key] = value
				}
				tr.metadata = meta
				tr.metadata["appendedTransaction"] = root_ref
				next = apply_fields(next, tr)
				append(&log, tr)
				appended = true
			}
			seen[i] = {len(log), next}
		}
		if !appended {
			break
		}
	}
	for i := 1; i < len(log); i += 1 {
		log[i].metadata["appendedTransaction"] = &log[0]
	}
	return {next, log[:]}, true
}
