// Package schema_basic provides the standard ProseMirror basic schema with
// common block nodes (doc, paragraph, blockquote, horizontal_rule, heading,
// code_block, ordered_list, bullet_list, list_item), inline nodes (text,
// image, hard_break), and marks (link, em, strong, code).
//
// Memory contract: schema() allocates the compiled model.Schema and its rules
// on context.allocator (typically a long-lived arena); temporary parse buffers
// during compilation use context.temp_allocator.
package schema_basic

import "../model"
import "core:slice"

@(private = "file", rodata)
basic_link_attributes := [?]model.Attribute_Spec {
	{name = "href", types = {.String}, required = true},
	{name = "title", types = {.Null, .String}},
}

@(private = "file", rodata)
basic_heading_attributes := [?]model.Attribute_Spec {
	{name = "level", types = {.Number}},
}

@(private = "file", rodata)
basic_image_attributes := [?]model.Attribute_Spec {
	{name = "src", types = {.String}, required = true},
}

@(private = "file", rodata)
basic_order_attributes := [?]model.Attribute_Spec {
	{name = "order", types = {.Number}},
}

@(private = "file", rodata)
basic_mark_names := [?]string{"link", "em", "strong", "code"}

schema :: proc() -> model.Schema {
	image_attrs := make(model.Attrs)
	image_attrs["src"], image_attrs["alt"], image_attrs["title"] = nil, nil, nil

	heading_attrs := make(model.Attrs)
	heading_attrs["level"] = 1

	order_attrs := make(model.Attrs)
	order_attrs["order"] = 1

	types := slice.clone(
		[]model.Content_Type {
			{name = "doc", content = "block+", flags = {.No_Marks}},
			{name = "paragraph", group = "block", content = "inline*"},
			{name = "blockquote", group = "block", content = "block+", flags = {.Defining, .No_Marks}},
			{name = "horizontal_rule", group = "block", flags = {.Leaf}},
			{
				name = "heading",
				group = "block",
				content = "inline*",
				flags = {.Defining},
				default_attrs = heading_attrs,
				attributes = basic_heading_attributes[:],
			},
			{name = "code_block", group = "block", content = "text*", flags = {.Defining, .No_Marks, .Code}},
			{name = "text", group = "inline", flags = {.Inline, .Leaf}},
			{
				name = "image",
				group = "inline",
				flags = {.Inline, .Leaf, .Required_Attrs},
				default_attrs = image_attrs,
				attributes = basic_image_attributes[:],
			},
			{name = "hard_break", group = "inline", flags = {.Inline, .Leaf, .Non_Selectable}},
			{
				name = "ordered_list",
				group = "block",
				content = "list_item+",
				flags = {.No_Marks},
				default_attrs = order_attrs,
				attributes = basic_order_attributes[:],
			},
			{name = "bullet_list", group = "block", content = "list_item+", flags = {.No_Marks}},
			{name = "list_item", content = "paragraph block*", flags = {.Defining, .No_Marks}},
		},
	)

	mark_rules := slice.clone(
		[]model.Mark_Rule {
			{
				name = "link",
				excludes = "link",
				noninclusive = true,
				attributes = basic_link_attributes[:],
			},
			{name = "em", excludes = "em"},
			{name = "strong", excludes = "strong"},
			{name = "code", excludes = "code"},
		},
	)

	compiled, ok := model.compile_schema(types, slice.clone(basic_mark_names[:]), mark_rules)
	assert(ok)
	return compiled
}
