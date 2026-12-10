#+feature dynamic-literals
package model_tests

import b "../builders"
import "pm:model"
import "core:testing"
import "core:strings"

// Upstream: model/test/test-node.ts

// Case: Node / create / checks attributes on node creation
@(test)
node_create_checks_attributes_on_node_creation :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	_, err := model.create_node(schema, "heading", {"level" = "huh"})
	testing.expect(t, strings.contains(model.error_message(err), "Expected value of type number"))
}

// Case: Node / toString / nests
@(test)
node_to_string_nests :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	node := b.doc(b.ul(b.li(b.p("hey"), b.p()), b.li(b.p("foo")))).nodes[0]
	testing.expect_value(t, model.node_debug(node), "doc(bullet_list(list_item(paragraph(\"hey\"), paragraph), list_item(paragraph(\"foo\"))))")
}

// Case: Node / toString / shows inline children
@(test)
node_to_string_shows_inline_children :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	node := b.doc(b.p("foo", b.img(), b.br(), "bar")).nodes[0]
	testing.expect_value(t, model.node_debug(node), "doc(paragraph(\"foo\", image, hard_break, \"bar\"))")
}

// Case: Node / toString / shows marks
@(test)
node_to_string_shows_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	node := b.doc(b.p("foo", b.em("bar", b.strong("quux")), b.code("baz"))).nodes[0]
	testing.expect_value(t, model.node_debug(node), "doc(paragraph(\"foo\", em(\"bar\"), em(strong(\"quux\")), code(\"baz\")))")
}

// Case: Node / cut / extracts a full block
@(test)
node_cut_extracts_a_full_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_cut(t,
		b.doc(b.p("foo"), "<a>", b.p("bar"), "<b>", b.p("baz")),
		b.doc(b.p("bar")))
}

// Case: Node / cut / cuts text
@(test)
node_cut_cuts_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_cut(t,
		b.doc(b.p("0"), b.p("foo<a>bar<b>baz"), b.p("2")),
		b.doc(b.p("bar")))
}

// Case: Node / cut / cuts deeply
@(test)
node_cut_cuts_deeply :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_cut(t,
		b.doc(b.blockquote(b.ul(b.li(b.p("a"), b.p("b<a>c")), b.li(b.p("d")), "<b>", b.li(b.p("e"))), b.p("3"))),
		b.doc(b.blockquote(b.ul(b.li(b.p("c")), b.li(b.p("d"))))))
}

// Case: Node / cut / works from the left
@(test)
node_cut_works_from_the_left :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_cut(t,
		b.doc(b.blockquote(b.p("foo<b>bar"))),
		b.doc(b.blockquote(b.p("foo"))))
}

// Case: Node / cut / works to the right
@(test)
node_cut_works_to_the_right :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_cut(t,
		b.doc(b.blockquote(b.p("foo<a>bar"))),
		b.doc(b.blockquote(b.p("bar"))))
}

// Case: Node / cut / preserves marks
@(test)
node_cut_preserves_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_cut(t,
		b.doc(b.p("foo", b.em("ba<a>r", b.img(), b.strong("baz"), b.br()), "qu<b>ux", b.code("xyz"))),
		b.doc(b.p(b.em("r", b.img(), b.strong("baz"), b.br()), "qu")))
}

// Case: Node / between / iterates over text
@(test)
node_between_iterates_over_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_visits(t,
		b.doc(b.p("foo<a>bar<b>baz")),
		{"paragraph", "foobarbaz"})
}

// Case: Node / between / descends multiple levels
@(test)
node_between_descends_multiple_levels :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_visits(t,
		b.doc(b.blockquote(b.ul(b.li(b.p("f<a>oo")), b.p("b"), "<b>"), b.p("c"))),
		{"blockquote", "bullet_list", "list_item", "paragraph", "foo", "paragraph", "b"})
}

// Case: Node / between / iterates over inline nodes
@(test)
node_between_iterates_over_inline_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_visits(t,
		b.doc(b.p(b.em("x"), "f<a>oo", b.em("bar", b.img(), b.strong("baz"), b.br()), "quux", b.code("xy<b>z"))),
		{"paragraph", "foo", "bar", "image", "baz", "hard_break", "quux", "xyz"})
}

// Case: Node / textBetween / works when passing a custom function as leafText
@(test)
node_text_between_works_when_passing_a_custom_function_as_leaf_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	root := b.doc(b.p("foo", b.img(), b.br())).nodes[0]
	render :: proc(node: model.Node, _: int) -> string {
		if node.type == "image" { return "<image>" }
		if node.type == "hard_break" { return "<break>" }
		return ""
	}
	testing.expect_value(t, model.text_between(b.schema(t), root, 0, model.fragment_size(root.content), "", render), "foo<image><break>")
}

