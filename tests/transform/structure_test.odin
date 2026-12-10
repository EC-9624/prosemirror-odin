#+feature dynamic-literals
package transform_tests

import b "../builders"
import "pm:model"
import "pm:state"
import tx "pm:transform"
import "core:testing"

// Upstream: transform/test/test-structure.ts

// Case: canSplit / can't at start
@(test)
can_split_can_t_at_start :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 0, 1, nil), false)
}

// Case: canSplit / can't in head
@(test)
can_split_can_t_in_head :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 3, 1, nil), false)
}

// Case: canSplit / can by making head a para
@(test)
can_split_can_by_making_head_a_para :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 3, 1, {{type = "para"}}), true)
}

// Case: canSplit / can't on top level
@(test)
can_split_can_t_on_top_level :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 6, 1, nil), false)
}

// Case: canSplit / can in regular para
@(test)
can_split_can_in_regular_para :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 8, 1, nil), true)
}

// Case: canSplit / can't at start of section
@(test)
can_split_can_t_at_start_of_section :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 14, 1, nil), false)
}

// Case: canSplit / can't in section head
@(test)
can_split_can_t_in_section_head :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 17, 1, nil), false)
}

// Case: canSplit / can if also splitting the section
@(test)
can_split_can_if_also_splitting_the_section :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 17, 2, nil), true)
}

// Case: canSplit / can if making the remaining head a para
@(test)
can_split_can_if_making_the_remaining_head_a_para :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 18, 1, {{type = "para"}}), true)
}

// Case: canSplit / can't after the section head
@(test)
can_split_can_t_after_the_section_head :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 46, 1, nil), false)
}

// Case: canSplit / can in the first section para
@(test)
can_split_can_in_the_first_section_para :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 48, 1, nil), true)
}

// Case: canSplit / can't in the figure caption
@(test)
can_split_can_t_in_the_figure_caption :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 60, 1, nil), false)
}

// Case: canSplit / can't if it also splits the figure
@(test)
can_split_can_t_if_it_also_splits_the_figure :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 62, 2, nil), false)
}

// Case: canSplit / can't after the figure caption
@(test)
can_split_can_t_after_the_figure_caption :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 72, 1, nil), false)
}

// Case: canSplit / can in the first para in a quote
@(test)
can_split_can_in_the_first_para_in_a_quote :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 76, 1, nil), true)
}

// Case: canSplit / can if it also splits the quote
@(test)
can_split_can_if_it_also_splits_the_quote :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 77, 2, nil), true)
}

// Case: canSplit / can't at the end of the document
@(test)
can_split_can_t_at_the_end_of_the_document :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	testing.expect_value(t, tx.can_split(state.schema, state.doc, 97, 1, nil), false)
}

// Case: canSplit / doesn't return true when the split-off content doesn't fit in the given node type
@(test)
can_split_doesn_t_return_true_when_the_split_off_content_doesn_t_fit_in_the_given_node_type :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	base := structure_schema(t)
	types: [dynamic]model.Content_Type
	for spec in base.types {
		spec := spec
		if spec.name == "doc" { spec.content = "chapter+" }
		append(&types, spec)
	}
	append(&types, model.Content_Type{name = "title", content = "text*"}, model.Content_Type{name = "chapter", content = "title scene+"}, model.Content_Type{name = "scene", content = "para+"})
	schema := b.compile(t, types[:])
	title := checked_fixture_node(t, schema, "title", b.text("title").nodes)
	para := checked_fixture_node(t, schema, "para", b.text("scene").nodes)
	scene := checked_fixture_node(t, schema, "scene", para.nodes)
	chapter := checked_fixture_node(t, schema, "chapter", {title.nodes[0], scene.nodes[0]})
	input := checked_fixture_node(t, schema, "doc", chapter.nodes)
	testing.expect(t, !tx.can_split(schema, b.document(t, schema, input), 4, 1, {{type = "scene"}}))
}

