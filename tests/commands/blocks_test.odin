#+feature dynamic-literals
package commands_tests

import "pm:commands"
import "pm:state"
import b "../builders"
import "core:testing"

// Upstream: commands/test/test-commands.ts

// Case: deleteSelection / deletes part of a text node
@(test)
delete_selection_deletes_part_of_a_text_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("f<a>o<b>o")))

	handled := state.replace_selection(&tr, {})

	b.expect_command(t, tr, handled, b.doc(b.p("fo")))
}

// Case: deleteSelection / can delete across blocks
@(test)
delete_selection_can_delete_across_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("f<a>oo"), b.p("ba<b>r")))

	handled := state.replace_selection(&tr, {})

	b.expect_command(t, tr, handled, b.doc(b.p("fr")))
}

// Case: deleteSelection / deletes node selections
@(test)
delete_selection_deletes_node_selections :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo"), "<a>", b.hr()))

	handled := state.replace_selection(&tr, {})

	b.expect_command(t, tr, handled, b.doc(b.p("foo")))
}

// Case: deleteSelection / moves selection after deleted node
@(test)
delete_selection_moves_selection_after_deleted_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("a"), "<a>", b.p("b"), b.blockquote(b.p("c"))))

	handled := state.replace_selection(&tr, {})

	b.expect_command(t, tr, handled, b.doc(b.p("a"), b.blockquote(b.p("<a>c"))))
}

// Case: deleteSelection / moves selection before deleted node at end
@(test)
delete_selection_moves_selection_before_deleted_node_at_end :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("a"), "<a>", b.p("b")))

	handled := state.replace_selection(&tr, {})

	b.expect_command(t, tr, handled, b.doc(b.p("a<a>")))
}

// Case: lift / lifts out of a parent block
@(test)
lift_lifts_out_of_a_parent_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("<a>foo"))))

	handled := commands.lift_blocks(&tr)

	b.expect_command(t, tr, handled, b.doc(b.p("<a>foo")))
}

// Case: lift / splits the parent block when necessary
@(test)
lift_splits_the_parent_block_when_necessary :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("foo"), b.p("<a>bar"), b.p("baz"))))

	handled := commands.lift_blocks(&tr)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("foo")), b.p("bar"), b.blockquote(b.p("baz"))))
}

// Case: lift / can lift out of a list
@(test)
lift_can_lift_out_of_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("<a>foo")))))

	handled := commands.lift_blocks(&tr)

	b.expect_command(t, tr, handled, b.doc(b.p("foo")))
}

// Case: lift / does nothing for a top-level block
@(test)
lift_does_nothing_for_a_top_level_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("<a>foo")))

	handled := commands.lift_blocks(&tr)

	b.expect_command(t, tr, handled, {})
}

// Case: lift / lifts out of the innermost parent
@(test)
lift_lifts_out_of_the_innermost_parent :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.ul(b.li(b.p("foo<a>"))))))

	handled := commands.lift_blocks(&tr)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("foo<a>"))))
}

// Case: lift / can lift a node selection
@(test)
lift_can_lift_a_node_selection :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote("<a>", b.ul(b.li(b.p("foo"))))))

	handled := commands.lift_blocks(&tr)

	b.expect_command(t, tr, handled, b.doc("<a>", b.ul(b.li(b.p("foo")))))
}

// Case: lift / lifts out of a nested list
@(test)
lift_lifts_out_of_a_nested_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("one"), b.ul(b.li(b.p("<a>sub1")), b.li(b.p("sub2")))), b.li(b.p("two")))),
	)

	handled := commands.lift_blocks(&tr)

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.ul(b.li(b.p("one"), b.p("<a>sub1"), b.ul(b.li(b.p("sub2")))), b.li(b.p("two")))),
	)
}

// Case: wrapIn / can wrap a paragraph
@(test)
wrap_in_can_wrap_a_paragraph :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("fo<a>o")))

	handled := commands.wrap_in(&tr, "blockquote")

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("foo"))))
}

// Case: wrapIn / wraps multiple pragraphs
@(test)
wrap_in_wraps_multiple_pragraphs :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("fo<a>o"), b.p("bar"), b.p("ba<b>z"), b.p("quux")))

	handled := commands.wrap_in(&tr, "blockquote")

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("foo"), b.p("bar"), b.p("baz")), b.p("quux")))
}

// Case: wrapIn / wraps an already wrapped node
@(test)
wrap_in_wraps_an_already_wrapped_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("fo<a>o"))))

	handled := commands.wrap_in(&tr, "blockquote")

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.blockquote(b.p("foo")))))
}

// Case: wrapIn / can wrap a node selection
@(test)
wrap_in_can_wrap_a_node_selection :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc("<a>", b.ul(b.li(b.p("foo")))))

	handled := commands.wrap_in(&tr, "blockquote")

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.ul(b.li(b.p("foo"))))))
}

// Case: liftEmptyBlock / splits the parent block when there are sibling before
@(test)
lift_empty_block_splits_the_parent_block_when_there_are_sibling_before :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("foo"), b.p("<a>"), b.p("bar"))))

	handled := commands.lift_empty_block(&tr)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("foo")), b.blockquote(b.p(), b.p("bar"))))
}

