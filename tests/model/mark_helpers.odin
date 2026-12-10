#+feature dynamic-literals
package model_tests

import "pm:model"
import b "../builders"
import "core:testing"

fixture_mark :: proc(t: ^testing.T, schema: model.Schema, name: string, attrs: model.Attrs = nil) -> model.Mark {
	mark, err := model.create_mark(schema, name, attrs)
	testing.expect(t, model.is_ok(err), model.error_message(err))
	return mark
}

Basic_Marks :: struct {
	schema: model.Schema, em, strong, code: model.Mark,
}

basic_marks :: proc(t: ^testing.T) -> Basic_Marks {
	schema := b.schema(t)
	return {
		schema,
		fixture_mark(t, schema, "em"),
		fixture_mark(t, schema, "strong"),
		fixture_mark(t, schema, "code"),
	}
}

link :: proc(t: ^testing.T, schema: model.Schema, href: string, title: Maybe(string) = nil) -> model.Mark {
	attrs := model.Attrs {
		"href" = href,
	}
	if value, present := title.(string); present {
		attrs["title"] = value
	}
	return fixture_mark(t, schema, "link", attrs)
}

id_attribute := [?]model.Attribute_Spec{{name = "id", required = true}}
custom_mark_rules := [?]model.Mark_Rule {
	{name = "remark", noninclusive = true, attributes = id_attribute[:]},
	{name = "user", excludes = "_", attributes = id_attribute[:]},
	{name = "strong", excludes = "em-group"},
	{name = "em", group = "em-group", excludes = "em"},
}

custom_node_types := [?]model.Content_Type {
	{name = "doc", content = "paragraph+"},
	{name = "paragraph", content = "text*"},
	{name = "text", flags = {.Inline}},
}
custom_mark_names := [?]string{"remark", "user", "strong", "em"}
Custom_Marks :: struct {
	schema: model.Schema, remark1, remark2, user1, user2, em, strong: model.Mark,
}

custom_marks :: proc(t: ^testing.T) -> Custom_Marks {
	schema, ok := model.compile_schema(custom_node_types[:], custom_mark_names[:], custom_mark_rules[:])
	testing.expect(t, ok)
	return {
		schema = schema,
		remark1 = fixture_mark(t, schema, "remark", {"id" = 1}),
		remark2 = fixture_mark(t, schema, "remark", {"id" = 2}),
		user1 = fixture_mark(t, schema, "user", {"id" = 1}),
		user2 = fixture_mark(t, schema, "user", {"id" = 2}),
		em = fixture_mark(t, schema, "em"),
		strong = fixture_mark(t, schema, "strong"),
	}
}

custom_marks_at :: proc(t: ^testing.T, m: Custom_Marks, pos: int) -> []model.Mark {
	text :: proc(value: string, marks: []model.Mark = nil) -> model.Node {
		return {type = "text", text = value, marks = marks}
	}
	checked :: proc(t: ^testing.T, schema: model.Schema, name: string, content: []model.Node) -> model.Node {
		node, err := model.create_node_checked(schema, name, nil, content)
		testing.expect(t, model.is_ok(err), model.error_message(err))
		return node
	}
	first := checked(t, m.schema, "paragraph", {text("one", {m.remark1, m.strong}), text("two")})
	second := checked(
		t,
		m.schema,
		"paragraph",
		{text("one"), text("two", {m.remark1}), text("three", {m.remark1})},
	)
	third := checked(t, m.schema, "paragraph", {text("one", {m.remark2}), text("two", {m.remark1})})
	root := checked(t, m.schema, "doc", {first, second, third})
	doc, valid := model.from_node(m.schema, root)
	testing.expect(t, valid)
	return model.marks_at(m.schema, doc, pos)
}
