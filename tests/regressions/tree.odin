package core_tests

import "pm:commands"
import pm_history "pm:history"
import "pm:model"
import "pm:schema_basic"
import pm_state "pm:state"
import b "../builders"
import "core:testing"
import "core:strings"

// A direct run edit patches both the UTF-16 position representation and the
// UTF-8 JSON view. Exercise every scalar boundary, from both ends, including
// end-of-paragraph typing and deletion of the entire run.
@(test)
run_splice_keeps_both_text_encodings_in_sync :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	text := "aé猫😀βz"
	doc, ok := model.from_node(schema, {type = "doc", content = {
		{type = "paragraph", content = {{type = "text", text = text}}},
		{type = "paragraph"},
	}})
	if !testing.expect(t, ok) { return }
	bytes := [?]int{0, 1, 3, 6, 10, 12, 13}
	units := [?]int{0, 1, 2, 3, 5, 6, 7}
	replacements := [?]string{"", "é🚲"}
	for a in 0..<len(bytes) {
		for b in a..<len(bytes) {
			for inserted in replacements {
				before, valid := pm_state.create_state(schema, doc, {units[b]+1, units[a]+1})
				if !testing.expect(t, valid) { return }
				tr := pm_state.transaction(before)
				if !testing.expect(t, pm_state.insert_text(&tr, inserted)) { return }
				after := tr.current.doc
				expect := strings.concatenate({text[:bytes[a]], inserted, text[bytes[b]:]})
				para := after.root.children[0]
				if len(expect) == 0 {
					testing.expect_value(t, len(para.children), 0)
				} else {
					testing.expect_value(t, para.value.content[0].text, expect)
					tokens := model.token_range(after, 1, para.size-1)
					cursor := 0
					testing.expect_value(t, model.read_children(schema, tokens, &cursor)[0].text, expect)
				}
				testing.expect(t, after.root.children[1] == doc.root.children[1])
				testing.expect_value(t, doc.root.children[0].value.content[0].text, string(text))
			}
		}
	}
}

@(test)
split_middle_paragraph_shares_unchanged_siblings :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	blocks := make([]model.Node, 5000)
	for &block in blocks {
		block = {type = "paragraph", content = {{type = "text", text = "abcd"}}}
	}
	doc, valid := model.from_node(schema, {type = "doc", content = blocks})
	if !testing.expect(t, valid && doc.root != nil) {
		return
	}
	middle :: 2500
	caret :: middle * 6 + 3
	state, ready := pm_state.create_state(schema, doc, {caret, caret})
	if !testing.expect(t, ready) {
		return
	}
	tr := pm_state.transaction(state)
	if !testing.expect(t, commands.split_block(&tr)) {
		return
	}
	after, applied := pm_state.apply_transaction(state, tr)
	if !testing.expect(t, applied && len(after.doc.root.children) == 5001) {
		return
	}
	shared := 0
	for old, i in doc.root.children {
		if i != middle && old == after.doc.root.children[i + int(i > middle)] {
			shared += 1
		}
	}
	testing.expect_value(t, shared, 4999)
	testing.expect_value(t, after.doc.root.children[middle].value.content[0].text, "ab")
	testing.expect_value(t, after.doc.root.children[middle + 1].value.content[0].text, "cd")
	testing.expect_value(t, after.selection, pm_state.text_selection(caret + 2, caret + 2))
	history: pm_history.History
	pm_history.record(&history, tr, 1)
	undo, undone := pm_history.history_transaction(&history, after, false)
	if !testing.expect(t, undone) {
		return
	}
	restored, ok := pm_state.apply_transaction(after, undo)
	if !testing.expect(t, ok) {
		return
	}
	testing.expect_value(t, restored.selection, state.selection)
	snapshots := [2]model.Document{doc, restored.doc}
	for snapshot in snapshots {
		testing.expect_value(t, len(snapshot.root.children), 5000)
		testing.expect_value(t, snapshot.root.children[middle].value.content[0].text, "abcd")
	}
}
