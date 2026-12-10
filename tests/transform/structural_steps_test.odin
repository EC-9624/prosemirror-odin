#+feature dynamic-literals
package transform_tests

import b "../builders"
import "pm:state"
import tx "pm:transform"
import "core:testing"

// Upstream: transform/test/test-trans.ts

structural_edit :: proc(t: ^testing.T, input: b.Fragment, linebreak := false) -> Transform {
	if "a" not_in input.tags { testing.fail_now(t, "structural edit requires <a>") }
	edit := transform(t, input, linebreak)
	if edit.to == 0 { edit.to = edit.from } // Upstream uses tag(b) || tag(a).
	return edit
}

// Case: Transform / join / can join blocks
@(test)
transform_join_can_join_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.p("<before>a")), "<a>", b.blockquote(b.p("b")), b.p("after<after>")))
	testing.expect(t, state.join_depth(&edit.tr, edit.from, 1))

	expect_transform(t, edit, b.doc(b.blockquote(b.p("<before>a"), "<a>", b.p("b")), b.p("after<after>")))
}

// Case: Transform / join / can join compatible blocks
@(test)
transform_join_can_join_compatible_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.h1("foo"), "<a>", b.p("bar")))
	testing.expect(t, state.join_depth(&edit.tr, edit.from, 1))

	expect_transform(t, edit, b.doc(b.h1("foobar")))
}

// Case: Transform / join / can join nested blocks
@(test)
transform_join_can_join_nested_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.blockquote(b.p("a"), b.p("b<before>")), "<a>", b.blockquote(b.p("c"), b.p("d<after>")))))
	testing.expect(t, state.join_depth(&edit.tr, edit.from, 1))

	expect_transform(t, edit, b.doc(b.blockquote(b.blockquote(b.p("a"), b.p("b<before>"), "<a>", b.p("c"), b.p("d<after>")))))
}

// Case: Transform / join / can join lists
@(test)
transform_join_can_join_lists :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.ol(b.li(b.p("one")), b.li(b.p("two"))), "<a>", b.ol(b.li(b.p("three")))))
	testing.expect(t, state.join_depth(&edit.tr, edit.from, 1))

	expect_transform(t, edit, b.doc(b.ol(b.li(b.p("one")), b.li(b.p("two")), "<a>", b.li(b.p("three")))))
}

// Case: Transform / join / can join list items
@(test)
transform_join_can_join_list_items :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.ol(b.li(b.p("one")), b.li(b.p("two")), "<a>", b.li(b.p("three")))))
	testing.expect(t, state.join_depth(&edit.tr, edit.from, 1))

	expect_transform(t, edit, b.doc(b.ol(b.li(b.p("one")), b.li(b.p("two"), "<a>", b.p("three")))))
}

// Case: Transform / join / can join textblocks
@(test)
transform_join_can_join_textblocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.p("foo"), "<a>", b.p("bar")))
	testing.expect(t, state.join_depth(&edit.tr, edit.from, 1))

	expect_transform(t, edit, b.doc(b.p("foo<a>bar")))
}

// Case: Transform / join / converts newlines to line breaks
@(test)
transform_join_converts_newlines_to_line_breaks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.p("one"), "<a>", b.pre("two\nthree")), true)
	testing.expect(t, state.join_depth(&edit.tr, edit.from, 1))

	expect_transform(t, edit, b.doc(b.p("one<a>two", b.br(), "three")))
}

// Case: Transform / join / converts line breaks to newlines
@(test)
transform_join_converts_line_breaks_to_newlines :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.pre("one"), "<a>", b.p("two", b.br(), "three")), true)
	testing.expect(t, state.join_depth(&edit.tr, edit.from, 1))

	expect_transform(t, edit, b.doc(b.pre("one<a>two\nthree")))
}

// Case: Transform / split / can split a textblock
@(test)
transform_split_can_split_a_textblock :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.p("foo<a>bar")))
	testing.expect(t, state.split_as(&edit.tr, edit.from, 1, nil))

	expect_transform(t, edit, b.doc(b.p("foo"), b.p("<a>bar")))
}

