#+feature dynamic-literals
package model_tests

import b "../builders"
import "pm:model"
import "core:testing"
import "core:strings"

// Upstream: model/test/test-mark.ts

// Case: Mark / create / checks attributes on mark creation
@(test)
mark_create_checks_attributes_on_mark_creation :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	_, err := model.create_mark(schema, "link", {"href" = 55})
	testing.expect(t, strings.contains(model.error_message(err), "Expected value of type string"))
}

// Case: Mark / sameSet / returns true for two empty sets
@(test)
mark_same_set_returns_true_for_two_empty_sets :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	testing.expect_value(t, model.same_marks({}, {}), true)
}

// Case: Mark / sameSet / returns true for simple identical sets
@(test)
mark_same_set_returns_true_for_simple_identical_sets :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	testing.expect_value(t, model.same_marks({m.em, m.strong}, {m.em, m.strong}), true)
}

// Case: Mark / sameSet / returns false for different sets
@(test)
mark_same_set_returns_false_for_different_sets :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	testing.expect_value(t, model.same_marks({m.em, m.strong}, {m.em, m.code}), false)
}

// Case: Mark / sameSet / returns false when set size differs
@(test)
mark_same_set_returns_false_when_set_size_differs :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	testing.expect_value(t, model.same_marks({m.em, m.strong}, {m.em, m.strong, m.code}), false)
}

// Case: Mark / sameSet / recognizes identical links in set
@(test)
mark_same_set_recognizes_identical_links_in_set :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	testing.expect_value(t, model.same_marks({link(t, m.schema, "http://foo"), m.code}, {link(t, m.schema, "http://foo"), m.code}), true)
}

// Case: Mark / sameSet / recognizes different links in set
@(test)
mark_same_set_recognizes_different_links_in_set :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	testing.expect_value(t, model.same_marks({link(t, m.schema, "http://foo"), m.code}, {link(t, m.schema, "http://bar"), m.code}), false)
}

// Case: Mark / eq / considers identical links to be the same
@(test)
mark_eq_considers_identical_links_to_be_the_same :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	testing.expect_value(t, model.same_mark(link(t, schema, "http://foo"), link(t, schema, "http://foo")), true)
}

// Case: Mark / eq / considers different links to differ
@(test)
mark_eq_considers_different_links_to_differ :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	testing.expect_value(t, model.same_mark(link(t, schema, "http://foo"), link(t, schema, "http://bar")), false)
}

// Case: Mark / eq / considers links with different titles to differ
@(test)
mark_eq_considers_links_with_different_titles_to_differ :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	testing.expect_value(t, model.same_mark(link(t, schema, "http://foo", "A"), link(t, schema, "http://foo", "B")), false)
}

// Case: Mark / addToSet / can add to the empty set
@(test)
mark_add_to_set_can_add_to_the_empty_set :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {}, m.em)
	testing.expect(t, model.same_marks(marks, {m.em}))
}

// Case: Mark / addToSet / is a no-op when the added thing is in set
@(test)
mark_add_to_set_is_a_no_op_when_the_added_thing_is_in_set :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.em}, m.em)
	testing.expect(t, model.same_marks(marks, {m.em}))
}

// Case: Mark / addToSet / adds marks with lower rank before others
@(test)
mark_add_to_set_adds_marks_with_lower_rank_before_others :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.strong}, m.em)
	testing.expect(t, model.same_marks(marks, {m.em, m.strong}))
}

// Case: Mark / addToSet / adds marks with higher rank after others
@(test)
mark_add_to_set_adds_marks_with_higher_rank_after_others :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.em}, m.strong)
	testing.expect(t, model.same_marks(marks, {m.em, m.strong}))
}

// Case: Mark / addToSet / replaces different marks with new attributes
@(test)
mark_add_to_set_replaces_different_marks_with_new_attributes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {link(t, m.schema, "http://foo"), m.em}, link(t, m.schema, "http://bar"))
	testing.expect(t, model.same_marks(marks, {link(t, m.schema, "http://bar"), m.em}))
}

// Case: Mark / addToSet / does nothing when adding an existing link
@(test)
mark_add_to_set_does_nothing_when_adding_an_existing_link :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.em, link(t, m.schema, "http://foo")}, link(t, m.schema, "http://foo"))
	testing.expect(t, model.same_marks(marks, {m.em, link(t, m.schema, "http://foo")}))
}