// Case: Node / textBetween / works with leafText
@(test)
node_text_between_works_with_leaf_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := contact_schema(t)
	root, err := contact_document(schema, "Hello ", "Alice", "alice@example.com")
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) { return }
	text := model.text_between(schema, root, 0, model.fragment_size(root.content), "", nil)
	testing.expect_value(t, text, "Hello Alice <alice@example.com>")
}

// Case: Node / textBetween / should ignore leafText when passing a custom leafText
@(test)
node_text_between_should_ignore_leaf_text_when_passing_a_custom_leaf_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := contact_schema(t)
	root, err := contact_document(schema, "Hello ", "Alice", "alice@example.com")
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) { return }
	text := model.text_between(schema, root, 0, model.fragment_size(root.content), "", proc(_: model.Node, _: int) -> string { return "<anonymous>" })
	testing.expect_value(t, text, "Hello <anonymous>")
}

// Case: Node / textBetween / adds block separator around empty paragraphs
@(test)
node_text_between_adds_block_separator_around_empty_paragraphs :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	root := b.doc(b.p("one"), b.p(), b.p("two")).nodes[0]
	text := model.text_between(b.schema(t), root, 0, 12, "\n", nil)
	testing.expect_value(t, text, "one\n\ntwo")
}

// Case: Node / textBetween / adds block separator around leaf nodes
@(test)
node_text_between_adds_block_separator_around_leaf_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	root := b.doc(b.p("one"), b.hr(), b.hr(), b.p("two")).nodes[0]
	text := model.text_between(b.schema(t), root, 0, 12, "\n", proc(_: model.Node, _: int) -> string { return "---" })
	testing.expect_value(t, text, "one\n---\n---\ntwo")
}

// Case: Node / textBetween / doesn't add block separator around non-rendered leaf nodes
@(test)
node_text_between_doesn_t_add_block_separator_around_non_rendered_leaf_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	root := b.doc(b.p("one"), b.hr(), b.hr(), b.p("two")).nodes[0]
	text := model.text_between(b.schema(t), root, 0, 12, "\n", nil)
	testing.expect_value(t, text, "one\ntwo")
}

// Case: Node / textContent / works on a whole doc
@(test)
node_text_content_works_on_a_whole_doc :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	node := b.doc(b.p("foo")).nodes[0]
	testing.expect_value(t, model.text_content(b.schema(t), node), "foo")
}

// Case: Node / textContent / works on a text node
@(test)
node_text_content_works_on_a_text_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	node := b.text("foo").nodes[0]
	testing.expect_value(t, model.text_content(b.schema(t), node), "foo")
}

// Case: Node / textContent / works on a nested element
@(test)
node_text_content_works_on_a_nested_element :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	node := b.doc(b.ul(b.li(b.p("hi")), b.li(b.p(b.em("a"), "b")))).nodes[0]
	testing.expect_value(t, model.text_content(b.schema(t), node), "hiab")
}

// Case: Node / check / notices invalid content
@(test)
node_check_notices_invalid_content :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	node := b.doc(b.li("x")).nodes[0]
	err := model.check_node(b.schema(t), node)
	testing.expect(t, strings.contains(model.error_message(err), "Invalid content for node doc"))
}

// Case: Node / check / notices marks in wrong places
@(test)
node_check_notices_marks_in_wrong_places :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	em, mark_err := model.create_mark(schema, "em")
	if !testing.expect(t, model.is_ok(mark_err), model.error_message(mark_err)) { return }
	paragraph, node_err := model.create_node(schema, "paragraph", nil, {}, {em})
	if !testing.expect(t, model.is_ok(node_err), model.error_message(node_err)) { return }
	node := b.doc(b.Fragment{nodes = {paragraph}}).nodes[0]
	err := model.check_node(schema, node)
	testing.expect(t, strings.contains(model.error_message(err), "Invalid content for node doc"))
}

// Case: Node / check / notices incorrect sets of marks
@(test)
node_check_notices_incorrect_sets_of_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	first, first_err := model.create_mark(schema, "em")
	if !testing.expect(t, model.is_ok(first_err), model.error_message(first_err)) { return }
	second, second_err := model.create_mark(schema, "em")
	if !testing.expect(t, model.is_ok(second_err), model.error_message(second_err)) { return }
	node := model.Node{type = "text", text = "a", marks = {first, second}}
	err := model.check_node(schema, node)
	testing.expect(t, strings.contains(model.error_message(err), "Invalid collection of marks"))
}