// Case: liftTarget / can't at the start of the doc
@(test)
lift_target_can_t_at_the_start_of_the_doc :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	expect_nonzero_lift_target(t, state, 0, false)
}

// Case: liftTarget / can't in the heading
@(test)
lift_target_can_t_in_the_heading :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	expect_nonzero_lift_target(t, state, 3, false)
}

// Case: liftTarget / can't in a subsection para
@(test)
lift_target_can_t_in_a_subsection_para :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	expect_nonzero_lift_target(t, state, 52, false)
}

// Case: liftTarget / can't in a figure caption
@(test)
lift_target_can_t_in_a_figure_caption :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	expect_nonzero_lift_target(t, state, 70, false)
}

// Case: liftTarget / can from a quote
@(test)
lift_target_can_from_a_quote :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	expect_nonzero_lift_target(t, state, 76, true)
}

// Case: liftTarget / can't in a section head
@(test)
lift_target_can_t_in_a_section_head :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	expect_nonzero_lift_target(t, state, 86, false)
}

// Case: liftTarget / notices unliftable content after or before
@(test)
lift_target_notices_unliftable_content_after_or_before :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.compile(t, {{name = "doc", content = "section+"}, {name = "section", content = "heading? p+"},
		{name = "heading", content = "p+"}, {name = "p", content = "text*"}, {name = "text", flags = {.Inline}}})
	para := checked_fixture_node(t, schema, "p", b.text("A").nodes)
	heading := checked_fixture_node(t, schema, "heading", {para.nodes[0], para.nodes[0], para.nodes[0]})
	section := checked_fixture_node(t, schema, "section", {heading.nodes[0], para.nodes[0]})
	input := checked_fixture_node(t, schema, "doc", section.nodes)
	state := state.State{schema = schema, doc = b.document(t, schema, input)}
	expect_lift_target(t, state, 3, 3, nil)
	expect_lift_target(t, state, 6, 6, nil)
	expect_lift_target(t, state, 3, 6, nil)
	expect_lift_target(t, state, 9, 9, 1)
}

// Case: findWrapping / can wrap the whole doc in a section
@(test)
find_wrapping_can_wrap_the_whole_doc_in_a_section :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	expect_wrapping(t, state, 0, 92, "sect", true)
}

// Case: findWrapping / can't wrap a head before a para in a section
@(test)
find_wrapping_can_t_wrap_a_head_before_a_para_in_a_section :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	expect_wrapping(t, state, 4, 4, "sect", false)
}

// Case: findWrapping / can wrap a top paragraph in a quote
@(test)
find_wrapping_can_wrap_a_top_paragraph_in_a_quote :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	expect_wrapping(t, state, 8, 8, "quote", true)
}

// Case: findWrapping / can't wrap a section head in a quote
@(test)
find_wrapping_can_t_wrap_a_section_head_in_a_quote :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	expect_wrapping(t, state, 18, 18, "quote", false)
}

// Case: findWrapping / can wrap a figure in a quote
@(test)
find_wrapping_can_wrap_a_figure_in_a_quote :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	expect_wrapping(t, state, 55, 74, "quote", true)
}

// Case: findWrapping / can't wrap a head in a figure
@(test)
find_wrapping_can_t_wrap_a_head_in_a_figure :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := structure_doc(t)
	expect_wrapping(t, state, 90, 90, "figure", false)
}

// Case: Transform / replace / automatically adds a heading to a section
@(test)
transform_replace_automatically_adds_a_heading_to_a_section :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := structure_schema(t)
	input := b.doc(n("sect", n("head", "foo"), n("para", "bar")))
	tr := state.transaction(state.State{schema = schema, doc = b.document(t, schema, input), selection = state.all_selection()})
	replace(t, &tr, 6, 6, {content = b.doc(n("sect"), n("sect")).nodes[0].content, open_start = 1, open_end = 1})
	want := b.doc(n("sect", n("head", "foo")), n("sect", n("head"), n("para", "bar")))
	testing.expect(t, b.equal_nodes({model.to_node(schema, tr.current.doc)}, want.nodes))
}

