#+feature dynamic-literals
package core_tests

import "pm:commands"
import "pm:model"
import "pm:schema_basic"
import pm_state "pm:state"
import "pm:transform"
import b "../builders"
import "core:testing"

@(test)
model_constructors_copy_attributes_and_apply_defaults :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	attrs := model.Attrs {
		"href" = "/one",
	}
	link, err := model.create_mark(schema, "link", attrs)
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) {
		return
	}
	attrs["href"] = "/two"
	testing.expect_value(t, link.attrs["href"], "/one")
	title, has_title := link.attrs["title"]
	testing.expect(t, has_title && title == nil)

	heading, node_err := model.create_node(schema, "heading")
	if !testing.expect(t, model.is_ok(node_err), model.error_message(node_err)) {
		return
	}
	testing.expect_value(t, heading.attrs["level"], 1)
}

@(test)
replace_inside_a_heading_preserves_its_wrapper :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	input := model.Node {
		type = "heading",
		attrs = {"level" = 2},
		content = {{type = "text", text = "ax"}},
	}
	result, step, ok := transform.replace_in_node(schema, input, 1, 2, {content = {{type = "text", text = "b"}}})
	_, is_replace := step.(transform.Replace_Step)
	if !testing.expect(t, ok && is_replace) {
		return
	}
	testing.expect_value(t, result.type, "heading")
	testing.expect_value(t, result.attrs["level"], 2)
	testing.expect_value(t, result.content[0].text, "ab")
	testing.expect_value(t, input.content[0].text, "ax")
}

@(test)
heading_attributes_are_owned_and_defaulted :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	doc, valid := model.from_node(schema, {type = "doc", content = {{type = "heading"}}})
	testing.expect(t, valid)
	testing.expect_value(t, model.to_node(schema, doc).content[0].attrs["level"], 1)
	state, _ := pm_state.create_state(schema, doc, {1, 1})
	tr := pm_state.transaction(state)
	attrs := make(model.Attrs)
	attrs["level"] = 2
	testing.expect(t, commands.set_block_type(&tr, "heading", attrs))
	attrs["level"] = 6
	fwd, fwd_ok := tr.steps[0].(transform.Replace_Around_Step)
	inv, inv_ok := tr.inverses[0].(transform.Replace_Around_Step)
	testing.expect(t, fwd_ok && inv_ok)
	testing.expect_value(t, fwd.slice.content[0].attrs["level"], 2)
	testing.expect_value(t, model.to_node(schema, tr.current.doc).content[0].attrs["level"], 2)
	testing.expect_value(t, inv.slice.content[0].attrs["level"], 1)
	testing.expect_value(t, model.to_node(schema, state.doc).content[0].attrs["level"], 1)
}

@(test)
rejected_split_is_atomic :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	base := schema_basic.schema()
	types := make([]model.Content_Type, len(base.types))
	copy(types, base.types)
	for &spec in types {
		if spec.name == "doc" {
			// Equivalent to doc: {content: "paragraph"}.
			spec.content = "paragraph"
		}
	}
	schema, compiled := model.compile_schema(types, base.marks, base.mark_rules)
	if !testing.expect(t, compiled) {
		return
	}
	doc, ok := model.from_node(
		schema,
		{type = "doc", content = {{type = "paragraph", content = {{type = "text", text = "hello"}}}}},
	)
	testing.expect(t, ok)
	state, _ := pm_state.create_state(schema, doc, {2, 5})
	tr := pm_state.transaction(state)
	testing.expect(t, !commands.split_block(&tr))
	testing.expect_value(t, tr.current.selection, state.selection)
	testing.expect_value(t, len(tr.steps), 0)
	testing.expect_value(t, model.to_node(schema, tr.current.doc).content[0].content[0].text, "hello")
}

@(test)
invalid_paste_keeps_selection :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	doc, _ := model.from_node(
		schema,
		{type = "doc", content = {{type = "paragraph", content = {{type = "text", text = "ab"}}}}},
	)
	state, _ := pm_state.create_state(schema, doc, {3, 1})
	tr := pm_state.transaction(state)
	invalid := []model.Slice {
		{content = {{type = "unknown", content = {{type = "text", text = "x"}}}}, open_start = 1},
		{content = {{type = "paragraph"}}, open_start = 2},
		{content = {{type = "text", text = "x", marks = {{type = "unknown"}}}}},
	}
	for slice in invalid {
		testing.expect(t, !pm_state.replace_selection(&tr, slice))
		testing.expect_value(t, tr.current.selection, state.selection)
		testing.expect_value(t, len(tr.steps), 0)
	}
}
