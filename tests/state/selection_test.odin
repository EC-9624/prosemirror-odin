#+feature dynamic-literals
package state_tests

import b "../builders"
import "pm:model"
import pm_state "pm:state"
import "core:math/bits"
import "core:testing"

// Upstream: state/test/test-selection.ts

// Equivalent to replacing the selection with schema.node(name).
replace_with_empty_node :: proc(t: ^testing.T, tr: ^pm_state.Transaction, name: string) {
	node, err := model.create_node_checked(tr.current.schema, name)
	if testing.expect(t, model.is_ok(err), model.error_message(err)) {
		testing.expect(t, pm_state.replace_selection_with(tr, node))
	}
}

// Case: Selection / should follow changes
@(test)
selection_should_follow_changes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("hi")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text_at(&tr, 1, 1, "xy"))
	state = b.applied(t, tr)

	testing.expect_value(t, pm_state.selection_head(state.selection), 3)
	testing.expect_value(t, pm_state.selection_anchor(state.selection), 3)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text_at(&tr, 1, 1, "zq"))
	state = b.applied(t, tr)

	testing.expect_value(t, pm_state.selection_head(state.selection), 5)
	testing.expect_value(t, pm_state.selection_anchor(state.selection), 5)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text_at(&tr, 7, 7, "uv"))
	state = b.applied(t, tr)

	testing.expect_value(t, pm_state.selection_head(state.selection), 5)
	testing.expect_value(t, pm_state.selection_anchor(state.selection), 5)
}

// Case: Selection / should move after inserted content
@(test)
selection_should_move_after_inserted_content :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("hi")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.set_selection(&tr, {2, 3}))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text(&tr, "o"))
	state = b.applied(t, tr)

	testing.expect_value(t, pm_state.selection_head(state.selection), 3)
	testing.expect_value(t, pm_state.selection_anchor(state.selection), 3)
}

// Case: Selection / moves after an inserted leaf node
@(test)
selection_moves_after_an_inserted_leaf_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("foobar")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.set_selection(&tr, {4, 4}))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	replace_with_empty_node(t, &tr, "horizontal_rule")
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("foo"), b.hr(), b.p("bar")).nodes))
	testing.expect_value(t, pm_state.selection_head(state.selection), 7)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.set_selection(&tr, {10, 10}))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	replace_with_empty_node(t, &tr, "horizontal_rule")
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("foo"), b.hr(), b.p("bar"), b.hr()).nodes))
	testing.expect_value(t, pm_state.selection_from(state.selection), 11)
}

// Case: Selection / allows typing over a leaf node
@(test)
selection_allows_typing_over_a_leaf_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("a"), "<a>", b.hr(), b.p("b")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 3))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection_with(&tr, {type = "text", text = "x"}))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("a"), b.p("x"), b.p("b")).nodes))
	testing.expect_value(t, pm_state.selection_head(state.selection), 5)
	testing.expect_value(t, pm_state.selection_anchor(state.selection), 5)
}

// Case: Selection / allows deleting a selected block
@(test)
selection_allows_deleting_a_selected_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("foo"), b.ul(b.li(b.p("bar")), b.li(b.p("baz")), b.li(b.p("quux")))))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 0))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.ul(b.li(b.p("bar")), b.li(b.p("baz")), b.li(b.p("quux")))).nodes))
	testing.expect_value(t, pm_state.selection_head(state.selection), 3)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 2))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.ul(b.li(b.p("baz")), b.li(b.p("quux")))).nodes))
	testing.expect_value(t, pm_state.selection_head(state.selection), 3)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 9))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.ul(b.li(b.p("baz")))).nodes))
	testing.expect_value(t, pm_state.selection_head(state.selection), 6)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 0))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p()).nodes))
}

// Case: Selection / preserves the marks of a deleted selection
@(test)
selection_preserves_the_marks_of_a_deleted_selection :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("foo", b.em("<a>bar<b>"), "baz")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	stored, has_stored := state.stored_marks.?
	testing.expect(t, has_stored)
	testing.expect_value(t, bits.count_ones(stored.bits), 1)
}

