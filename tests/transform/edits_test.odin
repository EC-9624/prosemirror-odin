#+feature dynamic-literals
package transform_tests

import b "../builders"
import "pm:model"
import "pm:state"
import tx "pm:transform"
import "core:testing"

// Upstream: transform/test/test-trans.ts

insert_at_tag :: proc(t: ^testing.T, edit: ^Transform, nodes: []model.Node) {
	pos, tagged := edit.input.tags["a"]
	if !testing.expect(t, tagged, "insert requires <a>") { return }
	replace(t, &edit.tr, pos, pos, {content = model.fragment_from(nodes)})
}

delete_tagged :: proc(t: ^testing.T, edit: ^Transform) {
	from, has_start := edit.input.tags["a"]
	to, has_end := edit.input.tags["b"]
	if !testing.expect(t, has_start && has_end, "delete requires <a> and <b>") { return }
	replace(t, &edit.tr, from, to, {})
}

// Case: Transform / insert / can insert a break
@(test)
transform_insert_can_insert_a_break :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("hello<a>there")))
	br := checked_fixture_node(t, edit.current.schema, "hard_break", nil)

	insert_at_tag(t, &edit, br.nodes)

	expect_transform(t, edit, b.doc(b.p("hello", b.br(), "<a>there")))
}

// Case: Transform / insert / can insert an empty paragraph at the top
@(test)
transform_insert_can_insert_an_empty_paragraph_at_the_top :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("one"), "<a>", b.p("two<2>")))
	para := checked_fixture_node(t, edit.current.schema, "paragraph", nil)

	insert_at_tag(t, &edit, para.nodes)

	expect_transform(t, edit, b.doc(b.p("one"), b.p(), "<a>", b.p("two<2>")))
}

// Case: Transform / insert / can insert two block nodes
@(test)
transform_insert_can_insert_two_block_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("one"), "<a>", b.p("two<2>")))
	para := checked_fixture_node(t, edit.current.schema, "paragraph", b.text("hi").nodes)
	rule := checked_fixture_node(t, edit.current.schema, "horizontal_rule", nil)

	insert_at_tag(t, &edit, {para.nodes[0], rule.nodes[0]})

	expect_transform(t, edit, b.doc(b.p("one"), b.p("hi"), b.hr(), "<a>", b.p("two<2>")))
}

// Case: Transform / insert / can insert at the end of a blockquote
@(test)
transform_insert_can_insert_at_the_end_of_a_blockquote :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.p("he<before>y"), "<a>"), b.p("after<after>")))
	para := checked_fixture_node(t, edit.current.schema, "paragraph", nil)

	insert_at_tag(t, &edit, para.nodes)

	expect_transform(t, edit, b.doc(b.blockquote(b.p("he<before>y"), b.p()), b.p("after<after>")))
}

// Case: Transform / insert / can insert at the start of a blockquote
@(test)
transform_insert_can_insert_at_the_start_of_a_blockquote :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote("<a>", b.p("he<1>y")), b.p("after<2>")))
	para := checked_fixture_node(t, edit.current.schema, "paragraph", nil)

	insert_at_tag(t, &edit, para.nodes)

	expect_transform(t, edit, b.doc(b.blockquote(b.p(), "<a>", b.p("he<1>y")), b.p("after<2>")))
}

// Case: Transform / insert / will wrap a node with the suitable parent
@(test)
transform_insert_will_wrap_a_node_with_the_suitable_parent :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("foo<a>bar")))
	item, filled := model.default_node(edit.current.schema, "list_item", nil)
	if !testing.expect(t, filled, "create and fill list item") { return }

	insert_at_tag(t, &edit, {item})

	expect_transform(t, edit, b.doc(b.p("foo"), b.ol(b.li(b.p())), b.p("bar")))
}

// Case: Transform / delete / can delete a word
@(test)
transform_delete_can_delete_a_word :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<1>one"), "<a>", b.p("tw<2>o"), "<b>", b.p("<3>three")))

	delete_tagged(t, &edit)

	expect_transform(t, edit, b.doc(b.p("<1>one"), "<a><2>", b.p("<3>three")))
}

// Case: Transform / delete / preserves content constraints
@(test)
transform_delete_preserves_content_constraints :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote("<a>", b.p("hi"), "<b>"), b.p("x")))

	delete_tagged(t, &edit)

	expect_transform(t, edit, b.doc(b.blockquote(b.p()), b.p("x")))
}

