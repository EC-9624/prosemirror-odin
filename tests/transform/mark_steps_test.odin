#+feature dynamic-literals
package transform_tests

import b "../builders"
import "pm:model"
import "pm:state"
import tx "pm:transform"
import "core:testing"

// Upstream: transform/test/test-trans.ts

// Case: Transform / addMark / should add a mark
@(test)
transform_add_mark_should_add_a_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("hello <a>there<b>!")))
	mark := schema_mark(t, edit.current.schema, "strong")
	mark_range(t, &edit.tr, edit.from, edit.to, mark, true)

	expect_transform(t, edit, b.doc(b.p("hello ", b.strong("there"), "!")))
}

// Case: Transform / addMark / should only add a mark once
@(test)
transform_add_mark_should_only_add_a_mark_once :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("hello ", b.strong("<a>there"), "!<b>")))
	mark := schema_mark(t, edit.current.schema, "strong")
	mark_range(t, &edit.tr, edit.from, edit.to, mark, true)

	expect_transform(t, edit, b.doc(b.p("hello ", b.strong("there!"))))
}

// Case: Transform / addMark / should join overlapping marks
@(test)
transform_add_mark_should_join_overlapping_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("one <a>two ", b.em("three<b> four"))))
	mark := schema_mark(t, edit.current.schema, "strong")
	mark_range(t, &edit.tr, edit.from, edit.to, mark, true)

	expect_transform(t, edit, b.doc(b.p("one ", b.strong("two ", b.em("three")), b.em(" four"))))
}

// Case: Transform / addMark / should overwrite marks with different attributes
@(test)
transform_add_mark_should_overwrite_marks_with_different_attributes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("this is a ", b.a("<a>link<b>"))))
	mark := schema_mark(t, edit.current.schema, "link", {"href" = "bar"})
	mark_range(t, &edit.tr, edit.from, edit.to, mark, true)

	expect_transform(t, edit, b.doc(b.p("this is a ", b.link("bar", "link"))))
}

// Case: Transform / addMark / can add a mark in a nested node
@(test)
transform_add_mark_can_add_a_mark_in_a_nested_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("before"), b.blockquote(b.p("the variable is called <a>i<b>")), b.p("after")))
	mark := schema_mark(t, edit.current.schema, "code")
	mark_range(t, &edit.tr, edit.from, edit.to, mark, true)

	expect_transform(t, edit, b.doc(b.p("before"), b.blockquote(b.p("the variable is called ", b.code("i"))), b.p("after")))
}

// Case: Transform / addMark / can add a mark across blocks
@(test)
transform_add_mark_can_add_a_mark_across_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("hi <a>this"), b.blockquote(b.p("is")), b.p("a docu<b>ment"), b.p("!")))
	mark := schema_mark(t, edit.current.schema, "em")
	mark_range(t, &edit.tr, edit.from, edit.to, mark, true)

	expect_transform(t, edit, b.doc(b.p("hi ", b.em("this")), b.blockquote(b.p(b.em("is"))), b.p(b.em("a docu"), "ment"), b.p("!")))
}

// Case: Transform / removeMark / can cut a gap
@(test)
transform_remove_mark_can_cut_a_gap :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p(b.em("hello <a>world<b>!"))))
	mark := schema_mark(t, edit.current.schema, "em")
	mark_range(t, &edit.tr, edit.from, edit.to, mark, false)

	expect_transform(t, edit, b.doc(b.p(b.em("hello "), "world", b.em("!"))))
}

// Case: Transform / removeMark / doesn't do anything when there's no mark
@(test)
transform_remove_mark_doesn_t_do_anything_when_there_s_no_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p(b.em("hello"), " <a>world<b>!")))
	mark := schema_mark(t, edit.current.schema, "em")
	mark_range(t, &edit.tr, edit.from, edit.to, mark, false)

	expect_transform(t, edit, b.doc(b.p(b.em("hello"), " <a>world<b>!")))
}

