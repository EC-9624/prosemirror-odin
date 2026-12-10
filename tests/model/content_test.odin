#+feature dynamic-literals
package model_tests

import b "../builders"
import "core:testing"

// Upstream: model/test/test-content.ts

// Case: ContentMatch / matchType / accepts empty content for the empty expr
@(test)
content_match_match_type_accepts_empty_content_for_the_empty_expr :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "", "", true)
}

// Case: ContentMatch / matchType / doesn't accept content in the empty expr
@(test)
content_match_match_type_doesn_t_accept_content_in_the_empty_expr :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "", "image", false)
}

// Case: ContentMatch / matchType / matches nothing to an asterisk
@(test)
content_match_match_type_matches_nothing_to_an_asterisk :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "image*", "", true)
}

// Case: ContentMatch / matchType / matches one element to an asterisk
@(test)
content_match_match_type_matches_one_element_to_an_asterisk :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "image*", "image", true)
}

// Case: ContentMatch / matchType / matches multiple elements to an asterisk
@(test)
content_match_match_type_matches_multiple_elements_to_an_asterisk :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "image*", "image image image image", true)
}

// Case: ContentMatch / matchType / only matches appropriate elements to an asterisk
@(test)
content_match_match_type_only_matches_appropriate_elements_to_an_asterisk :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "image*", "image text", false)
}

// Case: ContentMatch / matchType / matches group members to a group
@(test)
content_match_match_type_matches_group_members_to_a_group :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "inline*", "image text", true)
}

// Case: ContentMatch / matchType / doesn't match non-members to a group
@(test)
content_match_match_type_doesn_t_match_non_members_to_a_group :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "inline*", "paragraph", false)
}

// Case: ContentMatch / matchType / matches an element to a choice expression
@(test)
content_match_match_type_matches_an_element_to_a_choice_expression :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "(paragraph | heading)", "paragraph", true)
}

// Case: ContentMatch / matchType / doesn't match unmentioned elements to a choice expr
@(test)
content_match_match_type_doesn_t_match_unmentioned_elements_to_a_choice_expr :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "(paragraph | heading)", "image", false)
}

// Case: ContentMatch / matchType / matches a simple sequence
@(test)
content_match_match_type_matches_a_simple_sequence :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "paragraph horizontal_rule paragraph", "paragraph horizontal_rule paragraph", true)
}

// Case: ContentMatch / matchType / fails when a sequence is too long
@(test)
content_match_match_type_fails_when_a_sequence_is_too_long :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "paragraph horizontal_rule", "paragraph horizontal_rule paragraph", false)
}

// Case: ContentMatch / matchType / fails when a sequence is too short
@(test)
content_match_match_type_fails_when_a_sequence_is_too_short :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "paragraph horizontal_rule paragraph", "paragraph horizontal_rule", false)
}

// Case: ContentMatch / matchType / fails when a sequence starts incorrectly
@(test)
content_match_match_type_fails_when_a_sequence_starts_incorrectly :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "paragraph horizontal_rule", "horizontal_rule paragraph horizontal_rule", false)
}

// Case: ContentMatch / matchType / accepts a sequence asterisk matching zero elements
@(test)
content_match_match_type_accepts_a_sequence_asterisk_matching_zero_elements :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "heading paragraph*", "heading", true)
}

// Case: ContentMatch / matchType / accepts a sequence asterisk matching multiple elts
@(test)
content_match_match_type_accepts_a_sequence_asterisk_matching_multiple_elts :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "heading paragraph*", "heading paragraph paragraph", true)
}

// Case: ContentMatch / matchType / accepts a sequence plus matching one element
@(test)
content_match_match_type_accepts_a_sequence_plus_matching_one_element :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "heading paragraph+", "heading paragraph", true)
}

// Case: ContentMatch / matchType / accepts a sequence plus matching multiple elts
@(test)
content_match_match_type_accepts_a_sequence_plus_matching_multiple_elts :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "heading paragraph+", "heading paragraph paragraph", true)
}

// Case: ContentMatch / matchType / fails when a sequence plus has no elements
@(test)
content_match_match_type_fails_when_a_sequence_plus_has_no_elements :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "heading paragraph+", "heading", false)
}

// Case: ContentMatch / matchType / fails when a sequence plus misses its start
@(test)
content_match_match_type_fails_when_a_sequence_plus_misses_its_start :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "heading paragraph+", "paragraph paragraph", false)
}

// Case: ContentMatch / matchType / accepts an optional element being present
@(test)
content_match_match_type_accepts_an_optional_element_being_present :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "image?", "image", true)
}

// Case: ContentMatch / matchType / accepts an optional element being missing
@(test)
content_match_match_type_accepts_an_optional_element_being_missing :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "image?", "", true)
}

// Case: ContentMatch / matchType / fails when an optional element is present twice
@(test)
content_match_match_type_fails_when_an_optional_element_is_present_twice :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "image?", "image image", false)
}

