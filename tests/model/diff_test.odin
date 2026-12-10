#+feature dynamic-literals
package model_tests

import b "../builders"
import "core:testing"

// Upstream: model/test/test-diff.ts

// Case: Fragment / findDiffStart / returns null for identical nodes
@(test)
fragment_find_diff_start_returns_null_for_identical_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("a", b.em("b")), b.p("hello"), b.blockquote(b.h1("bye"))),
		b.doc(b.p("a", b.em("b")), b.p("hello"), b.blockquote(b.h1("bye"))),
		false)
}

// Case: Fragment / findDiffStart / notices when one node is longer
@(test)
fragment_find_diff_start_notices_when_one_node_is_longer :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("a", b.em("b")), b.p("hello"), b.blockquote(b.h1("bye")), "<a>"),
		b.doc(b.p("a", b.em("b")), b.p("hello"), b.blockquote(b.h1("bye")), b.p("oops")),
		false)
}

// Case: Fragment / findDiffStart / notices when one node is shorter
@(test)
fragment_find_diff_start_notices_when_one_node_is_shorter :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("a", b.em("b")), b.p("hello"), b.blockquote(b.h1("bye")), "<a>", b.p("oops")),
		b.doc(b.p("a", b.em("b")), b.p("hello"), b.blockquote(b.h1("bye"))),
		false)
}

// Case: Fragment / findDiffStart / notices differing marks
@(test)
fragment_find_diff_start_notices_differing_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("a<a>", b.em("b"))),
		b.doc(b.p("a", b.strong("b"))),
		false)
}

// Case: Fragment / findDiffStart / stops at longer text
@(test)
fragment_find_diff_start_stops_at_longer_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("foo<a>bar", b.em("b"))),
		b.doc(b.p("foo", b.em("b"))),
		false)
}

// Case: Fragment / findDiffStart / stops at a different character
@(test)
fragment_find_diff_start_stops_at_a_different_character :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("foo<a>bar")),
		b.doc(b.p("foocar")),
		false)
}

// Case: Fragment / findDiffStart / stops at a different node type
@(test)
fragment_find_diff_start_stops_at_a_different_node_type :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("a"), "<a>", b.p("b")),
		b.doc(b.p("a"), b.h1("b")),
		false)
}

// Case: Fragment / findDiffStart / works when the difference is at the start
@(test)
fragment_find_diff_start_works_when_the_difference_is_at_the_start :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc("<a>", b.p("b")),
		b.doc(b.h1("b")),
		false)
}

// Case: Fragment / findDiffStart / notices a different attribute
@(test)
fragment_find_diff_start_notices_a_different_attribute :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("a"), "<a>", b.h1("foo")),
		b.doc(b.p("a"), b.h2("foo")),
		false)
}

// Case: Fragment / findDiffStart / doesn't start in the middle of a surrogate pair
@(test)
fragment_find_diff_start_doesn_t_start_in_the_middle_of_a_surrogate_pair :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("<a>𝛿")),
		b.doc(b.p("𝛾")),
		false)
}

// Case: Fragment / findDiffEnd / returns null when there is no difference
@(test)
fragment_find_diff_end_returns_null_when_there_is_no_difference :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("a", b.em("b")), b.p("hello"), b.blockquote(b.h1("bye"))),
		b.doc(b.p("a", b.em("b")), b.p("hello"), b.blockquote(b.h1("bye"))),
		true)
}

// Case: Fragment / findDiffEnd / notices when the second doc is longer
@(test)
fragment_find_diff_end_notices_when_the_second_doc_is_longer :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc("<a>", b.p("a", b.em("b")), b.p("hello"), b.blockquote(b.h1("bye"))),
		b.doc(b.p("oops"), b.p("a", b.em("b")), b.p("hello"), b.blockquote(b.h1("bye"))),
		true)
}

// Case: Fragment / findDiffEnd / notices when the second doc is shorter
@(test)
fragment_find_diff_end_notices_when_the_second_doc_is_shorter :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("oops"), "<a>", b.p("a", b.em("b")), b.p("hello"), b.blockquote(b.h1("bye"))),
		b.doc(b.p("a", b.em("b")), b.p("hello"), b.blockquote(b.h1("bye"))),
		true)
}

// Case: Fragment / findDiffEnd / notices different styles
@(test)
fragment_find_diff_end_notices_different_styles :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("a", b.em("b"), "<a>c")),
		b.doc(b.p("a", b.strong("b"), "c")),
		true)
}

// Case: Fragment / findDiffEnd / spots longer text
@(test)
fragment_find_diff_end_spots_longer_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("bar<a>foo", b.em("b"))),
		b.doc(b.p("foo", b.em("b"))),
		true)
}

// Case: Fragment / findDiffEnd / spots different text
@(test)
fragment_find_diff_end_spots_different_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("foob<a>ar")),
		b.doc(b.p("foocar")),
		true)
}

// Case: Fragment / findDiffEnd / notices different nodes
@(test)
fragment_find_diff_end_notices_different_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("a"), "<a>", b.p("b")),
		b.doc(b.h1("a"), b.p("b")),
		true)
}

// Case: Fragment / findDiffEnd / notices a difference at the end
@(test)
fragment_find_diff_end_notices_a_difference_at_the_end :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("b"), "<a>"),
		b.doc(b.h1("b")),
		true)
}

// Case: Fragment / findDiffEnd / handles a similar start
@(test)
fragment_find_diff_end_handles_a_similar_start :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc("<a>", b.p("hello")),
		b.doc(b.p("hey"), b.p("hello")),
		true)
}

// Case: Fragment / findDiffEnd / doesn't end in the middle of a surrogate pair
@(test)
fragment_find_diff_end_doesn_t_end_in_the_middle_of_a_surrogate_pair :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_diff(t,
		b.doc(b.p("𝋾<a>")),
		b.doc(b.p("𝛾")),
		true)
}
