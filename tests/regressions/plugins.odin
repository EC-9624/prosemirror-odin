package core_tests

import "pm:model"
import "pm:schema_basic"
import pm_state "pm:state"
import b "../builders"
import "core:testing"

initial_count :: proc(_: ^pm_state.Plugin, state: pm_state.State) -> rawptr {
	return new_clone(0)
}
count_transactions :: proc(_: ^pm_state.Plugin, tr: pm_state.Transaction, field: rawptr, old, next: pm_state.State) -> rawptr {
	return new_clone((^int)(field)^ + 1)
}
filter_transaction :: proc(_: ^pm_state.Plugin, tr: pm_state.Transaction, state: pm_state.State) -> bool {
	_, filtered := pm_state.get_meta(tr, "filtered")
	return !filtered
}
append_text :: proc(_: ^pm_state.Plugin, unseen: []pm_state.Transaction, old, next: pm_state.State) -> (pm_state.Transaction, bool) {
	for tr in unseen {
		if _, should_append := pm_state.get_meta(tr, "append"); should_append {
			extra := pm_state.transaction(next)
			ok := pm_state.insert_text(&extra, "A")
			return extra, ok
		}
	}
	return {}, false
}

// Mirrors prosemirror-state/test/test-state.ts: messageCount and the
// filterTransaction/appendTransaction examples (filtered Y, appended XA).
@(test)
plugin_transactions :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	doc, _ := model.from_node(schema, {type = "doc", content = {{type = "paragraph"}}})
	base, _ := pm_state.create_state(schema, doc, {1, 1})
	plugins := []pm_state.Plugin {
		{key = "messageCount", init = initial_count, apply = count_transactions},
		{key = "transactionPlugin", filter = filter_transaction, append_transactions = append_text},
	}
	state, ok := pm_state.configure(base, plugins)
	testing.expect(t, ok)
	tr := pm_state.transaction(state)
	pm_state.insert_text(&tr, "Y")
	pm_state.set_meta(&tr, "filtered", true)
	result: pm_state.Applied
	result, ok = pm_state.apply_transactions(state, tr)
	testing.expect(t, ok && len(result.transactions) == 0)
	tr = pm_state.transaction(state)
	pm_state.insert_text(&tr, "X")
	pm_state.set_meta(&tr, "append", true)
	result, ok = pm_state.apply_transactions(state, tr)
	testing.expect(t, ok && len(result.transactions) == 2)
	testing.expect_value(t, model.to_node(schema, result.state.doc).content[0].content[0].text, "XA")
	testing.expect_value(t, (^int)(state.plugins[0].field)^, 0)
	testing.expect_value(t, (^int)(result.state.plugins[0].field)^, 2)
	retained, reconfigured := pm_state.configure(result.state, plugins[:1])
	testing.expect(t, reconfigured && retained.plugins[0].field == result.state.plugins[0].field)
	_, stale := pm_state.apply_transaction(retained, tr)
	testing.expect(t, !stale)
}