// Case: ContentMatch / matchType / accepts a nested repeat
@(test)
content_match_match_type_accepts_a_nested_repeat :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "(heading paragraph+)+", "heading paragraph heading paragraph paragraph", true)
}

// Case: ContentMatch / matchType / fails on extra input after a nested repeat
@(test)
content_match_match_type_fails_on_extra_input_after_a_nested_repeat :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "(heading paragraph+)+", "heading paragraph heading paragraph paragraph horizontal_rule", false)
}

// Case: ContentMatch / matchType / accepts a matching count
@(test)
content_match_match_type_accepts_a_matching_count :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2}", "hard_break hard_break", true)
}

// Case: ContentMatch / matchType / rejects a count that comes up short
@(test)
content_match_match_type_rejects_a_count_that_comes_up_short :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2}", "hard_break", false)
}

// Case: ContentMatch / matchType / rejects a count that has too many elements
@(test)
content_match_match_type_rejects_a_count_that_has_too_many_elements :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2}", "hard_break hard_break hard_break", false)
}

// Case: ContentMatch / matchType / accepts a count on the lower bound
@(test)
content_match_match_type_accepts_a_count_on_the_lower_bound :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2, 4}", "hard_break hard_break", true)
}

// Case: ContentMatch / matchType / accepts a count on the upper bound
@(test)
content_match_match_type_accepts_a_count_on_the_upper_bound :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2, 4}", "hard_break hard_break hard_break hard_break", true)
}

// Case: ContentMatch / matchType / accepts a count between the bounds
@(test)
content_match_match_type_accepts_a_count_between_the_bounds :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2, 4}", "hard_break hard_break hard_break", true)
}

// Case: ContentMatch / matchType / rejects a sequence with too few elements
@(test)
content_match_match_type_rejects_a_sequence_with_too_few_elements :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2, 4}", "hard_break", false)
}

// Case: ContentMatch / matchType / rejects a sequence with too many elements
@(test)
content_match_match_type_rejects_a_sequence_with_too_many_elements :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2, 4}", "hard_break hard_break hard_break hard_break hard_break", false)
}

// Case: ContentMatch / matchType / rejects a sequence with a bad element after it
@(test)
content_match_match_type_rejects_a_sequence_with_a_bad_element_after_it :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2, 4} text*", "hard_break hard_break image", false)
}

// Case: ContentMatch / matchType / accepts a sequence with a matching element after it
@(test)
content_match_match_type_accepts_a_sequence_with_a_matching_element_after_it :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2, 4} image?", "hard_break hard_break image", true)
}

// Case: ContentMatch / matchType / accepts an open range
@(test)
content_match_match_type_accepts_an_open_range :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2,}", "hard_break hard_break", true)
}

// Case: ContentMatch / matchType / accepts an open range matching many
@(test)
content_match_match_type_accepts_an_open_range_matching_many :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2,}", "hard_break hard_break hard_break hard_break", true)
}

// Case: ContentMatch / matchType / rejects an open range with too few elements
@(test)
content_match_match_type_rejects_an_open_range_with_too_few_elements :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_match(t, "hard_break{2,}", "hard_break", false)
}

// Case: ContentMatch / fillBefore / returns the empty fragment when things match
@(test)
content_match_fill_before_returns_the_empty_fragment_when_things_match :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"paragraph horizontal_rule paragraph",
		b.doc(b.p(), b.hr()),
		b.doc(b.p()),
		b.doc())
}

// Case: ContentMatch / fillBefore / adds a node when necessary
@(test)
content_match_fill_before_adds_a_node_when_necessary :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"paragraph horizontal_rule paragraph",
		b.doc(b.p()),
		b.doc(b.p()),
		b.doc(b.hr()))
}

// Case: ContentMatch / fillBefore / accepts an asterisk across the bound
@(test)
content_match_fill_before_accepts_an_asterisk_across_the_bound :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"hard_break*",
		b.p(b.br()),
		b.p(b.br()),
		b.p())
}

// Case: ContentMatch / fillBefore / accepts an asterisk only on the left
@(test)
content_match_fill_before_accepts_an_asterisk_only_on_the_left :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"hard_break*",
		b.p(b.br()),
		b.p(),
		b.p())
}

// Case: ContentMatch / fillBefore / accepts an asterisk only on the right
@(test)
content_match_fill_before_accepts_an_asterisk_only_on_the_right :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"hard_break*",
		b.p(),
		b.p(b.br()),
		b.p())
}

// Case: ContentMatch / fillBefore / accepts an asterisk with no elements
@(test)
content_match_fill_before_accepts_an_asterisk_with_no_elements :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"hard_break*",
		b.p(),
		b.p(),
		b.p())
}

// Case: ContentMatch / fillBefore / accepts a plus across the bound
@(test)
content_match_fill_before_accepts_a_plus_across_the_bound :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"hard_break+",
		b.p(b.br()),
		b.p(b.br()),
		b.p())
}