// Case: Transform / delete / preserves positions after the range
@(test)
transform_delete_preserves_positions_after_the_range :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.p("a"), "<a>", b.p("b"), "<b>"), b.p("c<1>")))

	delete_tagged(t, &edit)

	expect_transform(t, edit, b.doc(b.blockquote(b.p("a")), b.p("c<1>")))
}

// Case: Transform / delete / doesn't join incompatible nodes
@(test)
transform_delete_doesn_t_join_incompatible_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.pre("fo<a>o"), b.p("b<b>ar", b.img())))

	delete_tagged(t, &edit)

	expect_transform(t, edit, b.doc(b.pre("fo"), b.p("ar", b.img())))
}

// Case: Transform / delete / doesn't join when marks are incompatible
@(test)
transform_delete_doesn_t_join_when_marks_are_incompatible :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.pre("fo<a>o"), b.p(b.em("b<b>ar"))))

	delete_tagged(t, &edit)

	expect_transform(t, edit, b.doc(b.pre("fo"), b.p(b.em("ar"))))
}

// Case: Transform / changedRange / returns null when there are no changes
@(test)
transform_changed_range_returns_null_when_there_are_no_changes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("hello")))
	_, _, changed := tx.changed_range(edit.maps[:])
	testing.expect(t, !changed)
	mark_range(t, &edit.tr, 1, 3, schema_mark(t, edit.current.schema, "strong"), true)
	_, _, changed = tx.changed_range(edit.maps[:])
	testing.expect(t, !changed)
}

// Case: Transform / changedRange / returns a range when something changed
@(test)
transform_changed_range_returns_a_range_when_something_changed :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("ab")))
	replace(t, &edit.tr, 3, 3, {content = b.text("c").nodes})
	from, to, changed := tx.changed_range(edit.maps[:])
	testing.expect(t, changed)
	testing.expect_value(t, from, 3)
	testing.expect_value(t, to, 4)
}

// Case: Transform / changedRange / can handle multiple steps that affect each other's position
@(test)
transform_changed_range_can_handle_multiple_steps_that_affect_each_other_s_position :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("ab")))
	replace(t, &edit.tr, 3, 3, {content = b.text("c").nodes})
	replace(t, &edit.tr, 2, 2, {content = b.text("d").nodes})
	replace(t, &edit.tr, 1, 1, {content = b.text("e").nodes})
	from, to, changed := tx.changed_range(edit.maps[:])
	testing.expect(t, changed)
	testing.expect_value(t, from, 1)
	testing.expect_value(t, to, 6)
}

// Case: Transform / changedRange / properly adjusts for deletions before an earlier step
@(test)
transform_changed_range_properly_adjusts_for_deletions_before_an_earlier_step :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("abcde")))
	replace(t, &edit.tr, 6, 6, {content = b.text("f").nodes})
	replace(t, &edit.tr, 1, 4, {})
	from, to, changed := tx.changed_range(edit.maps[:])
	testing.expect(t, changed)
	testing.expect_value(t, from, 1)
	testing.expect_value(t, to, 4)
}

// Case: Transform / drops steps that produce invalid content
@(test)
transform_drops_steps_that_produce_invalid_content :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.compile(t, {{name = "doc", content = "block+"}, {name = "paragraph", group = "block", content = "inline*"},
		{name = "heading", group = "block", content = "text*"}, {name = "special", group = "inline", flags = {.Inline}}, {name = "text", group = "inline", flags = {.Inline}}})
	para := checked_fixture_node(t, schema, "paragraph", b.text("abc").nodes)
	edit := custom_transform(t, schema, checked_fixture_node(t, schema, "doc", para.nodes))
	special := checked_fixture_node(t, schema, "special", nil)
	replace(t, &edit.tr, 2, 2, {content = special.nodes})
	other := state.transaction(edit.before)
	state.set_block_range(&other, 1, 4, "heading", nil)
	if !testing.expect(t, len(edit.steps) > 0, "expected an insertion step to map") { return }
	mapped, ok := tx.map_step(edit.steps[0], {maps = other.maps[:], to = len(other.maps)})
	if !testing.expect(t, ok, "expected the insertion to survive mapping") { return }
	state.add_step(&other, mapped)
	testing.expect_value(t, len(other.steps), 1)
}
