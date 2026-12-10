#+feature dynamic-literals
package commands_tests

import "pm:commands"
import b "../builders"
import "core:testing"

// Upstream: commands/test/test-commands.ts

// Case: joinForward / joins two textblocks
@(test)
join_forward_joins_two_textblocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo<a>"), b.p("bar")))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.p("foobar")))
}

// Case: joinForward / keeps type of second node when first is empty
@(test)
join_forward_keeps_type_of_second_node_when_first_is_empty :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("x"), b.p("<a>"), b.h1("hi")))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.p("x"), b.h1("<a>hi")))
}

// Case: joinForward / clears nodes from joined node that wouldn't be allowed in target node
@(test)
join_forward_clears_nodes_from_joined_node_that_wouldn_t_be_allowed_in_target_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.pre("foo<a>"), b.p("bar", b.img())))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.pre("foo<a>bar")))
}

// Case: joinForward / does nothing at the end of the document
@(test)
join_forward_does_nothing_at_the_end_of_the_document :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo<a>")))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, {})
}

// Case: joinForward / deletes a leaf node after the current block
@(test)
join_forward_deletes_a_leaf_node_after_the_current_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo<a>"), b.hr(), b.p("bar")))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.p("foo"), b.p("bar")))
}

// Case: joinForward / pulls the next block into the current list item
@(test)
join_forward_pulls_the_next_block_into_the_current_list_item :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("a<a>")), b.li(b.p("b")))))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("a"), b.p("b")))))
}

// Case: joinForward / joins two blocks inside of a list item
@(test)
join_forward_joins_two_blocks_inside_of_a_list_item :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("a<a>"), b.p("b")))))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("ab")))))
}

// Case: joinForward / pulls the next block into a blockquote
@(test)
join_forward_pulls_the_next_block_into_a_blockquote :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("foo<a>")), b.p("bar")))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("foo<a>"), b.p("bar"))))
}

// Case: joinForward / joins two blockquotes
@(test)
join_forward_joins_two_blockquotes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("hi<a>")), b.blockquote(b.p("there"))))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("hi"), b.p("there"))))
}

// Case: joinForward / pulls the next block outside of a wrapping blockquote
@(test)
join_forward_pulls_the_next_block_outside_of_a_wrapping_blockquote :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo<a>"), b.blockquote(b.p("bar"))))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.p("foo"), b.p("bar")))
}

// Case: joinForward / joins two lists
@(test)
join_forward_joins_two_lists :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("hi<a>"))), b.ul(b.li(b.p("there")))))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("hi")), b.li(b.p("there")))))
}

// Case: joinForward / does nothing in a nested node at the end of the document
@(test)
join_forward_does_nothing_in_a_nested_node_at_the_end_of_the_document :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("there<a>")))))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, {})
}

// Case: joinForward / deletes a leaf node at the end of the document
@(test)
join_forward_deletes_a_leaf_node_at_the_end_of_the_document :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("there<a>"), b.hr()))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.p("there")))
}

// Case: joinForward / moves before it deletes a leaf node
@(test)
join_forward_moves_before_it_deletes_a_leaf_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("there<a>")), b.hr()))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("there"), b.hr())))
}

// Case: joinForward / does nothing when it can't join
@(test)
join_forward_does_nothing_when_it_can_t_join :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo<a>"), b.ul(b.li(b.p("bar"), b.ul(b.li(b.p("baz")))))))

	handled := commands.join_at_edge(&tr, 1)

	b.expect_command(t, tr, handled, {})
}

// Case: joinTextblockForward / can join paragraphs
@(test)
join_textblock_forward_can_join_paragraphs :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("hi<a>"), b.p("there")))

	handled := commands.join_textblocks(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.p("hi<a>there")))
}

// Case: joinTextblockForward / can join if second block is wrapped
@(test)
join_textblock_forward_can_join_if_second_block_is_wrapped :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("hi<a>"), b.ul(b.li(b.p("there")))))

	handled := commands.join_textblocks(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.p("hi<a>there")))
}

// Case: joinTextblockForward / can join if first block is wrapped
@(test)
join_textblock_forward_can_join_if_first_block_is_wrapped :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("hi<a>")), b.p("there")))

	handled := commands.join_textblocks(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("hi<a>there"))))
}

// Case: joinTextblockForward / does nothing at end of doc
@(test)
join_textblock_forward_does_nothing_at_end_of_doc :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo<a>")))

	handled := commands.join_textblocks(&tr, 1)

	b.expect_command(t, tr, handled, {})
}
