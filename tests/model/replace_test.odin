#+feature dynamic-literals
package model_tests

import b "../builders"
import "core:testing"

// Upstream: model/test/test-replace.ts

// Case: Node / replace / joins on delete
@(test)
node_replace_joins_on_delete :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.p("on<a>e"), b.p("t<b>wo")),
		{},
		b.doc(b.p("onwo")))
}

// Case: Node / replace / merges matching blocks
@(test)
node_replace_merges_matching_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.p("on<a>e"), b.p("t<b>wo")),
		b.doc(b.p("xx<a>xx"), b.p("yy<b>yy")),
		b.doc(b.p("onxx"), b.p("yywo")))
}

// Case: Node / replace / merges when adding text
@(test)
node_replace_merges_when_adding_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.p("on<a>e"), b.p("t<b>wo")),
		b.doc(b.p("<a>H<b>")),
		b.doc(b.p("onHwo")))
}

// Case: Node / replace / can insert text
@(test)
node_replace_can_insert_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.p("before"), b.p("on<a><b>e"), b.p("after")),
		b.doc(b.p("<a>H<b>")),
		b.doc(b.p("before"), b.p("onHe"), b.p("after")))
}

// Case: Node / replace / doesn't merge non-matching blocks
@(test)
node_replace_doesn_t_merge_non_matching_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.p("on<a>e"), b.p("t<b>wo")),
		b.doc(b.h1("<a>H<b>")),
		b.doc(b.p("onHwo")))
}

// Case: Node / replace / can merge a nested node
@(test)
node_replace_can_merge_a_nested_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.blockquote(b.blockquote(b.p("on<a>e"), b.p("t<b>wo")))),
		b.doc(b.p("<a>H<b>")),
		b.doc(b.blockquote(b.blockquote(b.p("onHwo")))))
}

// Case: Node / replace / can replace within a block
@(test)
node_replace_can_replace_within_a_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.blockquote(b.p("a<a>bc<b>d"))),
		b.doc(b.p("x<a>y<b>z")),
		b.doc(b.blockquote(b.p("ayd"))))
}

// Case: Node / replace / can insert a lopsided slice
@(test)
node_replace_can_insert_a_lopsided_slice :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.blockquote(b.blockquote(b.p("on<a>e"), b.p("two"), "<b>", b.p("three")))),
		b.doc(b.blockquote(b.p("aa<a>aa"), b.p("bb"), b.p("cc"), "<b>", b.p("dd"))),
		b.doc(b.blockquote(b.blockquote(b.p("onaa"), b.p("bb"), b.p("cc"), b.p("three")))))
}

// Case: Node / replace / can insert a deep, lopsided slice
@(test)
node_replace_can_insert_a_deep_lopsided_slice :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.blockquote(b.blockquote(b.p("on<a>e"), b.p("two"), b.p("three")), "<b>", b.p("x"))),
		b.doc(b.blockquote(b.p("aa<a>aa"), b.p("bb"), b.p("cc")), "<b>", b.p("dd")),
		b.doc(b.blockquote(b.blockquote(b.p("onaa"), b.p("bb"), b.p("cc")), b.p("x"))))
}

// Case: Node / replace / can merge multiple levels
@(test)
node_replace_can_merge_multiple_levels :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.blockquote(b.blockquote(b.p("hell<a>o"))), b.blockquote(b.blockquote(b.p("<b>a")))),
		{},
		b.doc(b.blockquote(b.blockquote(b.p("hella")))))
}

// Case: Node / replace / can merge multiple levels while inserting
@(test)
node_replace_can_merge_multiple_levels_while_inserting :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.blockquote(b.blockquote(b.p("hell<a>o"))), b.blockquote(b.blockquote(b.p("<b>a")))),
		b.doc(b.p("<a>i<b>")),
		b.doc(b.blockquote(b.blockquote(b.p("hellia")))))
}

// Case: Node / replace / can insert a split
@(test)
node_replace_can_insert_a_split :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.p("foo<a><b>bar")),
		b.doc(b.p("<a>x"), b.p("y<b>")),
		b.doc(b.p("foox"), b.p("ybar")))
}

// Case: Node / replace / can insert a deep split
@(test)
node_replace_can_insert_a_deep_split :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.blockquote(b.p("foo<a>x<b>bar"))),
		b.doc(b.blockquote(b.p("<a>x")), b.blockquote(b.p("y<b>"))),
		b.doc(b.blockquote(b.p("foox")), b.blockquote(b.p("ybar"))))
}

// Case: Node / replace / can add a split one level up
@(test)
node_replace_can_add_a_split_one_level_up :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.blockquote(b.p("foo<a>u"), b.p("v<b>bar"))),
		b.doc(b.blockquote(b.p("<a>x")), b.blockquote(b.p("y<b>"))),
		b.doc(b.blockquote(b.p("foox")), b.blockquote(b.p("ybar"))))
}

// Case: Node / replace / keeps the node type of the left node
@(test)
node_replace_keeps_the_node_type_of_the_left_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.h1("foo<a>bar"), "<b>"),
		b.doc(b.p("foo<a>baz"), "<b>"),
		b.doc(b.h1("foobaz")))
}

// Case: Node / replace / keeps the node type even when empty
@(test)
node_replace_keeps_the_node_type_even_when_empty :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.h1("<a>bar"), "<b>"),
		b.doc(b.p("foo<a>baz"), "<b>"),
		b.doc(b.h1("baz")))
}

// Case: Node / replace / doesn't allow the left side to be too deep
@(test)
node_replace_doesn_t_allow_the_left_side_to_be_too_deep :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.p("<a><b>")),
		b.doc(b.blockquote(b.p("<a>")), "<b>"),
		{},
		"deeper")
}

// Case: Node / replace / doesn't allow a depth mismatch
@(test)
node_replace_doesn_t_allow_a_depth_mismatch :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.p("<a><b>")),
		b.doc("<a>", b.p("<b>")),
		{},
		"inconsistent")
}

// Case: Node / replace / rejects a bad fit
@(test)
node_replace_rejects_a_bad_fit :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc("<a><b>"),
		b.doc(b.p("<a>foo<b>")),
		{},
		"invalid content")
}

// Case: Node / replace / rejects unjoinable content
@(test)
node_replace_rejects_unjoinable_content :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.ul(b.li(b.p("a")), "<a>"), "<b>"),
		b.doc(b.p("foo", "<a>"), "<b>"),
		{},
		"cannot join")
}

// Case: Node / replace / rejects an unjoinable delete
@(test)
node_replace_rejects_an_unjoinable_delete :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.blockquote(b.p("a"), "<a>"), b.ul("<b>", b.li(b.p("b")))),
		{},
		{},
		"cannot join")
}

// Case: Node / replace / check content validity
@(test)
node_replace_check_content_validity :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_replacement(t,
		b.doc(b.blockquote("<a>", b.p("hi")), "<b>"),
		b.doc(b.blockquote("hi", "<a>"), "<b>"),
		{},
		"invalid content")
}
