#+feature dynamic-literals
package transform_tests

import "pm:model"
import "pm:state"
import b "../builders"
import "core:testing"

// Replace named specs in place; append new types in declaration order.
with_nodes :: proc(t: ^testing.T, changes: ..model.Content_Type) -> model.Schema {
	base := b.schema(t)
	types: [dynamic]model.Content_Type
	append(&types, ..base.types)
	for spec in changes {
		replaced := false
		for &original in types {
			if original.name == spec.name {
				original = spec
				replaced = true
				break
			}
		}
		if !replaced {
			append(&types, spec)
		}
	}
	schema, ok := model.compile_schema(types[:], base.marks, base.mark_rules)
	testing.expect(t, ok)
	return schema
}

custom_transform :: proc(t: ^testing.T, schema: model.Schema, input: b.Fragment) -> Transform {
	doc := b.document(t, schema, input)
	from := input.tags["a"]
	to, has_end := input.tags["b"]
	return {
		state.transaction({schema = schema, doc = doc, selection = state.all_selection()}),
		input,
		from,
		to if has_end else from,
	}
}

expect_result :: proc(t: ^testing.T, edit: Transform, want: b.Fragment) {
	testing.expect(t, b.equal_nodes({model.to_node(edit.current.schema, edit.current.doc)}, want.nodes))
}

body :: proc(items: ..b.Child) -> b.Fragment {
	return b.node("body", nil, ..items)
}

colored :: proc(color: string, items: ..b.Child) -> b.Fragment {
	return b.node("blockquote", {"color" = color}, ..items)
}

comment_schema :: proc(t: ^testing.T, paragraph := false) -> model.Schema {
	types := []model.Content_Type{{name = "doc", content = "text*"}, {name = "text", flags = {.Inline}}}
	if paragraph {
		types = {
			{name = "doc", content = "p+"},
			{name = "p", content = "text*"},
			{name = "text", flags = {.Inline}},
		}
	}
	schema := b.compile(t, types, {"comment"})
	schema.mark_rules[0].excludes = ""
	schema.mark_rules[0].attributes = comment_attrs[:]
	return schema
}

comment_attrs := [?]model.Attribute_Spec{{name = "id", required = true}}

schema_mark :: proc(t: ^testing.T, schema: model.Schema, name: string, attrs: model.Attrs = nil) -> model.Mark {
	mark, err := model.create_mark(schema, name, attrs)
	testing.expect(t, model.is_ok(err), model.error_message(err))
	return mark
}

checked_fixture_node :: proc(
	t: ^testing.T,
	schema: model.Schema,
	name: string,
	children: []model.Node,
	marks: []model.Mark = nil,
) -> b.Fragment {
	node, err := model.create_node_checked(schema, name, nil, children, marks)
	testing.expect(t, model.is_ok(err), model.error_message(err))
	return {nodes = model.fragment_from(node)}
}

// OrderedMap.append moves overridden specs to the end. These pinned schemas
// supply only nodes to Schema, so none of the base mark types are inherited.
append_node_specs :: proc(t: ^testing.T, changes: ..model.Content_Type) -> model.Schema {
	replaced := make(map[string]bool)
	for spec in changes {
		replaced[spec.name] = true
	}
	types: [dynamic]model.Content_Type
	for spec in b.schema(t).types {
		if !replaced[spec.name] {
			append(&types, spec)
		}
	}
	append(&types, ..changes)
	return b.compile(t, types[:])
}
