#+feature dynamic-literals
package transform_tests

import b "../builders"
import "pm:model"
import "pm:state"
import tx "pm:transform"
import "core:testing"

// Upstream: transform/test/test-trans.ts

// Case: Transform / setBlockType / can change a single textblock
@(test)
transform_set_block_type_can_change_a_single_textblock :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("am<a> i")))
	state.set_block_range(&edit.tr, edit.from, edit.to, "heading", {"level" = 2})

	expect_transform(t, edit, b.doc(b.h2("am i")))
}

// Case: Transform / setBlockType / can change multiple blocks
@(test)
transform_set_block_type_can_change_multiple_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.h1("<a>hello"), b.p("there"), b.p("<b>you"), b.p("end")))
	state.set_block_range(&edit.tr, edit.from, edit.to, "code_block", nil)

	expect_transform(t, edit, b.doc(b.pre("hello"), b.pre("there"), b.pre("you"), b.p("end")))
}

// Case: Transform / setBlockType / can change a wrapped block
@(test)
transform_set_block_type_can_change_a_wrapped_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.p("one<a>"), b.p("two<b>"))))
	state.set_block_range(&edit.tr, edit.from, edit.to, "heading", {"level" = 1})

	expect_transform(t, edit, b.doc(b.blockquote(b.h1("one<a>"), b.h1("two<b>"))))
}

// Case: Transform / setBlockType / clears markup when necessary
@(test)
transform_set_block_type_clears_markup_when_necessary :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("hello<a> ", b.em("world"))))
	state.set_block_range(&edit.tr, edit.from, edit.to, "code_block", nil)

	expect_transform(t, edit, b.doc(b.pre("hello world")))
}

// Case: Transform / setBlockType / removes non-allowed nodes
@(test)
transform_set_block_type_removes_non_allowed_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>one", b.img(), "two", b.img(), "three")))
	state.set_block_range(&edit.tr, edit.from, edit.to, "code_block", nil)

	expect_transform(t, edit, b.doc(b.pre("onetwothree")))
}

// Case: Transform / setBlockType / removes newlines in non-code
@(test)
transform_set_block_type_removes_newlines_in_non_code :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.pre("<a>one\ntwo\nthree")))
	state.set_block_range(&edit.tr, edit.from, edit.to, "paragraph", nil)

	expect_transform(t, edit, b.doc(b.p("one two three")))
}

// Case: Transform / setBlockType / only clears markup when needed
@(test)
transform_set_block_type_only_clears_markup_when_needed :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("hello<a> ", b.em("world"))))
	state.set_block_range(&edit.tr, edit.from, edit.to, "heading", {"level" = 1})

	expect_transform(t, edit, b.doc(b.h1("hello<a> ", b.em("world"))))
}

// Case: Transform / setBlockType / skips nodes that can't be changed due to constraints
@(test)
transform_set_block_type_skips_nodes_that_can_t_be_changed_due_to_constraints :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>hello", b.img()), b.p("okay"), b.ul(b.li(b.p("foo<b>")))))
	state.set_block_range(&edit.tr, edit.from, edit.to, "code_block", nil)

	expect_transform(t, edit, b.doc(b.pre("<a>hello"), b.pre("okay"), b.ul(b.li(b.p("foo<b>")))))
}

// Case: Transform / setBlockType / converts newlines to linebreak replacements when appropriate
@(test)
transform_set_block_type_converts_newlines_to_linebreak_replacements_when_appropriate :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	{
		edit := transform(t, b.doc(b.pre("<a>one\ntwo\nthree")), true)
		state.set_block_range(&edit.tr, edit.from, edit.to, "paragraph", nil)
		expect_transform(t, edit, b.doc(b.p("<a>one", b.br(), "two", b.br(), "three")))
	}

	{
		edit := transform(t, b.doc(b.p("<a>one\ntwo")), true)
		state.set_block_range(&edit.tr, edit.from, edit.to, "code_block", nil)
		expect_transform(t, edit, b.doc(b.pre("<a>one\ntwo")))
	}
}

