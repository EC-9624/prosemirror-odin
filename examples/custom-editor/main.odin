package main

import "pm:commands"
import "pm:history"
import "pm:model"
import "pm:state"
import "core:fmt"
import "core:mem/virtual"
import "core:slice"

@(private = "file", rodata)
callout_attrs_spec := [?]model.Attribute_Spec{{name = "tone", types = model.Attr_Kinds{.String}}}

@(private = "file", rodata)
custom_mark_names := [?]string{"highlight"}

Stamp_Config :: struct {
	suffix: string,
}

build_schema :: proc() -> model.Schema {
	default_callout := make(model.Attrs)
	default_callout["tone"] = "info"
	types := slice.clone(
		[]model.Content_Type {
			{name = "doc", content = "block+", flags = model.Node_Flags{.No_Marks}},
			{name = "paragraph", group = "block", content = "inline*"},
			{
				name = "callout",
				group = "block",
				content = "paragraph+",
				flags = model.Node_Flags{.Defining, .No_Marks},
				default_attrs = default_callout,
				attributes = callout_attrs_spec[:],
			},
			{name = "text", group = "inline", flags = model.Node_Flags{.Inline, .Leaf}},
		},
	)
	marks := slice.clone([]model.Mark_Rule{{name = "highlight", excludes = "highlight"}})
	schema, ok := model.compile_schema(types, slice.clone(custom_mark_names[:]), marks)
	assert(ok)
	return schema
}

audit_plugin :: proc(keys: ^state.Plugin_Keys, cfg: ^Stamp_Config) -> state.Plugin {
	return state.create_plugin(
		keys,
		{
			key = state.plugin_key(keys, "audit"),
			user_data = cfg,
			init = proc(_: ^state.Plugin, _: state.State) -> rawptr {return new_clone(0)},
			apply = proc(_: ^state.Plugin, tr: state.Transaction, prev: rawptr, _, _: state.State) -> rawptr {
				return new_clone((^int)(prev)^ + 1) if len(tr.steps) > 0 else prev
			},
			append_transactions = proc(
				self: ^state.Plugin,
				unseen: []state.Transaction,
				_, next: state.State,
			) -> (state.Transaction, bool) {
				if _, stamp := state.get_meta(unseen[len(unseen) - 1], "stamp"); !stamp {
					return {}, false
				}
				tr := state.transaction(next)
				return tr, state.insert_text(&tr, (^Stamp_Config)(self.user_data).suffix)
			},
		},
	)
}

dispatch :: proc(st: ^state.State, hist: ^history.History, tr: state.Transaction, time_ms: int) {
	defer free_all(context.temp_allocator)
	res, ok := state.apply_transactions(st^, tr)
	assert(ok && len(res.transactions) > 0)
	history.record(hist, res.transactions[0], time_ms)
	for app in res.transactions[1:] {
		history.record_appended(hist, app, res.transactions[0], time_ms)
	}
	st^ = res.state
}

main :: proc() {
	arena: virtual.Arena
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)
	defer free_all(context.temp_allocator)

	schema := build_schema()
	doc, valid := model.from_node(schema, {type = "doc", content = {{type = "paragraph"}}})
	assert(valid)
	base, ready := state.create_state(schema, doc, {anchor = 1, head = 1})
	assert(ready)

	keys := make(state.Plugin_Keys)
	cfg := Stamp_Config{suffix = "!"}
	plugin := audit_plugin(&keys, &cfg)
	st, configured := state.configure(base, {plugin})
	assert(configured)
	hist: history.History

	tr := state.transaction(st)
	ok := state.insert_text(&tr, "Heads up")
	assert(ok)
	state.set_meta(&tr, "stamp", true)
	dispatch(&st, &hist, tr, 100)

	tr = state.transaction(st)
	ok = state.set_selection(&tr, {anchor = 1, head = 9}) && commands.toggle_mark(&tr, "highlight")
	assert(ok)
	attrs := make(model.Attrs)
	attrs["tone"] = "warning"
	ok = commands.wrap_in(&tr, "callout", attrs)
	assert(ok)
	dispatch(&st, &hist, tr, 1000)

	edits := (^int)(state.plugin_slot(st, plugin.key).field)^
	fmt.printf("after edits (%d txns): %s\n", edits, model.node_debug(model.to_node(schema, st.doc)))

	for redo, i in ([2]bool{false, true}) {
		move_tr, moved := history.history_transaction(&hist, st, redo)
		assert(moved)
		dispatch(&st, &hist, move_tr, 1500 + i * 500)
		label := "after redo:" if redo else "after undo:"
		fmt.printf("%-22s %s\n", label, model.node_debug(model.to_node(schema, st.doc)))
	}
}
