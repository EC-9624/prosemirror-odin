#+feature dynamic-literals
package model_tests

import "pm:model"
import b "../builders"
import "core:encoding/json"
import "core:fmt"
import "core:slice"
import "core:testing"

expect_cut :: proc(t: ^testing.T, input, want: b.Fragment) {
	root := input.nodes[0]
	to, tagged := input.tags["b"]
	if !tagged {
		to = model.fragment_size(root.content)
	}
	part, ok := model.cut_node(b.schema(t), root, input.tags["a"], to)
	testing.expect(t, ok && b.equal_nodes({part}, want.nodes))
}

expect_visits :: proc(t: ^testing.T, input: b.Fragment, expected: []string) {
	Traversal :: struct {
		t: ^testing.T, root: model.Node, expected: []string, count: int,
	}
	traversal := Traversal {
		t = t,
		root = input.nodes[0],
		expected = expected,
	}
	model.nodes_between(
		traversal.root,
		input.tags["a"],
		input.tags["b"],
		proc(n: model.Node, pos: int, parent: model.Node, index: int, user_data: rawptr) -> bool {
			visits := (^Traversal)(user_data)
			if !testing.expect(visits.t, visits.count < len(visits.expected), "unexpected extra node") {
				return false
			}
			testing.expect_value(
				visits.t,
				n.text if n.type == "text" else n.type,
				visits.expected[visits.count],
			)
			visits.count += 1
			if n.type != "text" {
				if !testing.expect(visits.t, index >= 0 && index < len(parent.content)) {
					return false
				}
				testing.expect_value(visits.t, model.node_at_ref(visits.root, pos), &parent.content[index])
			}
			return true
		},
		&traversal,
	)
	testing.expect_value(t, traversal.count, len(expected))
}

expect_node_json :: proc(t: ^testing.T, input: b.Fragment) {
	bytes, err := json.marshal(input.nodes[0])
	if !testing.expect_value(t, err, nil) {
		return
	}
	copy: model.Node
	if !testing.expect_value(t, json.unmarshal(bytes, &copy), nil) {
		return
	}
	schema := b.schema(t)
	doc, ok := model.from_node(schema, copy)
	testing.expect(t, ok && b.equal_nodes({model.to_node(schema, doc)}, input.nodes))
}

expect_fragment :: proc(t: ^testing.T, nodes: []model.Node, expected: b.Fragment) {
	result := expected.nodes[0]
	result.content = nodes
	testing.expect(t, b.equal_nodes({result}, expected.nodes))
}

contact_attributes := [?]model.Attribute_Spec{{name = "name", required = true}, {name = "email", required = true}}

contact_schema :: proc(t: ^testing.T) -> model.Schema {
	schema := b.compile(
		t,
		{
			{name = "doc", content = "paragraph+"},
			{name = "paragraph", content = "(text|contact)*"},
			{name = "text", flags = {.Inline}},
			{
				name = "contact",
				flags = {.Inline, .Required_Attrs},
				default_attrs = {"name" = nil, "email" = nil},
				attributes = contact_attributes[:],
			},
			{name = "hard_break"},
		},
	)
	rule := &schema.nodes["contact"]
	rule.leaf_text = contact_text
	text := &schema.nodes["text"]
	text.to_debug_string = proc(_: model.Node, _: int) -> string { return "custom_text" }
	br := &schema.nodes["hard_break"]
	br.to_debug_string = proc(_: model.Node, _: int) -> string { return "custom_hard_break" }
	return schema
}

contact_document :: proc(schema: model.Schema, greeting, name, email: string) -> (model.Node, model.Model_Error) {
	contact, err := model.create_node_checked(schema, "contact", {"name" = name, "email" = email})
	if !model.is_ok(err) {
		return {}, err
	}
	children := slice.clone([]model.Node{b.text(greeting).nodes[0], contact})
	paragraph, paragraph_err := model.create_node_checked(schema, "paragraph", {}, children)
	if !model.is_ok(paragraph_err) {
		return {}, paragraph_err
	}
	return model.create_node_checked(schema, "doc", {}, model.fragment_from(paragraph))
}

contact_text :: proc(n: model.Node, _: int) -> string {
	return fmt.aprintf("%s <%s>", n.attrs["name"].(string), n.attrs["email"].(string))
}
