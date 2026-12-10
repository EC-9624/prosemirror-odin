package commands_tests

import "pm:model"
import "pm:state"
import b "../builders"
import "core:math/bits"
import "core:testing"

expect_stored_count :: proc(t: ^testing.T, state: state.State, count: int) {
	stored, has_stored := state.stored_marks.?
	testing.expect(t, has_stored)
	testing.expect_value(t, int(bits.count_ones(stored.bits)), count)
}

// The custom split fixtures use Schema.node (checked) rather than test-builder
// nodes. Preserve the fixture tags while constructing each non-text node.
checked_fixture :: proc(t: ^testing.T, schema: model.Schema, fixture: b.Fragment) -> b.Fragment {
	build :: proc(t: ^testing.T, schema: model.Schema, n: model.Node) -> model.Node {
		if n.type == "text" {
			return n
		}
		children := make([]model.Node, len(n.content))
		for child, i in n.content {
			children[i] = build(t, schema, child)
		}
		node, err := model.create_node_checked(schema, n.type, n.attrs, children, n.marks)
		testing.expect(t, model.is_ok(err), model.error_message(err))
		return node
	}
	nodes := make([]model.Node, len(fixture.nodes))
	for n, i in fixture.nodes {
		nodes[i] = build(t, schema, n)
	}
	return {nodes, fixture.tags}
}

footnote_schema :: proc(t: ^testing.T) -> model.Schema {
	return b.compile(
		t,
		{
			{name = "text", flags = {.Inline}},
			{name = "doc", content = "para+"},
			{name = "footnote", content = "text*", flags = {.Atom, .Inline}},
			{name = "para", content = "(text | footnote)*"},
		},
		{"em"},
	)
}

heading_schema :: proc(t: ^testing.T) -> model.Schema {
	base := b.schema(t)
	types: [dynamic]model.Content_Type
	for spec in base.types {
		spec := spec
		switch spec.name {
		case "doc":
			spec.content = "heading block*"
		case "heading":
			spec = {
				name = "heading",
				content = "inline*",
			}
		}
		append(&types, spec)
	}
	append(&types, model.Content_Type{name = "span", flags = {.Inline}, group = "inline", content = "inline*"})
	result, ok := model.compile_schema(types[:], nil)
	testing.expect(t, ok)
	return result
}