// Case: Selection / doesn't preserve non-inclusive marks of a deleted selection
@(test)
selection_doesn_t_preserve_non_inclusive_marks_of_a_deleted_selection :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("foo", b.a(b.em("<a>bar<b>")), "baz")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	stored, has_stored := state.stored_marks.?
	testing.expect(t, has_stored)
	testing.expect_value(t, bits.count_ones(stored.bits), 1)
}

// Case: Selection / doesn't preserve marks when deleting a selection at the end of a block
@(test)
selection_doesn_t_preserve_marks_when_deleting_a_selection_at_the_end_of_a_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("foo", b.em("bar<a>")), b.p("b<b>az")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	testing.expect(t, state.stored_marks == nil)
}

// Case: Selection / drops non-inclusive marks at the end of a deleted span when appropriate
@(test)
selection_drops_non_inclusive_marks_at_the_end_of_a_deleted_span_when_appropriate :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("foo", b.a("ba", b.em("<a>r<b>")), "baz")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	stored, has_stored := state.stored_marks.?
	testing.expect(t, has_stored)
	testing.expect_value(t, stored.bits, model.mark_bit(schema, "em"))
}

// Case: Selection / keeps non-inclusive marks when still inside them
@(test)
selection_keeps_non_inclusive_marks_when_still_inside_them :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("foo", b.a("b", b.em("<a>a<b>"), "r"), "baz")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	stored, has_stored := state.stored_marks.?
	testing.expect(t, has_stored)
	testing.expect_value(t, bits.count_ones(stored.bits), 2)
}

// Case: Selection / preserves marks when typing over marked text
@(test)
selection_preserves_marks_when_typing_over_marked_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("foo ", b.em("<a>bar<b>"), " baz")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text(&tr, "quux"))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("foo ", b.em("quux"), " baz")).nodes))

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text_at(&tr, 5, 9, "bar"))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("foo ", b.em("bar"), " baz")).nodes))
}

// Case: Selection / allows deleting a leaf
@(test)
selection_allows_deleting_a_leaf :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("a"), b.hr(), b.hr(), b.p("b")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 3))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("a"), b.hr(), b.p("b")).nodes))
	testing.expect_value(t, pm_state.selection_from(state.selection), 3)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("a"), b.p("b")).nodes))
	testing.expect_value(t, pm_state.selection_head(state.selection), 4)
}

// Case: Selection / properly handles deleting the selection
@(test)
selection_properly_handles_deleting_the_selection :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("foo", b.img(), "bar"), b.blockquote(b.p("hi")), b.p("ay")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 4))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("foobar"), b.blockquote(b.p("hi")), b.p("ay")).nodes))
	testing.expect_value(t, pm_state.selection_head(state.selection), 4)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 9))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("foobar"), b.p("ay")).nodes))
	testing.expect_value(t, pm_state.selection_from(state.selection), 9)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 8))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, {}))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("foobar")).nodes))
	testing.expect_value(t, pm_state.selection_from(state.selection), 7)
}

// Case: Selection / can replace inline selections
@(test)
selection_can_replace_inline_selections :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("foo", b.img(), "bar", b.img(), "baz")))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 4))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	replace_with_empty_node(t, &tr, "hard_break")
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("foo", b.br(), "bar", b.img(), "baz")).nodes))
	testing.expect_value(t, pm_state.selection_head(state.selection), 5)
	testing.expect_value(t, pm_state.selection_anchor(state.selection), pm_state.selection_head(state.selection))

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 8))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text(&tr, "abc"))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("foo", b.br(), "barabcbaz")).nodes))
	testing.expect_value(t, pm_state.selection_head(state.selection), 11)
	testing.expect_value(t, pm_state.selection_anchor(state.selection), pm_state.selection_head(state.selection))

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 0))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text(&tr, "xyz"))
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("xyz")).nodes))
}

// Case: Selection / can replace a block selection
@(test)
selection_can_replace_a_block_selection :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("abc"), b.hr(), b.hr(), b.blockquote(b.p("ow"))))
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 5))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	replace_with_empty_node(t, &tr, "code_block")
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("abc"), b.pre(), b.hr(), b.blockquote(b.p("ow"))).nodes))
	testing.expect_value(t, pm_state.selection_from(state.selection), 7)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.select_node(&tr, 8))
	state = b.applied(t, tr)

	tr = pm_state.transaction(state)
	replace_with_empty_node(t, &tr, "paragraph")
	state = b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)},
		b.doc(b.p("abc"), b.pre(), b.hr(), b.p()).nodes))
	testing.expect_value(t, pm_state.selection_from(state.selection), 9)
}

