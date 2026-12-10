#+feature dynamic-literals
package commands_tests

import "pm:commands"
import "pm:model"
import editor "pm:state"
import b "../builders"
import "core:testing"

// Upstream: commands/test/test-commands.ts

// Case: splitBlock / splits a paragraph at the end
@(test)
split_block_splits_a_paragraph_at_the_end :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo<a>")))

	handled := commands.split_block(&tr)

	b.expect_command(t, tr, handled, b.doc(b.p("foo"), b.p()))
}

// Case: splitBlock / split a pragraph in the middle
@(test)
split_block_split_a_pragraph_in_the_middle :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo<a>bar")))

	handled := commands.split_block(&tr)

	b.expect_command(t, tr, handled, b.doc(b.p("foo"), b.p("bar")))
}

// Case: splitBlock / splits a paragraph from a heading
@(test)
split_block_splits_a_paragraph_from_a_heading :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.h1("foo<a>")))

	handled := commands.split_block(&tr)

	b.expect_command(t, tr, handled, b.doc(b.h1("foo"), b.p()))
}

// Case: splitBlock / splits a heading in two when in the middle
@(test)
split_block_splits_a_heading_in_two_when_in_the_middle :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.h1("foo<a>bar")))

	handled := commands.split_block(&tr)

	b.expect_command(t, tr, handled, b.doc(b.h1("foo"), b.h1("bar")))
}

// Case: splitBlock / deletes selected content
@(test)
split_block_deletes_selected_content :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("fo<a>ob<b>ar")))

	handled := commands.split_block(&tr)

	b.expect_command(t, tr, handled, b.doc(b.p("fo"), b.p("ar")))
}

// Case: splitBlock / splits a parent block when a node is selected
@(test)
split_block_splits_a_parent_block_when_a_node_is_selected :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.node("ordered_list", nil, b.li(b.p("a")), "<a>", b.li(b.p("b")), b.li(b.p("c")))),
	)

	handled := commands.split_block(&tr)

	b.expect_command(t, tr, handled, b.doc(b.ol(b.li(b.p("a"))), b.ol(b.li(b.p("b")), b.li(b.p("c")))))
}

// Case: splitBlock / doesn't split the parent block when at the start
@(test)
split_block_doesn_t_split_the_parent_block_when_at_the_start :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.node("ordered_list", nil, "<a>", b.li(b.p("a")), b.li(b.p("b")), b.li(b.p("c")))),
	)

	handled := commands.split_block(&tr)

	b.expect_command(t, tr, handled, {})
}

// Case: splitBlock / splits off a normal paragraph when splitting at the start of a textblock
@(test)
split_block_splits_off_a_normal_paragraph_when_splitting_at_the_start_of_a_textblock :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.h1("<a>foo")))

	handled := commands.split_block(&tr)

	b.expect_command(t, tr, handled, b.doc(b.p(), b.h1("foo")))
}

// Case: splitBlock / can handle selection deletion dropping wrapper nodes
@(test)
split_block_can_handle_selection_deletion_dropping_wrapper_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p(), b.pre("<a>0")), b.li(b.p("<b>")))))

	handled := commands.split_block(&tr)

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p()), b.li(b.p(), b.p()))))
}

// Case: splitBlock / splits a paragraph from a heading when a double heading isn't allowed
@(test)
split_block_splits_a_paragraph_from_a_heading_when_a_double_heading_isn_t_allowed :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := heading_schema(t)
	input := checked_fixture(t, schema, b.doc(b.h1("foo<a>bar")))
	tr := b.transaction(t, schema, input)

	handled := commands.split_block(&tr)

	b.expect_command(t, tr, handled, checked_fixture(t, schema, b.doc(b.h1("foo"), b.p("bar"))))
}

// Case: splitBlock / won't try to reset the type of an empty leftover when the schema forbids it
@(test)
split_block_won_t_try_to_reset_the_type_of_an_empty_leftover_when_the_schema_forbids_it :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := heading_schema(t)
	input := checked_fixture(t, schema, b.doc(b.h1("<a>foobar")))
	tr := b.transaction(t, schema, input)

	handled := commands.split_block(&tr)

	b.expect_command(t, tr, handled, checked_fixture(t, schema, b.doc(b.h1(), b.p("foobar"))))
}

// Case: splitBlock / can split an inline node
@(test)
split_block_can_split_an_inline_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := heading_schema(t)
	input := checked_fixture(t, schema, b.doc(b.h1(b.node("span", nil, "ab<a>cd"))))
	tr := b.transaction(t, schema, input)

	handled := commands.split_block(&tr)
	expected := checked_fixture(
		t,
		schema,
		b.doc(b.h1(b.node("span", nil, "ab")), b.p(b.node("span", nil, "cd"))),
	)

	b.expect_command(t, tr, handled, expected)
}

// Case: splitBlock / prefers textblocks
@(test)
split_block_prefers_textblocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.compile(
		t,
		{
			{name = "text", flags = {.Inline}},
			{name = "para", content = "text*"},
			{name = "section", content = "para+"},
			{name = "doc", content = "para* section*"},
		},
	)
	input := checked_fixture(t, schema, b.doc(b.node("para", nil, "he<a>llo")))
	tr := b.transaction(t, schema, input)

	handled := commands.split_block(&tr)

	b.expect_command(
		t,
		tr,
		handled,
		checked_fixture(t, schema, b.doc(b.node("para", nil, "he"), b.node("para", nil, "llo"))),
	)
}

// Case: splitBlockAs / splits to the appropriate type
@(test)
split_block_as_splits_to_the_appropriate_type :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	tr := b.transaction(t, schema, b.doc(b.p("on<a>e")))

	handled := commands.split_block_as(&tr, proc(_: model.Node, _: bool) -> model.Node {
			return {type = "heading", attrs = {"level" = 1}}
		})

	b.expect_command(t, tr, handled, b.doc(b.p("on"), b.h1("<a>e")))
}

// Case: splitBlockAs / passes an end-of-block flag
@(test)
split_block_as_passes_an_end_of_block_flag :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	tr := b.transaction(t, schema, b.doc(b.p("one<a>")))

	handled := commands.split_block_as(&tr, proc(_: model.Node, at_end: bool) -> model.Node {
		if at_end {
			return {type = "code_block"}
		}
		return {}
	})

	b.expect_command(t, tr, handled, b.doc(b.p("one"), b.pre("<a>")))
}

// Case: splitBlockKeepMarks / keeps marks when used after marked text
@(test)
split_block_keep_marks_keeps_marks_when_used_after_marked_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := b.state(t, b.schema(t), b.doc(b.p(b.strong("foo<a>"), "bar")))
	tr := editor.transaction(state)
	testing.expect(t, commands.split_block(&tr, {}, true))
	state = b.applied(t, tr)
	expect_stored_count(t, state, 1)
}

// Case: splitBlockKeepMarks / preserves the stored marks
@(test)
split_block_keep_marks_preserves_the_stored_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := b.state(t, b.schema(t), b.doc(b.p(b.em("foo<a>"))))
	tr := editor.transaction(state)
	testing.expect(t, commands.toggle_mark(&tr, "strong"))
	state = b.applied(t, tr)
	tr = editor.transaction(state)
	testing.expect(t, commands.split_block(&tr, {}, true))
	state = b.applied(t, tr)
	expect_stored_count(t, state, 2)
}