// Case: liftEmptyBlock / lifts the last child out of its parent
@(test)
lift_empty_block_lifts_the_last_child_out_of_its_parent :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("foo"), b.p("<a>"))))

	handled := commands.lift_empty_block(&tr)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("foo")), b.p()))
}

// Case: liftEmptyBlock / lifts an only child
@(test)
lift_empty_block_lifts_an_only_child :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("foo")), b.blockquote(b.p("<a>"))))

	handled := commands.lift_empty_block(&tr)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("foo")), b.p("<a>")))
}

// Case: liftEmptyBlock / does not violate schema constraints
@(test)
lift_empty_block_does_not_violate_schema_constraints :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("<a>foo"), b.blockquote(b.p("bar"))))))

	handled := commands.lift_empty_block(&tr)

	b.expect_command(t, tr, handled, {})
}

// Case: liftEmptyBlock / lifts out of a list
@(test)
lift_empty_block_lifts_out_of_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("hi")), b.li(b.p("<a>")))))

	handled := commands.lift_empty_block(&tr)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("hi"))), b.p()))
}

// Case: createParagraphNear / creates a paragraph before a selected node at the start of the doc
@(test)
create_paragraph_near_creates_a_paragraph_before_a_selected_node_at_the_start_of_the_doc :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc("<a>", b.hr(), b.hr()))

	handled := commands.create_paragraph_near(&tr)

	b.expect_command(t, tr, handled, b.doc(b.p(), b.hr(), b.hr()))
}

// Case: createParagraphNear / creates a paragraph after a lone selected node
@(test)
create_paragraph_near_creates_a_paragraph_after_a_lone_selected_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc("<a>", b.hr()))

	handled := commands.create_paragraph_near(&tr)

	b.expect_command(t, tr, handled, b.doc(b.hr(), b.p()))
}

// Case: createParagraphNear / creates a paragraph after selected nodes not at the start of the doc
@(test)
create_paragraph_near_creates_a_paragraph_after_selected_nodes_not_at_the_start_of_the_doc :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p(), "<a>", b.hr()))

	handled := commands.create_paragraph_near(&tr)

	b.expect_command(t, tr, handled, b.doc(b.p(), b.hr(), b.p()))
}

// Case: setBlockType / can change the type of a paragraph
@(test)
set_block_type_can_change_the_type_of_a_paragraph :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("fo<a>o")))

	handled := commands.set_block_type(&tr, "heading", {"level" = 1})

	b.expect_command(t, tr, handled, b.doc(b.h1("foo")))
}

// Case: setBlockType / can change the type of a code block
@(test)
set_block_type_can_change_the_type_of_a_code_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.pre("fo<a>o")))

	handled := commands.set_block_type(&tr, "heading", {"level" = 1})

	b.expect_command(t, tr, handled, b.doc(b.h1("foo")))
}

// Case: setBlockType / can make a heading into a paragraph
@(test)
set_block_type_can_make_a_heading_into_a_paragraph :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.h1("fo<a>o")))

	handled := commands.set_block_type(&tr, "paragraph")

	b.expect_command(t, tr, handled, b.doc(b.p("foo")))
}

// Case: setBlockType / preserves marks
@(test)
set_block_type_preserves_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.h1("fo<a>o", b.em("bar"))))

	handled := commands.set_block_type(&tr, "paragraph")

	b.expect_command(t, tr, handled, b.doc(b.p("foo", b.em("bar"))))
}

// Case: setBlockType / acts on node selections
@(test)
set_block_type_acts_on_node_selections :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc("<a>", b.h1("foo")))

	handled := commands.set_block_type(&tr, "paragraph")

	b.expect_command(t, tr, handled, b.doc(b.p("foo")))
}

// Case: setBlockType / can make a block a code block
@(test)
set_block_type_can_make_a_block_a_code_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.h1("fo<a>o")))

	handled := commands.set_block_type(&tr, "code_block")

	b.expect_command(t, tr, handled, b.doc(b.pre("foo")))
}

// Case: setBlockType / clears marks when necessary
@(test)
set_block_type_clears_marks_when_necessary :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("fo<a>o", b.em("bar"))))

	handled := commands.set_block_type(&tr, "code_block")

	b.expect_command(t, tr, handled, b.doc(b.pre("foobar")))
}

// Case: setBlockType / acts on multiple blocks when possible
@(test)
set_block_type_acts_on_multiple_blocks_when_possible :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.p("a<a>bc"), b.p("def"), b.ul(b.li(b.p("ghi"), b.p("jk<b>l")))),
	)

	handled := commands.set_block_type(&tr, "code_block")

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.pre("a<a>bc"), b.pre("def"), b.ul(b.li(b.p("ghi"), b.pre("jk<b>l")))),
	)
}

// Case: setBlockType / returns false when all textblocks in the selection are already this type
@(test)
set_block_type_returns_false_when_all_textblocks_in_the_selection_are_already_this_type :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.pre("a<a>bc"), b.pre("de<b>f")))

	handled := commands.set_block_type(&tr, "code_block")

	b.expect_command(t, tr, handled, {})
}

// Case: setBlockType / returns false when the selected blocks can't be changed
@(test)
set_block_type_returns_false_when_the_selected_blocks_can_t_be_changed :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.p("a<a>b<b>c"), b.p("def"))))

	handled := commands.set_block_type(&tr, "code_block")

	b.expect_command(t, tr, handled, {})
}