// Case: ContentMatch / fillBefore / adds an element for a content-less plus
@(test)
content_match_fill_before_adds_an_element_for_a_content_less_plus :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"hard_break+",
		b.p(),
		b.p(),
		b.p(b.br()))
}

// Case: ContentMatch / fillBefore / fails for a mismatched plus
@(test)
content_match_fill_before_fails_for_a_mismatched_plus :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"hard_break+",
		b.p(),
		b.p(b.img()),
		{})
}

// Case: ContentMatch / fillBefore / accepts asterisk with content on both sides
@(test)
content_match_fill_before_accepts_asterisk_with_content_on_both_sides :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"heading* paragraph*",
		b.doc(b.h1()),
		b.doc(b.p()),
		b.doc())
}

// Case: ContentMatch / fillBefore / accepts asterisk with no content after
@(test)
content_match_fill_before_accepts_asterisk_with_no_content_after :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"heading* paragraph*",
		b.doc(b.h1()),
		b.doc(),
		b.doc())
}

// Case: ContentMatch / fillBefore / accepts plus with content on both sides
@(test)
content_match_fill_before_accepts_plus_with_content_on_both_sides :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"heading+ paragraph+",
		b.doc(b.h1()),
		b.doc(b.p()),
		b.doc())
}

// Case: ContentMatch / fillBefore / accepts plus with no content after
@(test)
content_match_fill_before_accepts_plus_with_no_content_after :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"heading+ paragraph+",
		b.doc(b.h1()),
		b.doc(),
		b.doc(b.p()))
}

// Case: ContentMatch / fillBefore / adds elements to match a count
@(test)
content_match_fill_before_adds_elements_to_match_a_count :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"hard_break{3}",
		b.p(b.br()),
		b.p(b.br()),
		b.p(b.br()))
}

// Case: ContentMatch / fillBefore / fails when there are too many elements
@(test)
content_match_fill_before_fails_when_there_are_too_many_elements :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"hard_break{3}",
		b.p(b.br(), b.br()),
		b.p(b.br(), b.br()),
		{})
}

// Case: ContentMatch / fillBefore / adds elements for two counted groups
@(test)
content_match_fill_before_adds_elements_for_two_counted_groups :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"code_block{2} paragraph{2}",
		b.doc(b.pre()),
		b.doc(b.p()),
		b.doc(b.pre(), b.p()))
}

// Case: ContentMatch / fillBefore / doesn't include optional elements
@(test)
content_match_fill_before_doesn_t_include_optional_elements :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fill(t,
		"heading paragraph? horizontal_rule",
		b.doc(b.h1()),
		b.doc(),
		b.doc(b.hr()))
}

// Case: ContentMatch / fillBefore / completes a sequence
@(test)
content_match_fill_before_completes_a_sequence :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_two_fills(t,
		"paragraph horizontal_rule paragraph horizontal_rule paragraph",
		b.doc(b.p()),
		b.doc(b.p()),
		b.doc(b.p()),
		b.doc(b.hr()),
		b.doc(b.hr()))
}

// Case: ContentMatch / fillBefore / accepts plus across two bounds
@(test)
content_match_fill_before_accepts_plus_across_two_bounds :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_two_fills(t,
		"code_block+ paragraph+",
		b.doc(b.pre()),
		b.doc(b.pre()),
		b.doc(b.p()),
		b.doc(),
		b.doc())
}

// Case: ContentMatch / fillBefore / fills a plus from empty input
@(test)
content_match_fill_before_fills_a_plus_from_empty_input :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_two_fills(t,
		"code_block+ paragraph+",
		b.doc(),
		b.doc(),
		b.doc(),
		b.doc(),
		b.doc(b.pre(), b.p()))
}

// Case: ContentMatch / fillBefore / completes a count
@(test)
content_match_fill_before_completes_a_count :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_two_fills(t,
		"code_block{3} paragraph{3}",
		b.doc(b.pre()),
		b.doc(b.p()),
		b.doc(),
		b.doc(b.pre(), b.pre()),
		b.doc(b.p(), b.p()))
}

// Case: ContentMatch / fillBefore / fails on non-matching elements
@(test)
content_match_fill_before_fails_on_non_matching_elements :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_two_fills(t,
		"paragraph*",
		b.doc(b.p()),
		b.doc(b.pre()),
		b.doc(b.p()),
		{})
}

// Case: ContentMatch / fillBefore / completes a plus across two bounds
@(test)
content_match_fill_before_completes_a_plus_across_two_bounds :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_two_fills(t,
		"paragraph{4}",
		b.doc(b.p()),
		b.doc(b.p()),
		b.doc(b.p()),
		b.doc(),
		b.doc(b.p()))
}

// Case: ContentMatch / fillBefore / refuses to complete an overflown count across two bounds
@(test)
content_match_fill_before_refuses_to_complete_an_overflown_count_across_two_bounds :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_two_fills(t,
		"paragraph{2}",
		b.doc(b.p()),
		b.doc(b.p()),
		b.doc(b.p()),
		{})
}
