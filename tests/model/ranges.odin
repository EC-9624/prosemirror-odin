package model_tests

import "pm:model"
import b "../builders"
import "core:strings"
import "core:testing"

tagged_slice :: proc(t: ^testing.T, schema: model.Schema, source: b.Fragment, parents := false) -> model.Slice {
	if len(source.nodes) == 0 {
		return {}
	}
	root := source.nodes[0]
	end, tagged := source.tags["b"]
	if !tagged {
		end = model.fragment_size(root.content)
	}
	s, ok := model.slice_node(schema, root, source.tags["a"], end, parents)
	testing.expect(t, ok, "could not slice the tagged range")
	return s
}

expect_slice :: proc(t: ^testing.T, source, expected: b.Fragment, open_start, open_end: int) {
	s := tagged_slice(t, b.schema(t), source)
	testing.expect(t, b.equal_nodes(s.content, expected.nodes[0].content))
	testing.expect_value(t, s.open_start, open_start)
	testing.expect_value(t, s.open_end, open_end)
}

expect_replacement :: proc(t: ^testing.T, source, insert, expected: b.Fragment, error := "") {
	schema := b.schema(t)
	doc := b.document(t, schema, source)
	next, err := model.replace_node(
		schema,
		doc,
		source.tags["a"],
		source.tags["b"],
		tagged_slice(t, schema, insert),
	)
	message := model.error_message(err)
	if error != "" {
		testing.expect(t, strings.contains(strings.to_lower(message), error), message)
		return
	}
	if !testing.expect(t, model.is_ok(err), message) {
		return
	}
	testing.expect(t, b.equal_nodes({model.to_node(schema, next)}, expected.nodes))
}

expect_diff :: proc(t: ^testing.T, before, after: b.Fragment, backward: bool) {
	left, right := before.nodes[0].content, after.nodes[0].content
	start_left := model.fragment_size(left) if backward else 0
	start_right := model.fragment_size(right) if backward else 0
	found := model.fragment_diff(left, right, start_left, start_right, backward)
	position, differs := found.(model.Diff_Pos)
	want, tagged := before.tags["a"]
	if testing.expect_value(t, differs, tagged) && tagged {
		testing.expect_value(t, position.a, want)
	}
}
