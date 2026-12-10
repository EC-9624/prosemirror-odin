#+feature dynamic-literals
package commands_tests

import "pm:commands"
import "pm:state"
import b "../builders"
import "core:testing"

// Upstream: commands/test/test-commands.ts

// Case: joinUp / joins identical parent blocks
@(test)
join_up_joins_identical_parent_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("foo")), b.blockquote(b.p("<a>bar"))))

	handled := commands.join_sibling(&tr, -1)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("foo"), b.p("<a>bar"))))
}

// Case: joinUp / does nothing in the first block
@(test)
join_up_does_nothing_in_the_first_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("<a>foo")), b.blockquote(b.p("bar"))))

	handled := commands.join_sibling(&tr, -1)

	b.expect_command(t, tr, handled, {})
}

// Case: joinUp / joins lists
@(test)
join_up_joins_lists :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("foo"))), b.ul(b.li(b.p("<a>bar")))))

	handled := commands.join_sibling(&tr, -1)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("foo")), b.li(b.p("bar")))))
}

// Case: joinUp / joins list items
@(test)
join_up_joins_list_items :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("foo")), b.li(b.p("<a>bar")))))

	handled := commands.join_sibling(&tr, -1)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("foo"), b.p("bar")))))
}

// Case: joinUp / doesn't look at ancestors when a block is selected
@(test)
join_up_doesn_t_look_at_ancestors_when_a_block_is_selected :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("foo")), b.li("<a>", b.p("bar")))))

	handled := commands.join_sibling(&tr, -1)

	b.expect_command(t, tr, handled, {})
}

// Case: joinUp / can join selected block nodes
@(test)
join_up_can_join_selected_block_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("foo")), "<a>", b.li(b.p("bar")))))

	handled := commands.join_sibling(&tr, -1)

	b.expect_command(t, tr, handled, b.doc(b.ul("<a>", b.li(b.p("foo"), b.p("bar")))))
}

// Case: joinDown / joins parent blocks
@(test)
join_down_joins_parent_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("foo<a>")), b.blockquote(b.p("bar"))))

	handled := commands.join_sibling(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.p("foo<a>"), b.p("bar"))))
}

// Case: joinDown / doesn't join with the block before
@(test)
join_down_doesn_t_join_with_the_block_before :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("foo")), b.blockquote(b.p("<a>bar"))))

	handled := commands.join_sibling(&tr, 1)

	b.expect_command(t, tr, handled, {})
}

// Case: joinDown / joins lists
@(test)
join_down_joins_lists :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("foo<a>"))), b.ul(b.li(b.p("bar")))))

	handled := commands.join_sibling(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("foo")), b.li(b.p("bar")))))
}

// Case: joinDown / joins list items
@(test)
join_down_joins_list_items :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("<a>foo")), b.li(b.p("bar")))))

	handled := commands.join_sibling(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("foo"), b.p("bar")))))
}

// Case: joinDown / doesn't look at parent nodes of a selected node
@(test)
join_down_doesn_t_look_at_parent_nodes_of_a_selected_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li("<a>", b.p("foo")), b.li(b.p("bar")))))

	handled := commands.join_sibling(&tr, 1)

	b.expect_command(t, tr, handled, {})
}

// Case: joinDown / can join selected nodes
@(test)
join_down_can_join_selected_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul("<a>", b.li(b.p("foo")), b.li(b.p("bar")))))

	handled := commands.join_sibling(&tr, 1)

	b.expect_command(t, tr, handled, b.doc(b.ul("<a>", b.li(b.p("foo"), b.p("bar")))))
}

// Case: autoJoin / joins lists when deleting a paragraph between them
@(test)
auto_join_joins_lists_when_deleting_a_paragraph_between_them :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("a"))), "<a>", b.p("b"), b.ul(b.li(b.p("c")))))

	handled := state.replace_selection(&tr, {})
	if handled {
		commands.auto_join(&tr, {"bullet_list"})
	}

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("a")), b.li(b.p("c")))))
}

// Case: autoJoin / doesn't join lists when deleting an item inside of them
@(test)
auto_join_doesn_t_join_lists_when_deleting_an_item_inside_of_them :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("a")), "<a>", b.li(b.p("b"))), b.ul(b.li(b.p("c")))),
	)

	handled := state.replace_selection(&tr, {})
	if handled {
		commands.auto_join(&tr, {"bullet_list"})
	}

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("a"))), b.ul(b.li(b.p("c")))))
}

// Case: autoJoin / joins lists when wrapping a paragraph after them in a list
@(test)
auto_join_joins_lists_when_wrapping_a_paragraph_after_them_in_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("a"))), b.p("b<a>")))

	handled := commands.wrap_in(&tr, "bullet_list")
	if handled {
		commands.auto_join(&tr, {"bullet_list"})
	}

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("a")), b.li(b.p("b")))))
}

// Case: autoJoin / joins lists when wrapping a paragraph between them in a list
@(test)
auto_join_joins_lists_when_wrapping_a_paragraph_between_them_in_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("a"))), b.p("b<a>"), b.ul(b.li(b.p("c")))))

	handled := commands.wrap_in(&tr, "bullet_list")
	if handled {
		commands.auto_join(&tr, {"bullet_list"})
	}

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("a")), b.li(b.p("b")), b.li(b.p("c")))))
}

// Case: autoJoin / joins lists when lifting a list between them
@(test)
auto_join_joins_lists_when_lifting_a_list_between_them :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("a"))), b.blockquote("<a>", b.ul(b.li(b.p("b")))), b.ul(b.li(b.p("c")))),
	)

	handled := commands.lift_blocks(&tr)
	if handled {
		commands.auto_join(&tr, {"bullet_list"})
	}

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("a")), b.li(b.p("b")), b.li(b.p("c")))))
}
