#+feature dynamic-literals
package transform_tests

import b "../builders"
import tx "pm:transform"
import "core:testing"

// Upstream: transform/test/test-mapping.ts

// Case: Mapping / can map through a single insertion
@(test)
mapping_can_map_through_a_single_insertion :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := mapping({{2, 0, 4}})
	expect_mapped(t, m, {mapped(0, 0), mapped(2, 6), mapped(2, 2, -1), mapped(3, 7)})
}

// Case: Mapping / can map through a single deletion
@(test)
mapping_can_map_through_a_single_deletion :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := mapping({{2, 4, 0}})
	expect_mapped(t, m, {
		mapped(0, 0), mapped(2, 2, -1), mapped(3, 2, 1, lossy = true),
		mapped(6, 2, 1), mapped(6, 2, -1, lossy = true), mapped(7, 3),
	})
}

// Case: Mapping / can map through a single replace
@(test)
mapping_can_map_through_a_single_replace :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := mapping({{2, 4, 4}})
	expect_mapped(t, m, {
		mapped(0, 0), mapped(2, 2, 1), mapped(4, 6, 1, lossy = true),
		mapped(4, 2, -1, lossy = true), mapped(6, 6, -1), mapped(8, 8),
	})
}

// Case: Mapping / can map through a mirrorred delete-insert
@(test)
mapping_can_map_through_a_mirrorred_delete_insert :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := mapping({{2, 4, 0}, {2, 0, 4}}, {{0, 1}})
	expect_mapped(t, m, {mapped(0, 0), mapped(2, 2), mapped(4, 4), mapped(6, 6), mapped(7, 7)})
}

// Case: Mapping / cap map through a mirrorred insert-delete
@(test)
mapping_cap_map_through_a_mirrorred_insert_delete :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := mapping({{2, 0, 4}, {2, 4, 0}}, {{0, 1}})
	expect_mapped(t, m, {mapped(0, 0), mapped(2, 2), mapped(3, 3)})
}

// Case: Mapping / can map through an delete-insert with an insert in between
@(test)
mapping_can_map_through_an_delete_insert_with_an_insert_in_between :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := mapping({{2, 4, 0}, {1, 0, 1}, {3, 0, 4}}, {{0, 2}})
	expect_mapped(t, m, {mapped(0, 0), mapped(1, 2), mapped(4, 5), mapped(6, 7), mapped(7, 8)})
}

// Case: Mapping / assigns the correct deleted flags when deletions happen before
@(test)
mapping_assigns_the_correct_deleted_flags_when_deletions_happen_before :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_deleted(t, mapping({{0, 2, 0}}), 2, -1, "db")
	expect_deleted(t, mapping({{0, 2, 0}}), 2, 1, "b")
	expect_deleted(t, mapping({{0, 2, 2}}), 2, -1, "db")
	expect_deleted(t, mapping({{0, 1, 0}, {0, 1, 0}}), 2, -1, "db")
	expect_deleted(t, mapping({{0, 1, 0}}), 2, -1, "")
}

// Case: Mapping / assigns the correct deleted flags when deletions happen after
@(test)
mapping_assigns_the_correct_deleted_flags_when_deletions_happen_after :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_deleted(t, mapping({{2, 2, 0}}), 2, -1, "a")
	expect_deleted(t, mapping({{2, 2, 0}}), 2, 1, "da")
	expect_deleted(t, mapping({{2, 2, 2}}), 2, 1, "da")
	expect_deleted(t, mapping({{2, 1, 0}, {2, 1, 0}}), 2, 1, "da")
	expect_deleted(t, mapping({{3, 2, 0}}), 2, -1, "")
}

// Case: Mapping / assigns the correct deleted flags when deletions happen across
@(test)
mapping_assigns_the_correct_deleted_flags_when_deletions_happen_across :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_deleted(t, mapping({{0, 4, 0}}), 2, -1, "dbax")
	expect_deleted(t, mapping({{0, 4, 0}}), 2, 1, "dbax")
	expect_deleted(t, mapping({{0, 4, 0}}), 2, 1, "dbax")
	expect_deleted(t, mapping({{0, 1, 0}, {4, 1, 0}, {0, 3, 0}}), 2, 1, "dbax")
}

// Case: Mapping / assigns the correct deleted flags when deletions happen around
@(test)
mapping_assigns_the_correct_deleted_flags_when_deletions_happen_around :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_deleted(t, mapping({{4, 1, 0}, {0, 1, 0}}), 2, -1, "")
	expect_deleted(t, mapping({{2, 1, 0}, {0, 2, 0}}), 2, -1, "dba")
	expect_deleted(t, mapping({{2, 1, 0}, {0, 1, 0}}), 2, -1, "a")
	expect_deleted(t, mapping({{3, 1, 0}, {0, 2, 0}}), 2, -1, "db")
}

// Case: Mapping / doesn't assign deleted flags for insertions
@(test)
mapping_doesn_t_assign_deleted_flags_for_insertions :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := mapping({{4, 0, 2}})
	// The pinned assertion is delInfo == 0; Odin stores these flags separately.
	for side in ([]int{-1, 1}) {
		r := tx.map_pipeline(m, 4, side)
		testing.expect(t, !(r.deleted || r.deleted_before || r.deleted_after || r.deleted_across))
	}
}

// Case: Mapping / can slice a mapping
@(test)
mapping_can_slice_a_mapping :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := mapping({{0, 0, 1}, {5, 2, 0}, {1, 0, 4}})
	testing.expect_value(t, tx.map_pipeline(mapping_slice(m, 1, 2), 2).pos, 2)
	testing.expect_value(t, tx.map_pipeline(mapping_slice(m, 0, 2), 7).pos, 6)
	testing.expect_value(t, tx.map_pipeline(mapping_slice(m, 1, 3), 10).pos, 12)
}

// Case: Mapping / can append a sliced mapping
@(test)
mapping_can_append_a_sliced_mapping :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := mapping({{3, 1, 2}})
	other := mapping({{0, 0, 1}, {5, 2, 0}, {1, 0, 4}})
	m = tx.append_mapping(m, mapping_slice(other, 1, 2))
	testing.expect_value(t, len(m.maps), 2)
	testing.expect_value(t, tx.map_pipeline(m, 7).pos, 6)
}

// Case: Mapping / preserves mirror information when appending sliced mappings
@(test)
mapping_preserves_mirror_information_when_appending_sliced_mappings :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := mapping({{3, 1, 2}, {10, 1, 0}})
	other := mapping({{0, 0, 1}, {0, 1, 0}, {3, 1, 0}, {3, 0, 1}}, {{0, 1}, {2, 3}})
	m = tx.append_mapping(m, mapping_slice(other, 1))
	_, has_mirror2 := tx.mirror_of(m, 2)
	testing.expect(t, !has_mirror2)
	mirror3, has_mirror3 := tx.mirror_of(m, 3)
	testing.expect(t, has_mirror3 && mirror3 == 4)
}

// Case: Mapping / can invert a sliced mapping
@(test)
mapping_can_invert_a_sliced_mapping :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := mapping({{0, 0, 1}, {5, 2, 0}, {1, 0, 4}})
	testing.expect_value(t, tx.map_pipeline(tx.append_mapping({}, mapping_slice(m, 1, 2), true), 10).pos, 12)
	testing.expect_value(t, tx.map_pipeline(tx.append_mapping({}, mapping_slice(m, 0, 2), true), 10).pos, 11)
	testing.expect_value(t, tx.map_pipeline(tx.append_mapping({}, mapping_slice(m, 1, 3), true), 10).pos, 8)
}
