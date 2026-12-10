#+feature dynamic-literals
package transform_tests

import b "../builders"
import "core:testing"

// Upstream: transform/test/test-droppoint.ts

// Case: dropPoint / finds a point right at the given location
@(test)
drop_point_finds_a_point_right_at_the_given_location :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_drop_point(t,
		b.doc(b.p("a<a>")),
		b.p("<a>b<b>"),
		2)
}

// Case: dropPoint / finds a point in a parent node
@(test)
drop_point_finds_a_point_in_a_parent_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_drop_point(t,
		b.doc(b.blockquote(b.p("a<a>"), b.p("b"))),
		b.doc("<a>", b.p("c"), "<b>"),
		4)
}

// Case: dropPoint / prefers the side closer to the given position
@(test)
drop_point_prefers_the_side_closer_to_the_given_position :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_drop_point(t,
		b.doc(b.blockquote(b.p("<a>a"), b.p("b"))),
		b.doc("<a>", b.p("c"), "<b>"),
		1)
}

// Case: dropPoint / will try the position on the other side of a parent
@(test)
drop_point_will_try_the_position_on_the_other_side_of_a_parent :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_drop_point(t,
		b.doc(b.ul(b.li(b.p("<a>a")))),
		b.doc("<a>", b.ul(b.li(b.p("b"))), "<b>"),
		5)
}

// Case: dropPoint / allows the slice to be wrapped
@(test)
drop_point_allows_the_slice_to_be_wrapped :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_drop_point(t,
		b.doc(b.p("a"), "<a>", b.p("b")),
		b.doc("<a>", b.li(b.p("c")), "<b>"),
		3)
}

// Case: dropPoint / prefers positions that don't require wrapping
@(test)
drop_point_prefers_positions_that_don_t_require_wrapping :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_drop_point(t,
		b.doc(b.ul(b.li(b.p("a"), "<a>", b.p("bc")))),
		b.doc("<a>", b.li(b.p("c")), "<b>"),
		1)
}
