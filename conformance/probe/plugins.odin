package main

import "pm:model"
import "pm:state"
import "pm:transform"

// Native translations of the three fixture plugins in state/test/test-state.ts.
// They provide the callbacks; configuration, filtering, append order,
// field persistence, lookup, and metadata ownership use the normal core API.
Fixture_Plugin :: struct {
	key, kind: string,
}

Plugin_Edit :: struct {
	steps: []transform.Wire_Step,
	snapshot: state.Wire_State,
	meta: map[string]bool,
}

fixture_plugins :: proc(specs: []Fixture_Plugin) -> []state.Plugin {
	out := make([]state.Plugin, len(specs))
	for spec, i in specs {
		p := &out[i]
		p.key = spec.key
		switch spec.kind {
		case "count":
			p.init = proc(_: ^state.Plugin, _: state.State) -> rawptr {
				return new_clone(0)
			}
			p.apply = proc(_: ^state.Plugin, _: state.Transaction, v: rawptr, _: state.State, _: state.State) -> rawptr {
				return new_clone((^int)(v)^ + 1)
			}
			p.to_value = proc(_: ^state.Plugin, v: rawptr) -> model.Attr_Value {
				return (^int)(v)^
			}
			p.from_value = proc(_: ^state.Plugin, v: model.Attr_Value, _: state.State) -> rawptr {
				n, _ := v.(int)
				return new_clone(n)
			}
			p.props = make(map[string]state.Plugin_Prop)
			p.props["testProp"] = proc(self: ^state.Plugin, _: rawptr) -> rawptr {
				return self
			}
		case "filterAppend":
			p.filter = proc(_: ^state.Plugin, tr: state.Transaction, _: state.State) -> bool {
				_, filtered := state.get_meta(tr, "filtered")
				return !filtered
			}
			p.append_transactions = proc(
				_: ^state.Plugin,
				trs: []state.Transaction,
				_: state.State,
				new_state: state.State,
			) -> (state.Transaction, bool) {
				if _, should_append := state.get_meta(trs[len(trs) - 1], "append"); !should_append {
					return {}, false
				}
				tr := state.transaction(new_state)
				ok := state.insert_text(&tr, "A")
				return tr, ok
			}
		case "appendY":
			p.append_transactions = proc(
				_: ^state.Plugin,
				_: []state.Transaction,
				_: state.State,
				new_state: state.State,
			) -> (state.Transaction, bool) {
				tr := state.transaction(new_state)
				ok := state.insert_text(&tr, "Y")
				return tr, ok
			}
		}
	}
	return out
}

plugin_result :: proc(schema: model.Schema, request: Request) {
	base, ok := state.read_state(schema, request.state)
	if !ok {
		emit("invalid state")
		return
	}
	cur, configured := state.configure(base, fixture_plugins(request.plugins))
	if !configured {
		emit("invalid configuration")
		return
	}
	cur = state.read_plugin_fields(cur, request.fieldNames, request.fieldValues)
	if request.reconfigure {
		cur, _ = state.configure(cur, fixture_plugins(request.nextPlugins))
	}
	count := 0
	root := false
	for edit in request.edits {
		tr := state.transaction(cur)
		for wire in edit.steps {
			step, parsed := transform.step_from_wire(wire)
			if !parsed || !state.add_step(&tr, step) {
				emit("rejected step")
				return
			}
		}
		next, valid := state.read_state(schema, edit.snapshot)
		if !valid {
			emit("invalid selection")
			return
		}
		tr.current.selection = next.selection
		for key, value in edit.meta {
			if value {
				state.set_meta(&tr, key, true)
			}
		}
		applied, accepted := state.apply_transactions(cur, tr)
		if !accepted {
			emit("rejected transaction")
			return
		}
		cur, count = applied.state, len(applied.transactions)
		root = false
		if count > 1 {
			if val, has := state.get_meta(applied.transactions[1], "appendedTransaction"); has {
				if ptr, is_tr := val.(^state.Transaction); is_tr {
					root = ptr == &applied.transactions[0]
				}
			}
		}
	}
	keys := make([]string, len(cur.plugins))
	fields := make(model.Attrs)
	for slot, i in cur.plugins {
		keys[i] = slot.spec.key
		found := state.plugin_slot(cur, slot.spec.key)
		if found.field != nil {
			fields[slot.spec.key] = (^int)(found.field)^
		}
	}
	emit(struct {
		state: state.Wire_State,
		keys: []string,
		fields, serialized: model.Attrs,
		count: int,
		root: bool,
	} {
		state.wire_state(cur),
		keys,
		fields,
		state.write_plugin_fields(cur, request.outputNames),
		count,
		root,
	})
}