// Case: Selection / puts the cursor after the inserted text when inserting a list item
@(test)
selection_puts_the_cursor_after_the_inserted_text_when_inserting_a_list_item :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state := b.state(t, schema, b.doc(b.p("<a>abc")))
	source := b.doc(b.ul(b.li(b.p("<a>def<b>"))))
	slice := model.slice_between(schema, b.document(t, schema, source), source.tags["a"], source.tags["b"], true)
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.replace_selection(&tr, slice))
	state = b.applied(t, tr)

	testing.expect_value(t, pm_state.selection_from(state.selection), 6)
}

// Case: TextSelection.between / uses arguments when possible
@(test)
text_selection_between_uses_arguments_when_possible :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.doc(b.p("f<a>o<b>o"))
	schema := b.schema(t)
	tr := pm_state.transaction(pm_state.State{schema = schema, doc = b.document(t, schema, input)})
	testing.expect(t, pm_state.select_between(&tr, input.tags["b"], input.tags["a"], 0))
	testing.expect_value(t, pm_state.selection_anchor(tr.current.selection), input.tags["b"])
	testing.expect_value(t, pm_state.selection_head(tr.current.selection), input.tags["a"])
}

// Case: TextSelection.between / will adjust when necessary
@(test)
text_selection_between_will_adjust_when_necessary :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.doc("<a>", b.p("foo"))
	schema := b.schema(t)
	tr := pm_state.transaction(pm_state.State{schema = schema, doc = b.document(t, schema, input)})
	testing.expect(t, pm_state.select_between(&tr, input.tags["a"], input.tags["a"], 0))
	testing.expect_value(t, pm_state.selection_anchor(tr.current.selection), 1)
}

// Case: TextSelection.between / uses bias when adjusting
@(test)
text_selection_between_uses_bias_when_adjusting :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.doc(b.p("foo"), "<a>", b.p("bar"))
	schema := b.schema(t)
	tr := pm_state.transaction(pm_state.State{schema = schema, doc = b.document(t, schema, input)})
	testing.expect(t, pm_state.select_between(&tr, input.tags["a"], input.tags["a"], -1))
	testing.expect_value(t, pm_state.selection_anchor(tr.current.selection), 4)
	testing.expect(t, pm_state.select_between(&tr, input.tags["a"], input.tags["a"], 1))
	testing.expect_value(t, pm_state.selection_anchor(tr.current.selection), 6)
}

// Case: TextSelection.between / will fall back to a node selection
@(test)
text_selection_between_will_fall_back_to_a_node_selection :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.doc(b.hr(), "<a>")
	schema := b.schema(t)
	tr := pm_state.transaction(pm_state.State{schema = schema, doc = b.document(t, schema, input)})
	testing.expect(t, pm_state.select_between(&tr, input.tags["a"], input.tags["a"], 0))
	_, is_node := tr.current.selection.(pm_state.Node_Selection)
	testing.expect(t, is_node)
	selected := model.node_at_ref(input.nodes[0], pm_state.selection_anchor(tr.current.selection))
	testing.expect_value(t, selected, &input.nodes[0].content[0])
}

// Case: TextSelection.between / will collapse towards the other argument
@(test)
text_selection_between_will_collapse_towards_the_other_argument :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.doc("<a>", b.p("foo"), "<b>")
	schema := b.schema(t)
	tr := pm_state.transaction(pm_state.State{schema = schema, doc = b.document(t, schema, input)})
	testing.expect(t, pm_state.select_between(&tr, input.tags["a"], input.tags["b"], 0))
	testing.expect_value(t, pm_state.selection_anchor(tr.current.selection), 1)
	testing.expect_value(t, pm_state.selection_head(tr.current.selection), 4)
	testing.expect(t, pm_state.select_between(&tr, input.tags["b"], input.tags["a"], 0))
	testing.expect_value(t, pm_state.selection_anchor(tr.current.selection), 4)
	testing.expect_value(t, pm_state.selection_head(tr.current.selection), 1)
}