// Case: Transform / replace / suppresses impossible inputs
@(test)
transform_replace_suppresses_impossible_inputs :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := structure_schema(t)
	input := b.doc(n("para", "a"), n("para", "b"))
	tr := state.transaction(state.State{schema = schema, doc = b.document(t, schema, input), selection = state.all_selection()})
	replace(t, &tr, 3, 3, {content = b.doc(n("closing", ".")).nodes[0].content, open_start = 0, open_end = 0})
	want := b.doc(n("para", "a"), n("para", "b"))
	testing.expect(t, b.equal_nodes({model.to_node(schema, tr.current.doc)}, want.nodes))
}

// Case: Transform / replace / adds necessary nodes to the left
@(test)
transform_replace_adds_necessary_nodes_to_the_left :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := structure_schema(t)
	input := b.doc(n("sect", n("head", "foo"), n("para", "bar")))
	tr := state.transaction(state.State{schema = schema, doc = b.document(t, schema, input), selection = state.all_selection()})
	replace(t, &tr, 1, 3, {content = b.doc(n("sect"), n("sect", n("head", "hi"))).nodes[0].content, open_start = 1, open_end = 2})
	want := b.doc(n("sect", n("head")), n("sect", n("head", "hioo"), n("para", "bar")))
	testing.expect(t, b.equal_nodes({model.to_node(schema, tr.current.doc)}, want.nodes))
}

// Case: Transform / replace / adds a caption to a figure
@(test)
transform_replace_adds_a_caption_to_a_figure :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := structure_schema(t)
	input := b.doc()
	tr := state.transaction(state.State{schema = schema, doc = b.document(t, schema, input), selection = state.all_selection()})
	replace(t, &tr, 0, 0, {content = b.doc(n("figure", n("figureimage"))).nodes[0].content, open_start = 1, open_end = 0})
	want := b.doc(n("figure", n("caption"), n("figureimage")))
	testing.expect(t, b.equal_nodes({model.to_node(schema, tr.current.doc)}, want.nodes))
}

// Case: Transform / replace / adds an image to a figure
@(test)
transform_replace_adds_an_image_to_a_figure :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := structure_schema(t)
	input := b.doc()
	tr := state.transaction(state.State{schema = schema, doc = b.document(t, schema, input), selection = state.all_selection()})
	replace(t, &tr, 0, 0, {content = b.doc(n("figure", n("caption"))).nodes[0].content, open_start = 0, open_end = 1})
	want := b.doc(n("figure", n("caption"), n("figureimage")))
	testing.expect(t, b.equal_nodes({model.to_node(schema, tr.current.doc)}, want.nodes))
}

// Case: Transform / replace / can join figures
@(test)
transform_replace_can_join_figures :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := structure_schema(t)
	input := b.doc(n("figure", n("caption"), n("figureimage")), n("figure", n("caption"), n("figureimage")))
	tr := state.transaction(state.State{schema = schema, doc = b.document(t, schema, input), selection = state.all_selection()})
	replace(t, &tr, 3, 8, {})
	want := b.doc(n("figure", n("caption"), n("figureimage")))
	testing.expect(t, b.equal_nodes({model.to_node(schema, tr.current.doc)}, want.nodes))
}

// Case: Transform / replace / adds necessary nodes to a parent node
@(test)
transform_replace_adds_necessary_nodes_to_a_parent_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := structure_schema(t)
	input := b.doc(n("sect", n("head"), n("figure", n("caption"), n("figureimage"))))
	tr := state.transaction(state.State{schema = schema, doc = b.document(t, schema, input), selection = state.all_selection()})
	replace(t, &tr, 7, 9, {content = b.doc(n("para", "hi")).nodes[0].content, open_start = 0, open_end = 0})
	want := b.doc(n("sect", n("head"), n("figure", n("caption"), n("figureimage")), n("para", "hi")))
	testing.expect(t, b.equal_nodes({model.to_node(schema, tr.current.doc)}, want.nodes))
}