// Case: Transform / split / correctly maps positions
@(test)
transform_split_correctly_maps_positions :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.p("<1>a"), b.p("<2>foo<a>bar<3>"), b.p("<4>b")))
	testing.expect(t, state.split_as(&edit.tr, edit.from, 1, nil))

	expect_transform(t, edit, b.doc(b.p("<1>a"), b.p("<2>foo"), b.p("<a>bar<3>"), b.p("<4>b")))
}

// Case: Transform / split / can split two deep
@(test)
transform_split_can_split_two_deep :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.blockquote(b.p("foo<a>bar"))), b.p("after<1>")))
	testing.expect(t, state.split_as(&edit.tr, edit.from, 2, nil))

	expect_transform(t, edit, b.doc(b.blockquote(b.blockquote(b.p("foo")), b.blockquote(b.p("<a>bar"))), b.p("after<1>")))
}

// Case: Transform / split / can split three deep
@(test)
transform_split_can_split_three_deep :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.blockquote(b.p("foo<a>bar"))), b.p("after<1>")))
	testing.expect(t, state.split_as(&edit.tr, edit.from, 3, nil))

	expect_transform(t, edit, b.doc(b.blockquote(b.blockquote(b.p("foo"))), b.blockquote(b.blockquote(b.p("<a>bar"))), b.p("after<1>")))
}

// Case: Transform / split / can split at end
@(test)
transform_split_can_split_at_end :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.p("hi<a>"))))
	testing.expect(t, state.split_as(&edit.tr, edit.from, 1, nil))

	expect_transform(t, edit, b.doc(b.blockquote(b.p("hi"), b.p("<a>"))))
}

// Case: Transform / split / can split at start
@(test)
transform_split_can_split_at_start :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.p("<a>hi"))))
	testing.expect(t, state.split_as(&edit.tr, edit.from, 1, nil))

	expect_transform(t, edit, b.doc(b.blockquote(b.p(), b.p("<a>hi"))))
}

// Case: Transform / split / can split inside a list item
@(test)
transform_split_can_split_inside_a_list_item :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.ol(b.li(b.p("one<1>")), b.li(b.p("two<a>three")), b.li(b.p("four<2>")))))
	testing.expect(t, state.split_as(&edit.tr, edit.from, 1, nil))

	expect_transform(t, edit, b.doc(b.ol(b.li(b.p("one<1>")), b.li(b.p("two"), b.p("<a>three")), b.li(b.p("four<2>")))))
}

// Case: Transform / split / can split a list item
@(test)
transform_split_can_split_a_list_item :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.ol(b.li(b.p("one<1>")), b.li(b.p("two<a>three")), b.li(b.p("four<2>")))))
	testing.expect(t, state.split_as(&edit.tr, edit.from, 2, nil))

	expect_transform(t, edit, b.doc(b.ol(b.li(b.p("one<1>")), b.li(b.p("two")), b.li(b.p("<a>three")), b.li(b.p("four<2>")))))
}

// Case: Transform / split / respects the type param
@(test)
transform_split_respects_the_type_param :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.h1("hell<a>o!")))
	testing.expect(t, state.split_as(&edit.tr, edit.from, 1, {{type = "paragraph"}}))

	expect_transform(t, edit, b.doc(b.h1("hell"), b.p("<a>o!")))
}

// Case: Transform / split / preserves content constraints before
@(test)
transform_split_preserves_content_constraints_before :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote("<a>", b.p("x"))))
	testing.expect(t, !state.split_as(&edit.tr, edit.from, 1, nil))
}

// Case: Transform / split / preserves content constraints after
@(test)
transform_split_preserves_content_constraints_after :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.p("x"), "<a>")))
	testing.expect(t, !state.split_as(&edit.tr, edit.from, 1, nil))
}