// Case: Node / check / notices wrong attribute types
@(test)
node_check_notices_wrong_attribute_types :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	node, err := model.create_node(schema, "image", {"src" = true})
	if model.is_ok(err) { err = model.check_node(schema, node) }
	testing.expect(t, strings.contains(model.error_message(err), "Expected value of type string for attribute src on type image, got boolean"))
}

// Case: Node / from / wraps a single node
@(test)
node_from_wraps_a_single_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	child, err := model.create_node_checked(b.schema(t), "paragraph")
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) { return }
	expect_fragment(t, model.fragment_from(child), b.doc(b.p()))
}

// Case: Node / from / wraps an array
@(test)
node_from_wraps_an_array :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	br, err := model.create_node_checked(b.schema(t), "hard_break")
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) { return }
	expect_fragment(t, model.fragment_from([]model.Node{br, b.text("foo").nodes[0]}), b.p(b.br(), "foo"))
}

// Case: Node / from / preserves a fragment
@(test)
node_from_preserves_a_fragment :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fragment(t, model.fragment_from(b.doc(b.p("foo")).nodes[0].content), b.doc(b.p("foo")))
}

// Case: Node / from / accepts null
@(test)
node_from_accepts_null :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fragment(t, model.fragment_from(nil), b.p())
}

// Case: Node / from / joins adjacent text
@(test)
node_from_joins_adjacent_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_fragment(t, model.fragment_from([]model.Node{b.text("a").nodes[0], b.text("b").nodes[0]}), b.p("ab"))
}

// Case: Node / toJSON / can serialize a simple node
@(test)
node_to_json_can_serialize_a_simple_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_node_json(t, b.doc(b.p("foo")))
}

// Case: Node / toJSON / can serialize marks
@(test)
node_to_json_can_serialize_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_node_json(t, b.doc(b.p("foo", b.em("bar", b.strong("baz")), " ", b.a("x"))))
}

// Case: Node / toJSON / can serialize inline leaf nodes
@(test)
node_to_json_can_serialize_inline_leaf_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_node_json(t, b.doc(b.p("foo", b.em(b.img(), "bar"))))
}

// Case: Node / toJSON / can serialize block leaf nodes
@(test)
node_to_json_can_serialize_block_leaf_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_node_json(t, b.doc(b.p("a"), b.hr(), b.p("b"), b.p()))
}

// Case: Node / toJSON / can serialize nested nodes
@(test)
node_to_json_can_serialize_nested_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_node_json(t, b.doc(b.blockquote(b.ul(b.li(b.p("a"), b.p("b")), b.li(b.p(b.img()))), b.p("c")), b.p("d")))
}

// Case: Node / toString / should have the default toString method [text]
@(test)
node_to_string_should_have_the_default_to_string_method_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	node := b.text("hello").nodes[0]
	testing.expect_value(t, model.node_debug(node), "\"hello\"")
}

// Case: Node / toString / should have the default toString method [br]
@(test)
node_to_string_should_have_the_default_to_string_method_br :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	node := b.br().nodes[0]
	testing.expect_value(t, model.node_debug(node), "hard_break")
}

// Case: Node / toString / should be able to redefine it from NodeSpec by specifying toDebugString method
@(test)
node_to_string_should_be_able_to_redefine_it_from_node_spec_by_specifying_to_debug_string_method :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	node := b.text("hello").nodes[0]
	testing.expect_value(t, model.schema_node_debug(contact_schema(t), node), "custom_text")
}

// Case: Node / toString / should be respected by Fragment
@(test)
node_to_string_should_be_respected_by_fragment :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := contact_schema(t)
	br, err := model.create_node_checked(schema, "hard_break")
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) { return }
	content := model.fragment_from([]model.Node{b.text("hello").nodes[0], br, b.text("world").nodes[0]})
	testing.expect_value(t, model.schema_fragment_debug(schema, content), "<custom_text, custom_hard_break, custom_text>")
}

// Case: Node / leafText / should custom the textContent of a leaf node
@(test)
node_leaf_text_should_custom_the_text_content_of_a_leaf_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := contact_schema(t)
	leaf, leaf_err := model.create_node_checked(schema, "contact", {"name" = "Bob", "email" = "bob@example.com"})
	if !testing.expect(t, model.is_ok(leaf_err), model.error_message(leaf_err)) { return }
	paragraph, paragraph_err := model.create_node_checked(schema, "paragraph", {}, {b.text("Hello ").nodes[0], leaf})
	if !testing.expect(t, model.is_ok(paragraph_err), model.error_message(paragraph_err)) { return }
	testing.expect_value(t, model.text_content(schema, leaf), "Bob <bob@example.com>")
	testing.expect_value(t, model.text_content(schema, paragraph), "Hello Bob <bob@example.com>")
}
