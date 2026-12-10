#+feature dynamic-literals
package commands_tests

import "pm:commands"
import "pm:model"
import editor "pm:state"
import b "../builders"
import "core:testing"

// Upstream: commands/test/test-commands.ts

// Case: joinBackward / can join paragraphs
@(test)
join_backward_can_join_paragraphs :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("hi"), b.p("<a>there")))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.p("hithere")))
}

// Case: joinBackward / can join out of a nested node
@(test)
join_backward_can_join_out_of_a_nested_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("hi"), b.blockquote(b.p("<a>there"))))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.p("hi"), b.p("there")))
}

// Case: joinBackward / moves a block into an adjacent wrapper
@(test)
join_backward_moves_a_block_into_an_adjacent_wrapper :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("hi")), b.p("<a>there")))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("hi"), b.p("there"))))
}

// Case: joinBackward / moves a block into an adjacent wrapper from another wrapper
@(test)
join_backward_moves_a_block_into_an_adjacent_wrapper_from_another_wrapper :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("hi")), b.blockquote(b.p("<a>there"))))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("hi"), b.p("there"))))
}

// Case: joinBackward / joins the wrapper to a subsequent one if applicable
@(test)
join_backward_joins_the_wrapper_to_a_subsequent_one_if_applicable :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.blockquote(b.p("hi")), b.p("<a>there"), b.blockquote(b.p("x"))),
	)

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("hi"), b.p("there"), b.p("x"))))
}

// Case: joinBackward / moves a block into a list item
@(test)
join_backward_moves_a_block_into_a_list_item :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("hi"))), b.p("<a>there")))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("hi")), b.li(b.p("there")))))
}

// Case: joinBackward / joins lists
@(test)
join_backward_joins_lists :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("hi"))), b.ul(b.li(b.p("<a>there")))))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("hi")), b.li(b.p("there")))))
}

// Case: joinBackward / joins list items
@(test)
join_backward_joins_list_items :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("hi")), b.li(b.p("<a>there")))))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("hi"), b.p("there")))))
}

// Case: joinBackward / lifts out of a list at the start
@(test)
join_backward_lifts_out_of_a_list_at_the_start :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("<a>there")))))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.p("<a>there")))
}

// Case: joinBackward / joins lists before and after
@(test)
join_backward_joins_lists_before_and_after :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("hi"))), b.p("<a>there"), b.ul(b.li(b.p("x")))))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("hi")), b.li(b.p("there")), b.li(b.p("x")))))
}

// Case: joinBackward / deletes leaf nodes before
@(test)
join_backward_deletes_leaf_nodes_before :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.hr(), b.p("<a>there")))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.p("there")))
}

// Case: joinBackward / lifts before it deletes
@(test)
join_backward_lifts_before_it_deletes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.hr(), b.blockquote(b.p("<a>there"))))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.hr(), b.p("there")))
}

// Case: joinBackward / does nothing at start of doc
@(test)
join_backward_does_nothing_at_start_of_doc :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("<a>foo")))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, {})
}

// Case: joinBackward / doesn't return true on empty blocks that can't be deleted
@(test)
join_backward_doesn_t_return_true_on_empty_blocks_that_can_t_be_deleted :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("a"), b.ul(b.li(b.p("<a>"), b.ul(b.li("b"))))))

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, {})
}

// Case: joinBackward / doesn't join surrounding nodes of different types
@(test)
join_backward_doesn_t_join_surrounding_nodes_of_different_types :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("a"))), b.p("<a>"), b.node("ordered_list", nil, b.li(b.p("b")))),
	)

	handled := commands.join_backward(&tr)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("a")), b.li(b.p("<a>"))), b.ol(b.li(b.p("b")))))
}

// Case: joinTextblockBackward / can join paragraphs
@(test)
join_textblock_backward_can_join_paragraphs :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("hi"), b.p("<a>there")))

	handled := commands.join_textblocks(&tr, -1)

	b.expect_command(t, tr, handled, b.doc(b.p("hi<a>there")))
}

// Case: joinTextblockBackward / can join if second block is wrapped
@(test)
join_textblock_backward_can_join_if_second_block_is_wrapped :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("hi"), b.ul(b.li(b.p("<a>there")))))

	handled := commands.join_textblocks(&tr, -1)

	b.expect_command(t, tr, handled, b.doc(b.p("hi<a>there")))
}

// Case: joinTextblockBackward / can join if first block is wrapped
@(test)
join_textblock_backward_can_join_if_first_block_is_wrapped :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("hi")), b.p("<a>there")))

	handled := commands.join_textblocks(&tr, -1)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("hi<a>there"))))
}

// Case: joinTextblockBackward / does nothing at start of doc
@(test)
join_textblock_backward_does_nothing_at_start_of_doc :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("<a>foo")))

	handled := commands.join_textblocks(&tr, -1)

	b.expect_command(t, tr, handled, {})
}

// Case: joinTextblockBackward / can join if inside a nested block
@(test)
join_textblock_backward_can_join_if_inside_a_nested_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.blockquote(b.p("hi")), b.p("<a>there"))))

	handled := commands.join_textblocks(&tr, -1)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.blockquote(b.p("hi<a>there")))))
}

// Case: joinBackward / can join single-textblock-child nodes
@(test)
join_backward_can_join_single_textblock_child_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.compile(
		t,
		{
			{name = "text", flags = {.Inline}},
			{name = "doc", content = "block+"},
			{name = "block", content = "para"},
			{name = "para", content = "text*"},
		},
	)
	blocks: [2]model.Node
	texts := [2]string{"a", "b"}
	for text, i in texts {
		para, para_err := model.create_node_checked(schema, "para", nil, b.text(text).nodes)
		if !testing.expect(t, model.is_ok(para_err), model.error_message(para_err)) {
			return
		}
		block, block_err := model.create_node_checked(schema, "block", nil, model.fragment_from(para))
		if !testing.expect(t, model.is_ok(block_err), model.error_message(block_err)) {
			return
		}
		blocks[i] = block
	}
	root, err := model.create_node_checked(schema, "doc", nil, blocks[:])
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) {
		return
	}
	doc, valid := model.from_node(schema, root)
	if !testing.expect(t, valid) {
		return
	}
	setup := editor.transaction({schema = schema, doc = doc})
	if !testing.expect(t, editor.select_near(&setup, 7)) {
		return
	}
	state := setup.current
	tr := editor.transaction(state)
	if !testing.expect(t, commands.join_backward(&tr)) {
		return
	}
	joined, ok := editor.apply_transaction(state, tr)
	if !testing.expect(t, ok) {
		return
	}
	testing.expect_value(t, model.node_debug(model.to_node(schema, joined.doc)), `doc(block(para("ab")))`)
}