// Case: Transform / lift / can lift a block out of the middle of its parent
@(test)
transform_lift_can_lift_a_block_out_of_the_middle_of_its_parent :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.p("<before>one"), b.p("<a>two"), b.p("<after>three"))))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	target, fits := tx.lift_target(edit.current.schema, edit.current.doc, from, to)
	testing.expect(t, fits && state.lift_range(&edit.tr, from, to, target))

	expect_transform(t, edit, b.doc(b.blockquote(b.p("<before>one")), b.p("<a>two"), b.blockquote(b.p("<after>three"))))
}

// Case: Transform / lift / can lift a block from the start of its parent
@(test)
transform_lift_can_lift_a_block_from_the_start_of_its_parent :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.p("<a>two"), b.p("<after>three"))))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	target, fits := tx.lift_target(edit.current.schema, edit.current.doc, from, to)
	testing.expect(t, fits && state.lift_range(&edit.tr, from, to, target))

	expect_transform(t, edit, b.doc(b.p("<a>two"), b.blockquote(b.p("<after>three"))))
}

// Case: Transform / lift / can lift a block from the end of its parent
@(test)
transform_lift_can_lift_a_block_from_the_end_of_its_parent :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.p("<before>one"), b.p("<a>two"))))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	target, fits := tx.lift_target(edit.current.schema, edit.current.doc, from, to)
	testing.expect(t, fits && state.lift_range(&edit.tr, from, to, target))

	expect_transform(t, edit, b.doc(b.blockquote(b.p("<before>one")), b.p("<a>two")))
}

// Case: Transform / lift / can lift a single child
@(test)
transform_lift_can_lift_a_single_child :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.p("<a>t<in>wo"))))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	target, fits := tx.lift_target(edit.current.schema, edit.current.doc, from, to)
	testing.expect(t, fits && state.lift_range(&edit.tr, from, to, target))

	expect_transform(t, edit, b.doc(b.p("<a>t<in>wo")))
}

// Case: Transform / lift / can lift multiple blocks
@(test)
transform_lift_can_lift_multiple_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.blockquote(b.p("on<a>e"), b.p("tw<b>o")), b.p("three"))))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	target, fits := tx.lift_target(edit.current.schema, edit.current.doc, from, to)
	testing.expect(t, fits && state.lift_range(&edit.tr, from, to, target))

	expect_transform(t, edit, b.doc(b.blockquote(b.p("on<a>e"), b.p("tw<b>o"), b.p("three"))))
}

// Case: Transform / lift / finds a valid range from a lopsided selection
@(test)
transform_lift_finds_a_valid_range_from_a_lopsided_selection :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.p("start"), b.blockquote(b.blockquote(b.p("a"), b.p("<a>b")), b.p("<b>c"))))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	target, fits := tx.lift_target(edit.current.schema, edit.current.doc, from, to)
	testing.expect(t, fits && state.lift_range(&edit.tr, from, to, target))

	expect_transform(t, edit, b.doc(b.p("start"), b.blockquote(b.p("a"), b.p("<a>b")), b.p("<b>c")))
}

// Case: Transform / lift / can lift from a nested node
@(test)
transform_lift_can_lift_from_a_nested_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.blockquote(b.p("<1>one"), b.p("<a>two"), b.p("<3>three"), b.p("<b>four"), b.p("<5>five")))))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	target, fits := tx.lift_target(edit.current.schema, edit.current.doc, from, to)
	testing.expect(t, fits && state.lift_range(&edit.tr, from, to, target))

	expect_transform(t, edit, b.doc(b.blockquote(b.blockquote(b.p("<1>one")), b.p("<a>two"), b.p("<3>three"), b.p("<b>four"), b.blockquote(b.p("<5>five")))))
}