// Case: Transform / removeMark / can remove marks from nested nodes
@(test)
transform_remove_mark_can_remove_marks_from_nested_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p(b.em("one ", b.strong("<a>two<b>"), " three"))))
	mark := schema_mark(t, edit.current.schema, "strong")
	mark_range(t, &edit.tr, edit.from, edit.to, mark, false)

	expect_transform(t, edit, b.doc(b.p(b.em("one two three"))))
}

// Case: Transform / removeMark / can remove a link
@(test)
transform_remove_mark_can_remove_a_link :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>hello ", b.a("link<b>"))))
	mark := schema_mark(t, edit.current.schema, "link", {"href" = "foo"})
	mark_range(t, &edit.tr, edit.from, edit.to, mark, false)

	expect_transform(t, edit, b.doc(b.p("hello link")))
}

// Case: Transform / removeMark / doesn't remove a non-matching link
@(test)
transform_remove_mark_doesn_t_remove_a_non_matching_link :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>hello ", b.a("link<b>"))))
	mark := schema_mark(t, edit.current.schema, "link", {"href" = "bar"})
	mark_range(t, &edit.tr, edit.from, edit.to, mark, false)

	expect_transform(t, edit, b.doc(b.p("hello ", b.a("link"))))
}

// Case: Transform / removeMark / can remove across blocks
@(test)
transform_remove_mark_can_remove_across_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.p(b.em("much <a>em")), b.p(b.em("here too"))), b.p("between", b.em("...")), b.p(b.em("end<b>"))))
	mark := schema_mark(t, edit.current.schema, "em")
	mark_range(t, &edit.tr, edit.from, edit.to, mark, false)

	expect_transform(t, edit, b.doc(b.blockquote(b.p(b.em("much "), "em"), b.p("here too")), b.p("between..."), b.p("end")))
}

// Case: Transform / removeMark / can remove everything
@(test)
transform_remove_mark_can_remove_everything :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>hello, ", b.em("this is ", b.strong("much"), " ", b.a("markup<b>")))))
	mark_range(t, &edit.tr, edit.from, edit.to, model.Mark{}, false)

	expect_transform(t, edit, b.doc(b.p("<a>hello, this is much markup")))
}

// Case: Transform / addNodeMark / adds a mark
@(test)
transform_add_node_mark_adds_a_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>", b.img())))
	mark := schema_mark(t, edit.current.schema, "em")
	testing.expect(t, state.add_step(&edit.tr, tx.Add_Node_Mark_Step{pos = edit.from, mark = mark}))

	expect_transform(t, edit, b.doc(b.p("<a>", b.em(b.img()))))
}

// Case: Transform / addNodeMark / doesn't duplicate a mark
@(test)
transform_add_node_mark_doesn_t_duplicate_a_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>", b.em(b.img()))))
	mark := schema_mark(t, edit.current.schema, "em")
	testing.expect(t, state.add_step(&edit.tr, tx.Add_Node_Mark_Step{pos = edit.from, mark = mark}))

	expect_transform(t, edit, b.doc(b.p("<a>", b.em(b.img()))))
}

// Case: Transform / addNodeMark / replaces a mark
@(test)
transform_add_node_mark_replaces_a_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>", b.a(b.img()))))
	mark := schema_mark(t, edit.current.schema, "link", {"href" = "x"})
	testing.expect(t, state.add_step(&edit.tr, tx.Add_Node_Mark_Step{pos = edit.from, mark = mark}))

	expect_transform(t, edit, b.doc(b.p("<a>", b.link("x", b.img()))))
}

// Case: Transform / removeNodeMark / removes a mark
@(test)
transform_remove_node_mark_removes_a_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>", b.em(b.img()))))
	mark := schema_mark(t, edit.current.schema, "em")
	testing.expect(t, state.remove_node_mark(&edit.tr, edit.from, mark))

	expect_transform(t, edit, b.doc(b.p("<a>", b.img())))
}