// Case: Mark / addToSet / puts code marks at the end
@(test)
mark_add_to_set_puts_code_marks_at_the_end :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.em, m.strong, link(t, m.schema, "http://foo")}, m.code)
	testing.expect(t, model.same_marks(marks, {m.em, m.strong, link(t, m.schema, "http://foo"), m.code}))
}

// Case: Mark / addToSet / puts marks with middle rank in the middle
@(test)
mark_add_to_set_puts_marks_with_middle_rank_in_the_middle :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.em, m.code}, m.strong)
	testing.expect(t, model.same_marks(marks, {m.em, m.strong, m.code}))
}

// Case: Mark / addToSet / allows nonexclusive instances of marks with the same type
@(test)
mark_add_to_set_allows_nonexclusive_instances_of_marks_with_the_same_type :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := custom_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.remark1}, m.remark2)
	testing.expect(t, model.same_marks(marks, {m.remark1, m.remark2}))
}

// Case: Mark / addToSet / doesn't duplicate identical instances of nonexclusive marks
@(test)
mark_add_to_set_doesn_t_duplicate_identical_instances_of_nonexclusive_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := custom_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.remark1}, m.remark1)
	testing.expect(t, model.same_marks(marks, {m.remark1}))
}

// Case: Mark / addToSet / clears all others when adding a globally-excluding mark
@(test)
mark_add_to_set_clears_all_others_when_adding_a_globally_excluding_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := custom_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.remark1, m.em}, m.user1)
	testing.expect(t, model.same_marks(marks, {m.user1}))
}

// Case: Mark / addToSet / does not allow adding another mark to a globally-excluding mark
@(test)
mark_add_to_set_does_not_allow_adding_another_mark_to_a_globally_excluding_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := custom_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.user1}, m.em)
	testing.expect(t, model.same_marks(marks, {m.user1}))
}

// Case: Mark / addToSet / does overwrite a globally-excluding mark when adding another instance
@(test)
mark_add_to_set_does_overwrite_a_globally_excluding_mark_when_adding_another_instance :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := custom_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.user1}, m.user2)
	testing.expect(t, model.same_marks(marks, {m.user2}))
}

// Case: Mark / addToSet / doesn't add anything when another mark excludes the added mark
@(test)
mark_add_to_set_doesn_t_add_anything_when_another_mark_excludes_the_added_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := custom_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.remark1, m.strong}, m.em)
	testing.expect(t, model.same_marks(marks, {m.remark1, m.strong}))
}

// Case: Mark / addToSet / remove excluded marks when adding a mark
@(test)
mark_add_to_set_remove_excluded_marks_when_adding_a_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := custom_marks(t)
	marks := model.add_to_set(m.schema.mark_rules, {m.remark1, m.em}, m.strong)
	testing.expect(t, model.same_marks(marks, {m.remark1, m.strong}))
}

// Case: Mark / removeFromSet / is a no-op for the empty set
@(test)
mark_remove_from_set_is_a_no_op_for_the_empty_set :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	marks := model.remove_from_set({}, m.em)
	testing.expect(t, model.same_marks(marks, {}))
}

// Case: Mark / removeFromSet / can remove the last mark from a set
@(test)
mark_remove_from_set_can_remove_the_last_mark_from_a_set :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	marks := model.remove_from_set({m.em}, m.em)
	testing.expect(t, model.same_marks(marks, {}))
}

// Case: Mark / removeFromSet / is a no-op when the mark isn't in the set
@(test)
mark_remove_from_set_is_a_no_op_when_the_mark_isn_t_in_the_set :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := basic_marks(t)
	marks := model.remove_from_set({m.em}, m.strong)
	testing.expect(t, model.same_marks(marks, {m.em}))
}

// Case: Mark / removeFromSet / can remove a mark with attributes
@(test)
mark_remove_from_set_can_remove_a_mark_with_attributes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	marks := model.remove_from_set({link(t, schema, "http://foo")}, link(t, schema, "http://foo"))
	testing.expect(t, model.same_marks(marks, {}))
}

// Case: Mark / removeFromSet / doesn't remove a mark when its attrs differ
@(test)
mark_remove_from_set_doesn_t_remove_a_mark_when_its_attrs_differ :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	marks := model.remove_from_set({link(t, schema, "http://foo")}, link(t, schema, "http://foo", "title"))
	testing.expect(t, model.same_marks(marks, {link(t, schema, "http://foo")}))
}