// Case: Transform / lift / can lift from a list
@(test)
transform_lift_can_lift_from_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.ul(b.li(b.p("one")), b.li(b.p("two<a>")), b.li(b.p("three")))))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	target, fits := tx.lift_target(edit.current.schema, edit.current.doc, from, to)
	testing.expect(t, fits && state.lift_range(&edit.tr, from, to, target))

	expect_transform(t, edit, b.doc(b.ul(b.li(b.p("one"))), b.p("two<a>"), b.ul(b.li(b.p("three")))))
}

// Case: Transform / lift / can lift from the end of a list
@(test)
transform_lift_can_lift_from_the_end_of_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.ul(b.li(b.p("a")), b.li(b.p("b<a>")), "<1>")))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	target, fits := tx.lift_target(edit.current.schema, edit.current.doc, from, to)
	testing.expect(t, fits && state.lift_range(&edit.tr, from, to, target))

	expect_transform(t, edit, b.doc(b.ul(b.li(b.p("a"))), b.p("b<a>"), "<1>"))
}

// Case: Transform / wrap / can wrap in a blockquote
@(test)
transform_wrap_can_wrap_in_a_blockquote :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.p("one"), b.p("<a>two"), b.p("three")))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	wrappers, fits := tx.wrapping_for_range(edit.current.schema, edit.current.doc, from, to, "blockquote", nil)
	testing.expect(t, fits && state.wrap_range(&edit.tr, from, to, wrappers))

	expect_transform(t, edit, b.doc(b.p("one"), b.blockquote(b.p("<a>two")), b.p("three")))
}

// Case: Transform / wrap / can wrap two paragraphs
@(test)
transform_wrap_can_wrap_two_paragraphs :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.p("one<1>"), b.p("<a>two"), b.p("<b>three"), b.p("four<4>")))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	wrappers, fits := tx.wrapping_for_range(edit.current.schema, edit.current.doc, from, to, "blockquote", nil)
	testing.expect(t, fits && state.wrap_range(&edit.tr, from, to, wrappers))

	expect_transform(t, edit, b.doc(b.p("one<1>"), b.blockquote(b.p("<a>two"), b.p("three")), b.p("four<4>")))
}

// Case: Transform / wrap / can wrap in a list
@(test)
transform_wrap_can_wrap_in_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.p("<a>one"), b.p("<b>two")))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	wrappers, fits := tx.wrapping_for_range(edit.current.schema, edit.current.doc, from, to, "ordered_list", nil)
	testing.expect(t, fits && state.wrap_range(&edit.tr, from, to, wrappers))

	expect_transform(t, edit, b.doc(b.ol(b.li(b.p("<a>one"), b.p("<b>two")))))
}

// Case: Transform / wrap / can wrap in a nested list
@(test)
transform_wrap_can_wrap_in_a_nested_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.ol(b.li(b.p("<1>one")), b.li(b.p("..."), b.p("<a>two"), b.p("<b>three")), b.li(b.p("<4>four")))))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	wrappers, fits := tx.wrapping_for_range(edit.current.schema, edit.current.doc, from, to, "ordered_list", nil)
	testing.expect(t, fits && state.wrap_range(&edit.tr, from, to, wrappers))

	expect_transform(t, edit, b.doc(b.ol(b.li(b.p("<1>one")), b.li(b.p("..."), b.ol(b.li(b.p("<a>two"), b.p("<b>three")))), b.li(b.p("<4>four")))))
}

// Case: Transform / wrap / includes half-covered parent nodes
@(test)
transform_wrap_includes_half_covered_parent_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := structural_edit(t, b.doc(b.blockquote(b.p("<1>one"), b.p("two<a>")), b.p("three<b>")))
	from, to, ok := tagged_block_range(edit)
	if !testing.expect(t, ok) { return }
	wrappers, fits := tx.wrapping_for_range(edit.current.schema, edit.current.doc, from, to, "blockquote", nil)
	testing.expect(t, fits && state.wrap_range(&edit.tr, from, to, wrappers))

	expect_transform(t, edit, b.doc(b.blockquote(b.blockquote(b.p("<1>one"), b.p("two<a>")), b.p("three<b>"))))
}