// Case: Transform / removeNodeMark / doesn't do anything when there is no mark
@(test)
transform_remove_node_mark_doesn_t_do_anything_when_there_is_no_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>", b.img())))
	mark := schema_mark(t, edit.current.schema, "em")
	testing.expect(t, state.remove_node_mark(&edit.tr, edit.from, mark))

	expect_transform(t, edit, b.doc(b.p("<a>", b.img())))
}

// Case: Transform / removeNodeMark / can remove a mark from multiple marks
@(test)
transform_remove_node_mark_can_remove_a_mark_from_multiple_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>", b.em(b.a(b.img())))))
	mark := schema_mark(t, edit.current.schema, "em")
	testing.expect(t, state.remove_node_mark(&edit.tr, edit.from, mark))

	expect_transform(t, edit, b.doc(b.p("<a>", b.a(b.img()))))
}

// Case: Transform / addMark / does not remove non-excluded marks of the same type
@(test)
transform_add_mark_does_not_remove_non_excluded_marks_of_the_same_type :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := comment_schema(t)
	text := model.Node{type = "text", text = "hi", marks = {schema_mark(t, schema, "comment", {"id" = 10})}}
	edit := custom_transform(t, schema, checked_fixture_node(t, schema, "doc", {text}))
	mark_range(t, &edit.tr, 0, 2, schema_mark(t, schema, "comment", {"id" = 20}), true)
	testing.expect_value(t, len(model.to_node(schema, edit.current.doc).content[0].marks), 2)
}

// Case: Transform / addMark / can remove multiple excluded marks
@(test)
transform_add_mark_can_remove_multiple_excluded_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.compile(t, {{name = "doc", content = "text*"}, {name = "text", flags = {.Inline}}}, {"big", "small1", "small2"})
	schema.mark_rules[0].excludes = "small1 small2"
	text := model.Node{type = "text", text = "hi", marks = {schema_mark(t, schema, "small1"), schema_mark(t, schema, "small2")}}
	edit := custom_transform(t, schema, checked_fixture_node(t, schema, "doc", {text}))
	testing.expect_value(t, len(model.to_node(schema, edit.current.doc).content[0].marks), 2)
	mark_range(t, &edit.tr, 0, 2, schema_mark(t, schema, "big"), true)
	marks := model.to_node(schema, edit.current.doc).content[0].marks
	if testing.expect_value(t, len(marks), 1) { testing.expect_value(t, marks[0].type, "big") }
}

// Case: Transform / removeMark / can remove more than one mark of the same type from a block
@(test)
transform_remove_mark_can_remove_more_than_one_mark_of_the_same_type_from_a_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := comment_schema(t)
	text := model.Node{type = "text", text = "hi", marks = {
		schema_mark(t, schema, "comment", {"id" = 1}), schema_mark(t, schema, "comment", {"id" = 2}),
	}}
	edit := custom_transform(t, schema, checked_fixture_node(t, schema, "doc", {text}))
	testing.expect_value(t, len(model.to_node(schema, edit.current.doc).content[0].marks), 2)
	mark_range(t, &edit.tr, 0, 2, {type = "comment"}, false, by_type = true)
	testing.expect_value(t, len(model.to_node(schema, edit.current.doc).content[0].marks), 0)
}

// Case: Transform / removeNodeMark / can remove multiple instances of a mark type
@(test)
transform_remove_node_mark_can_remove_multiple_instances_of_a_mark_type :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := comment_schema(t, paragraph = true)
	para := checked_fixture_node(t, schema, "p", b.text("abc").nodes, {
		schema_mark(t, schema, "comment", {"id" = 1}), schema_mark(t, schema, "comment", {"id" = 2}),
	})
	edit := custom_transform(t, schema, checked_fixture_node(t, schema, "doc", para.nodes))
	testing.expect(t, state.remove_node_mark(&edit.tr, 0, {type = "comment"}, true))
	unmarked := checked_fixture_node(t, schema, "p", b.text("abc").nodes)

	expect_transform(t, edit, checked_fixture_node(t, schema, "doc", unmarked.nodes))
}