// Case: Mark / ResolvedPos.marks / recognizes a mark exists inside marked text
@(test)
mark_resolved_pos_marks_recognizes_a_mark_exists_inside_marked_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.doc(b.p(b.em("fo<a>o")))
	schema := b.schema(t)
	marks := model.marks_at(schema, b.document(t, schema, input), input.tags["a"])
	testing.expect_value(t, model.has_mark(marks, fixture_mark(t, schema, "em")), true)
}

// Case: Mark / ResolvedPos.marks / recognizes a mark doesn't exist in non-marked text
@(test)
mark_resolved_pos_marks_recognizes_a_mark_doesn_t_exist_in_non_marked_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.doc(b.p(b.em("fo<a>o")))
	schema := b.schema(t)
	marks := model.marks_at(schema, b.document(t, schema, input), input.tags["a"])
	testing.expect_value(t, model.has_mark(marks, fixture_mark(t, schema, "strong")), false)
}

// Case: Mark / ResolvedPos.marks / considers a mark active after the mark
@(test)
mark_resolved_pos_marks_considers_a_mark_active_after_the_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.doc(b.p(b.em("hi"), "<a> there"))
	schema := b.schema(t)
	marks := model.marks_at(schema, b.document(t, schema, input), input.tags["a"])
	testing.expect_value(t, model.has_mark(marks, fixture_mark(t, schema, "em")), true)
}

// Case: Mark / ResolvedPos.marks / considers a mark inactive before the mark
@(test)
mark_resolved_pos_marks_considers_a_mark_inactive_before_the_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.doc(b.p("one <a>", b.em("two")))
	schema := b.schema(t)
	marks := model.marks_at(schema, b.document(t, schema, input), input.tags["a"])
	testing.expect_value(t, model.has_mark(marks, fixture_mark(t, schema, "em")), false)
}

// Case: Mark / ResolvedPos.marks / considers a mark active at the start of the textblock
@(test)
mark_resolved_pos_marks_considers_a_mark_active_at_the_start_of_the_textblock :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.doc(b.p(b.em("<a>one")))
	schema := b.schema(t)
	marks := model.marks_at(schema, b.document(t, schema, input), input.tags["a"])
	testing.expect_value(t, model.has_mark(marks, fixture_mark(t, schema, "em")), true)
}

// Case: Mark / ResolvedPos.marks / notices that attributes differ
@(test)
mark_resolved_pos_marks_notices_that_attributes_differ :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.doc(b.p(b.a("li<a>nk")))
	schema := b.schema(t)
	marks := model.marks_at(schema, b.document(t, schema, input), input.tags["a"])
	testing.expect_value(t, model.has_mark(marks, link(t, schema, "http://baz")), false)
}

// Case: Mark / ResolvedPos.marks / omits non-inclusive marks at end of mark
@(test)
mark_resolved_pos_marks_omits_non_inclusive_marks_at_end_of_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := custom_marks(t)
	marks := custom_marks_at(t, m, 4)
	testing.expect(t, model.same_marks(marks, {m.strong}))
}

// Case: Mark / ResolvedPos.marks / includes non-inclusive marks inside a text node
@(test)
mark_resolved_pos_marks_includes_non_inclusive_marks_inside_a_text_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := custom_marks(t)
	marks := custom_marks_at(t, m, 3)
	testing.expect(t, model.same_marks(marks, {m.remark1, m.strong}))
}

// Case: Mark / ResolvedPos.marks / omits non-inclusive marks at the end of a line
@(test)
mark_resolved_pos_marks_omits_non_inclusive_marks_at_the_end_of_a_line :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := custom_marks(t)
	marks := custom_marks_at(t, m, 20)
	testing.expect(t, model.same_marks(marks, {}))
}

// Case: Mark / ResolvedPos.marks / includes non-inclusive marks between two marked nodes
@(test)
mark_resolved_pos_marks_includes_non_inclusive_marks_between_two_marked_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := custom_marks(t)
	marks := custom_marks_at(t, m, 15)
	testing.expect(t, model.same_marks(marks, {m.remark1}))
}

// Case: Mark / ResolvedPos.marks / excludes non-inclusive marks at a point where mark attrs change
@(test)
mark_resolved_pos_marks_excludes_non_inclusive_marks_at_a_point_where_mark_attrs_change :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	m := custom_marks(t)
	marks := custom_marks_at(t, m, 25)
	testing.expect(t, model.same_marks(marks, {}))
}
