#+feature dynamic-literals
package builders

import "pm:model"
import editor "pm:state"
import "core:fmt"
import "core:slice"
import "core:testing"

compile :: proc(t: ^testing.T, types: []model.Content_Type, marks: []string = nil) -> model.Schema {
	result, ok := model.compile_schema(slice.clone(types), slice.clone(marks))
	testing.expect(t, ok)
	return result
}

// Node order matters: filling an empty block uses the first permitted type.
schema :: proc(t: ^testing.T, list_item_content := "paragraph block*", mixed_items := false) -> model.Schema {
	types := []model.Content_Type {
		{name = "doc", content = "block+", flags = {.No_Marks}},
		{name = "paragraph", group = "block", content = "inline*"},
		{name = "blockquote", group = "block", content = "block+", flags = {.Defining, .No_Marks}},
		{name = "horizontal_rule", group = "block"},
		{
			name = "heading",
			group = "block",
			content = "inline*",
			flags = {.Defining},
			default_attrs = {"level" = 1},
			attributes = {{name = "level", types = {.Number}}},
		},
		{name = "code_block", group = "block", content = "text*", flags = {.Defining, .No_Marks, .Code}},
		{name = "text", group = "inline", flags = {.Inline}},
		{
			name = "image",
			group = "inline",
			flags = {.Inline, .Required_Attrs},
			default_attrs = {"src" = nil, "alt" = nil, "title" = nil},
			attributes = {{name = "src", types = {.String}, required = true}},
		},
		{name = "hard_break", group = "inline", flags = {.Inline, .Non_Selectable}},
		{name = "ordered_list", group = "block", content = "list_item+", default_attrs = {"order" = 1}},
		{name = "bullet_list", group = "block", content = "list_item+"},
		{name = "list_item", content = list_item_content, flags = {.Defining}},
		{
			name = "task_item",
			content = list_item_content,
			flags = {.Defining},
			default_attrs = {"checked" = false},
		},
	}
	if !mixed_items {
		types = types[:len(types) - 1]
	}
	marks := []string{"link", "em", "strong", "code"}
	rules := []model.Mark_Rule {
		{
			name = "link",
			excludes = "link",
			noninclusive = true,
			attributes = slice.clone(
				[]model.Attribute_Spec {
					{name = "href", types = {.String}, required = true},
					{name = "title", types = {.Null, .String}},
				},
			),
		},
		{name = "em", excludes = "em"},
		{name = "strong", excludes = "strong"},
		{name = "code", excludes = "code"},
	}
	for &spec in types {
		spec.attributes = slice.clone(spec.attributes)
		if mixed_items && spec.name == "bullet_list" {
			spec.content = "(list_item | task_item)+"
		}
	}
	result, ok := model.compile_schema(slice.clone(types), slice.clone(marks), slice.clone(rules))
	testing.expect(t, ok)
	return result
}

expect_command :: proc(t: ^testing.T, tr: editor.Transaction, handled: bool, expected: Fragment) {
	current := tr.before
	if handled {
		next, ok := editor.apply_transaction(current, tr)
		if !testing.expect(t, ok) {
			return
		}
		current = next
	}
	if len(expected.nodes) == 0 {
		testing.expect(
			t,
			equal_nodes(
				{model.to_node(current.schema, current.doc)},
				{model.to_node(current.schema, tr.before.doc)},
			),
		)
		return
	}
	actual := model.to_node(current.schema, current.doc)
	if !equal_nodes({actual}, expected.nodes) {
		testing.expect(t, false, fmt.tprintf("expected %v, got %v", expected.nodes[0], actual))
	}
	if "a" in expected.tags {
		want := state(t, current.schema, expected)
		testing.expect_value(t, current.selection, want.selection)
	}
}
