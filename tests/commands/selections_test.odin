#+feature dynamic-literals
package commands_tests

import "pm:commands"
import b "../builders"
import "core:testing"

// Upstream: commands/test/test-commands.ts

// Case: selectNodeBackward / selects the node before the cut
@(test)
select_node_backward_selects_the_node_before_the_cut :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("a")), b.blockquote(b.p("<a>b"))))

	handled := commands.select_adjacent(&tr, -1)

	b.expect_command(t, tr, handled, b.doc("<a>", b.blockquote(b.p("a")), b.blockquote(b.p("b"))))
}

// Case: selectNodeBackward / does nothing when not at the start of the textblock
@(test)
select_node_backward_does_nothing_when_not_at_the_start_of_the_textblock :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("a<a>b")))

	handled := commands.select_adjacent(&tr, -1)

	b.expect_command(t, tr, handled, {})
}

// Case: selectNodeForward / selects the next node
@(test)
select_node_forward_selects_the_next_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo<a>"), b.ul(b.li(b.p("bar"), b.ul(b.li(b.p("baz")))))))

	handled := commands.select_adjacent(&tr, 1)

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.p("foo<a>"), "<a>", b.ul(b.li(b.p("bar"), b.ul(b.li(b.p("baz")))))),
	)
}

// Case: selectNodeForward / does nothing at end of document
@(test)
select_node_forward_does_nothing_at_end_of_document :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo<a>")))

	handled := commands.select_adjacent(&tr, 1)

	b.expect_command(t, tr, handled, {})
}

// Case: selectParentNode / selects the whole textblock
@(test)
select_parent_node_selects_the_whole_textblock :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("foo"), b.p("b<a>ar")), b.li(b.p("baz")))))

	handled := commands.select_parent(&tr)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("foo"), "<a>", b.p("bar")), b.li(b.p("baz")))))
}

// Case: selectParentNode / goes one level up when on a block
@(test)
select_parent_node_goes_one_level_up_when_on_a_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("foo"), "<a>", b.p("bar")), b.li(b.p("baz")))))

	handled := commands.select_parent(&tr)

	b.expect_command(t, tr, handled, b.doc(b.ul("<a>", b.li(b.p("foo"), b.p("bar")), b.li(b.p("baz")))))
}

// Case: selectParentNode / goes further up
@(test)
select_parent_node_goes_further_up :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul("<a>", b.li(b.p("foo"), b.p("bar")), b.li(b.p("baz")))))

	handled := commands.select_parent(&tr)

	b.expect_command(t, tr, handled, b.doc("<a>", b.ul(b.li(b.p("foo"), b.p("bar")), b.li(b.p("baz")))))
}

// Case: selectParentNode / stops at the top level
@(test)
select_parent_node_stops_at_the_top_level :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc("<a>", b.ul(b.li(b.p("foo"), b.p("bar")), b.li(b.p("baz")))))

	handled := commands.select_parent(&tr)

	b.expect_command(t, tr, handled, b.doc("<a>", b.ul(b.li(b.p("foo"), b.p("bar")), b.li(b.p("baz")))))
}

// Case: selectTextblockStart and selectTextblockEnd / can move the cursor when the selection is empty
@(test)
select_textblock_start_and_select_textblock_end_can_move_the_cursor_when_the_selection_is_empty :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("one <a>two")))

	handled := commands.select_textblock_edge(&tr, -1)

	b.expect_command(t, tr, handled, b.doc(b.p("<a>one two")))

	tr2 := b.transaction(t, b.schema(t), b.doc(b.p("one <a>two")))
	handled2 := commands.select_textblock_edge(&tr2, 1)

	b.expect_command(t, tr2, handled2, b.doc(b.p("one two<a>")))
}

// Case: selectTextblockStart and selectTextblockEnd / can move the cursor when the selection is not empty
@(test)
select_textblock_start_and_select_textblock_end_can_move_the_cursor_when_the_selection_is_not_empty :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("one <a>two<b>")))

	handled := commands.select_textblock_edge(&tr, -1)

	b.expect_command(t, tr, handled, b.doc(b.p("<a>one two")))

	tr2 := b.transaction(t, b.schema(t), b.doc(b.p("one <a>two<b>")))
	handled2 := commands.select_textblock_edge(&tr2, 1)

	b.expect_command(t, tr2, handled2, b.doc(b.p("one two<a>")))
}

// Case: selectTextblockStart and selectTextblockEnd / can move the cursor when the selection crosses multiple text blocks
@(test)
select_textblock_start_and_select_textblock_end_can_move_the_cursor_when_the_selection_crosses_multiple_text_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("one <a>two"), b.p("three<b> four")))

	handled := commands.select_textblock_edge(&tr, -1)

	b.expect_command(t, tr, handled, b.doc(b.p("<a>one two"), b.p("three four")))

	tr2 := b.transaction(t, b.schema(t), b.doc(b.p("one <a>two"), b.p("three<b> four")))
	handled2 := commands.select_textblock_edge(&tr2, 1)

	b.expect_command(t, tr2, handled2, b.doc(b.p("one two"), b.p("three four<a>")))
}
