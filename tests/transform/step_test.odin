#+feature dynamic-literals
package transform_tests

import b "../builders"
import "core:testing"

// Upstream: transform/test/test-step.ts

// Case: Step / merge / merges typing changes
@(test)
step_merge_merges_typing_changes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {2, 2, "a"}, {3, 3, "b"}, true)
}

// Case: Step / merge / merges inverse typing
@(test)
step_merge_merges_inverse_typing :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {2, 2, "a"}, {2, 2, "b"}, true)
}

// Case: Step / merge / doesn't merge separated typing
@(test)
step_merge_doesn_t_merge_separated_typing :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {2, 2, "a"}, {4, 4, "b"}, false)
}

// Case: Step / merge / doesn't merge inverted separated typing
@(test)
step_merge_doesn_t_merge_inverted_separated_typing :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {3, 3, "a"}, {2, 2, "b"}, false)
}

// Case: Step / merge / merges adjacent backspaces
@(test)
step_merge_merges_adjacent_backspaces :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {3, 4, nil}, {2, 3, nil}, true)
}

// Case: Step / merge / merges adjacent deletes
@(test)
step_merge_merges_adjacent_deletes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {2, 3, nil}, {2, 3, nil}, true)
}

// Case: Step / merge / doesn't merge separate backspaces
@(test)
step_merge_doesn_t_merge_separate_backspaces :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {1, 2, nil}, {2, 3, nil}, false)
}

// Case: Step / merge / merges backspace and type
@(test)
step_merge_merges_backspace_and_type :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {2, 3, nil}, {2, 2, "x"}, true)
}

// Case: Step / merge / merges longer adjacent inserts
@(test)
step_merge_merges_longer_adjacent_inserts :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {2, 2, "quux"}, {6, 6, "baz"}, true)
}

// Case: Step / merge / merges inverted longer inserts
@(test)
step_merge_merges_inverted_longer_inserts :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {2, 2, "quux"}, {2, 2, "baz"}, true)
}

// Case: Step / merge / merges longer deletes
@(test)
step_merge_merges_longer_deletes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {2, 5, nil}, {2, 4, nil}, true)
}

// Case: Step / merge / merges inverted longer deletes
@(test)
step_merge_merges_inverted_longer_deletes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {4, 6, nil}, {2, 4, nil}, true)
}

// Case: Step / merge / merges overwrites
@(test)
step_merge_merges_overwrites :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {3, 4, "x"}, {4, 5, "y"}, true)
}

// Case: Step / merge / merges adding adjacent styles
@(test)
step_merge_merges_adding_adjacent_styles :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {1, 2, "+em"}, {2, 4, "+em"}, true)
}

// Case: Step / merge / merges adding overlapping styles
@(test)
step_merge_merges_adding_overlapping_styles :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {1, 3, "+em"}, {2, 4, "+em"}, true)
}

// Case: Step / merge / doesn't merge separate styles
@(test)
step_merge_doesn_t_merge_separate_styles :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {1, 2, "+em"}, {3, 4, "+em"}, false)
}

// Case: Step / merge / merges removing adjacent styles
@(test)
step_merge_merges_removing_adjacent_styles :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {1, 2, "-em"}, {2, 4, "-em"}, true)
}

// Case: Step / merge / merges removing overlapping styles
@(test)
step_merge_merges_removing_overlapping_styles :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {1, 3, "-em"}, {2, 4, "-em"}, true)
}

// Case: Step / merge / doesn't merge removing separate styles
@(test)
step_merge_doesn_t_merge_removing_separate_styles :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_merge(t, {1, 2, "-em"}, {3, 4, "-em"}, false)
}
