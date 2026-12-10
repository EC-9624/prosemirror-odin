package core_tests

import "pm:history"
import "pm:model"
import "pm:schema_basic"
import pm_state "pm:state"
import "pm:transform"
import b "../builders"
import "core:testing"

@(test)
tree_typing_matches_replace_selection_across_mark_boundaries :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	fixture := b.doc(b.h2("untouched"), b.blockquote(b.p("ab", b.a("c😀d"), b.strong("ef"))), b.p("tail"))
	base, valid := model.from_node(schema, fixture.nodes[0])
	if !testing.expect(t, valid) {
		return
	}
	open := model.after_node(base, 0) + 1 // inside the blockquote
	// UTF-16: a b c [emoji:2] d e f. Compare deletes and replacements,
	// including the entire block, both link edges, and backwards selections.
	selections := []pm_state.Text_Selection{{6, 4}, {3, 6}, {7, 6}, {8, 3}, {9, 1}, {1, 3}}
	replacements := [?]string{"", "日😀"}
	for sel in selections {
		for text in replacements {
			global := pm_state.Text_Selection{open + sel.anchor, open + sel.head}
			before, ready := pm_state.create_state(schema, base, global)
			if !testing.expect(t, ready) {
				return
			}
			ref, edit := pm_state.transaction(before), pm_state.transaction(before)
			replacement: model.Slice
			node: [1]model.Node
			if text != "" {
				node[0] = {
					type = "text",
					text = text,
					marks = pm_state.input_marks(before),
				}
				replacement.content = node[:]
			}
			if !testing.expect(t, pm_state.insert_text(&edit, text) && pm_state.replace_selection(&ref, replacement)) {
				return
			}
			got := model.to_node(schema, edit.current.doc)
			want := model.to_node(schema, ref.current.doc)
			testing.expect(t, b.equal_nodes(got.content, want.content))
			testing.expect_value(t, edit.current.selection, ref.current.selection)
			edit_sm, edit_has := edit.current.stored_marks.?
			ref_sm, ref_has := ref.current.stored_marks.?
			testing.expect_value(t, edit_has, ref_has)
			if edit_has && ref_has {
				testing.expect_value(t, edit_sm.bits, ref_sm.bits)
				testing.expect(t, model.same_marks(edit_sm.styles, ref_sm.styles))
			}
			h: history.History
			history.record(&h, edit, 1)
			undo, undone := history.history_transaction(&h, edit.current, false)
			if !testing.expect(t, undone) {
				return
			}
			testing.expect_value(t, undo.current.selection, pm_state.Selection(global))
			testing.expect(t, b.equal_nodes(model.to_node(schema, undo.current.doc).content, fixture.nodes[0].content))
			history.record(&h, undo, 2)
			redo, redone := history.history_transaction(&h, undo.current, true)
			if !testing.expect(t, redone) {
				return
			}
			testing.expect(t, b.equal_nodes(model.to_node(schema, redo.current.doc).content, want.content))
		}
	}
	testing.expect(t, b.equal_nodes(model.to_node(schema, base).content, fixture.nodes[0].content))
}

@(test)
typing_at_mark_boundaries_and_non_inclusive_links :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	fixture := b.doc(b.p("a", b.a("bc"), "d", b.strong("ef")))
	doc, valid := model.from_node(schema, fixture.nodes[0])
	if !testing.expect(t, valid) {
		return
	}
	// Includes the two paragraph boundaries and both non-inclusive link edges.
	for pos in 1 ..= 7 {
		state, ready := pm_state.create_state(schema, doc, {pos, pos})
		testing.expect(t, ready)
		fast := pm_state.transaction(state)
		if !testing.expect(t, pm_state.insert_text(&fast, "😀")) {
			continue
		}
		reference := pm_state.transaction(state)
		text := model.Node{type = "text", text = "😀", marks = pm_state.input_marks(state)}
		testing.expect(t, pm_state.replace_selection(&reference, {content = {text}}))
		got := model.to_node(schema, b.applied(t, fast).doc)
		want := model.to_node(schema, b.applied(t, reference).doc)
		testing.expect(t, b.equal_nodes(got.content, want.content))
		testing.expect_value(t, fast.current.selection, reference.current.selection)
		testing.expect_value(t, fast.maps[0].ranges[0], reference.maps[0].ranges[0])
		fast_step, fast_is_rep := fast.steps[0].(transform.Replace_Step)
		ref_step, ref_is_rep := reference.steps[0].(transform.Replace_Step)
		testing.expect(t, fast_is_rep && ref_is_rep)
		testing.expect(t, b.equal_nodes(fast_step.slice.content, ref_step.slice.content))
		undone, ok := transform.apply_step(schema, fast.current.doc, fast.inverses[0])
		testing.expect(t, ok && b.equal_nodes(model.to_node(schema, undone.doc).content, fixture.nodes[0].content))
	}
	testing.expect(t, b.equal_nodes(model.to_node(schema, doc).content, fixture.nodes[0].content))
}
