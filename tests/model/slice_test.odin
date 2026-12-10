#+feature dynamic-literals
package model_tests

import b "../builders"
import "pm:model"
import "core:testing"

// Upstream: model/test/test-slice.ts

// Case: Node / slice / can cut half a paragraph
@(test)
node_slice_can_cut_half_a_paragraph :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("hello<b> world")),
		b.doc(b.p("hello")),
		0,
		1)
}

// Case: Node / slice / can cut to the end of a pragraph
@(test)
node_slice_can_cut_to_the_end_of_a_pragraph :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("hello<b>")),
		b.doc(b.p("hello")),
		0,
		1)
}

// Case: Node / slice / leaves off extra content
@(test)
node_slice_leaves_off_extra_content :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("hello<b> world"), b.p("rest")),
		b.doc(b.p("hello")),
		0,
		1)
}

// Case: Node / slice / preserves styles
@(test)
node_slice_preserves_styles :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("hello ", b.em("WOR<b>LD"))),
		b.doc(b.p("hello ", b.em("WOR"))),
		0,
		1)
}

// Case: Node / slice / can cut multiple blocks
@(test)
node_slice_can_cut_multiple_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("a"), b.p("b<b>")),
		b.doc(b.p("a"), b.p("b")),
		0,
		1)
}

// Case: Node / slice / can cut to a top-level position
@(test)
node_slice_can_cut_to_a_top_level_position :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("a"), "<b>", b.p("b")),
		b.doc(b.p("a")),
		0,
		0)
}

// Case: Node / slice / can cut to a deep position
@(test)
node_slice_can_cut_to_a_deep_position :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.blockquote(b.ul(b.li(b.p("a")), b.li(b.p("b<b>"))))),
		b.doc(b.blockquote(b.ul(b.li(b.p("a")), b.li(b.p("b"))))),
		0,
		4)
}

// Case: Node / slice / can cut everything after a position
@(test)
node_slice_can_cut_everything_after_a_position :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("hello<a> world")),
		b.doc(b.p(" world")),
		1,
		0)
}

// Case: Node / slice / can cut from the start of a textblock
@(test)
node_slice_can_cut_from_the_start_of_a_textblock :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("<a>hello")),
		b.doc(b.p("hello")),
		1,
		0)
}

// Case: Node / slice / leaves off extra content before
@(test)
node_slice_leaves_off_extra_content_before :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("foo"), b.p("bar<a>baz")),
		b.doc(b.p("baz")),
		1,
		0)
}

// Case: Node / slice / preserves styles after cut
@(test)
node_slice_preserves_styles_after_cut :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("a sentence with an ", b.em("emphasized ", b.a("li<a>nk")), " in it")),
		b.doc(b.p(b.em(b.a("nk")), " in it")),
		1,
		0)
}

// Case: Node / slice / preserves styles started after cut
@(test)
node_slice_preserves_styles_started_after_cut :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("a ", b.em("sentence"), " wi<a>th ", b.em("text"), " in it")),
		b.doc(b.p("th ", b.em("text"), " in it")),
		1,
		0)
}

// Case: Node / slice / can cut from a top-level position
@(test)
node_slice_can_cut_from_a_top_level_position :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("a"), "<a>", b.p("b")),
		b.doc(b.p("b")),
		0,
		0)
}

// Case: Node / slice / can cut from a deep position
@(test)
node_slice_can_cut_from_a_deep_position :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.blockquote(b.ul(b.li(b.p("a")), b.li(b.p("<a>b"))))),
		b.doc(b.blockquote(b.ul(b.li(b.p("b"))))),
		4,
		0)
}

// Case: Node / slice / can cut part of a text node
@(test)
node_slice_can_cut_part_of_a_text_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("hell<a>o wo<b>rld")),
		b.p("o wo"),
		0,
		0)
}

// Case: Node / slice / can cut across paragraphs
@(test)
node_slice_can_cut_across_paragraphs :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("on<a>e"), b.p("t<b>wo")),
		b.doc(b.p("e"), b.p("t")),
		1,
		1)
}

// Case: Node / slice / can cut part of marked text
@(test)
node_slice_can_cut_part_of_marked_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.p("here's noth<a>ing and ", b.em("here's e<b>m"))),
		b.p("ing and ", b.em("here's e")),
		0,
		0)
}

// Case: Node / slice / can cut across different depths
@(test)
node_slice_can_cut_across_different_depths :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.ul(b.li(b.p("hello")), b.li(b.p("wo<a>rld")), b.li(b.p("x"))), b.p(b.em("bo<b>o"))),
		b.doc(b.ul(b.li(b.p("rld")), b.li(b.p("x"))), b.p(b.em("bo"))),
		3,
		1)
}

// Case: Node / slice / can cut between deeply nested nodes
@(test)
node_slice_can_cut_between_deeply_nested_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_slice(t,
		b.doc(b.blockquote(b.p("foo<a>bar"), b.ul(b.li(b.p("a")), b.li(b.p("b"), "<b>", b.p("c"))), b.p("d"))),
		b.blockquote(b.p("bar"), b.ul(b.li(b.p("a")), b.li(b.p("b")))),
		1,
		2)
}

// Case: Node / slice / can include parents
@(test)
node_slice_can_include_parents :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	source := b.doc(b.blockquote(b.p("fo<a>o"), b.p("bar<b>")))
	s := tagged_slice(t, b.schema(t), source, true)
	testing.expect_value(t, model.slice_debug(s), `<blockquote(paragraph("o"), paragraph("bar"))>(2,2)`)
}