// Case: Transform / setBlockType / converts linebreak replacements to newlines when appropriate
@(test)
transform_set_block_type_converts_linebreak_replacements_to_newlines_when_appropriate :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	{
		edit := transform(t, b.doc(b.p("<a>one", b.br(), "two", b.br(), "three")), true)
		state.set_block_range(&edit.tr, edit.from, edit.to, "code_block", nil)
		expect_transform(t, edit, b.doc(b.pre("<a>one\ntwo\nthree")))
	}

	{
		edit := transform(t, b.doc(b.p("<a>one", b.br(), "two", b.br(), "three")), true)
		state.set_block_range(&edit.tr, edit.from, edit.to, "heading", {"level" = 1})
		expect_transform(t, edit, b.doc(b.h1("<a>one", b.br(), "two", b.br(), "three")))
	}
}

// Case: Transform / setNodeMarkup / can change a textblock
@(test)
transform_set_node_markup_can_change_a_textblock :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc("<a>", b.p("foo")))
	state.set_node_markup(&edit.tr, edit.from, "heading", {"level" = 1})

	expect_transform(t, edit, b.doc(b.h1("foo")))
}

// Case: Transform / setNodeMarkup / can change an inline node
@(test)
transform_set_node_markup_can_change_an_inline_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("foo<a>", b.img(), "bar")))
	state.set_node_markup(&edit.tr, edit.from, "image", {"src" = "bar", "alt" = "y"})
	image, err := model.create_node(edit.current.schema, "image", {"src" = "bar", "alt" = "y"})
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) { return }

	expect_transform(t, edit, b.doc(b.p("foo", b.Fragment{nodes = {image}}, "bar")))
}

// Case: Transform / setNodeAttribute / sets an attribute
@(test)
transform_set_node_attribute_sets_an_attribute :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc("<a>", b.h1("a")))
	testing.expect(t, state.add_step(&edit.tr, tx.Attr_Step{pos = edit.from, attr = "level", value = 2}))

	expect_transform(t, edit, b.doc("<a>", b.h2("a")))
}

// Case: Transform / setBlockType / works after another step
@(test)
transform_set_block_type_works_after_another_step :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("f<x>oob<y>ar"), b.p("baz<a>")))
	replace(t, &edit.tr, edit.input.tags["x"], edit.input.tags["y"], {})
	pos := tx.map_through(edit.maps[:], edit.input.tags["a"])
	state.set_block_range(&edit.tr, pos, pos, "heading", {"level" = 1})

	expect_transform(t, edit, b.doc(b.p("f<x><y>ar"), b.h1("baz<a>")))
}

// Case: Transform / setBlockType / can base attributes on previous attributes
@(test)
transform_set_block_type_can_base_attributes_on_previous_attributes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc("<a>", b.h1("a"), b.p("b"), "<b>"))
	increment_level :: proc(node: model.Node, _: int, _: rawptr) -> model.Attrs {
		level, _ := node.attrs["level"].(int)
		return {"level" = level + 1}
	}
	state.set_block_range(&edit.tr, edit.from, edit.to, "heading", nil, increment_level)

	expect_transform(t, edit, b.doc(b.h2("a"), b.h1("b")))
}

// Case: Transform / setDocAttribute / sets an attribute
@(test)
transform_set_doc_attribute_sets_an_attribute :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.compile(t, {{name = "doc", content = "text*", default_attrs = {"meta" = nil}}, {name = "text", flags = {.Inline}}})
	input, err := model.create_node(schema, "doc")
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) { return }
	edit := custom_transform(t, schema, {nodes = {input}})
	testing.expect(t, state.add_step(&edit.tr, tx.Doc_Attr_Step{attr = "meta", value = "hello"}))
	want, want_err := model.create_node(schema, "doc", {"meta" = "hello"})
	if !testing.expect(t, model.is_ok(want_err), model.error_message(want_err)) { return }

	expect_transform(t, edit, {nodes = {want}})
}
