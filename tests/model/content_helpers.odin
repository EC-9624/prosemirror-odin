package model_tests

import "pm:model"
import "pm:transform"
import b "../builders"
import "core:slice"
import "core:strings"
import "core:testing"

expect_match :: proc(t: ^testing.T, expression, sequence: string, want: bool) {
	program, parsed := model.compile_content(expression, b.schema(t).types)
	if !testing.expect(t, parsed) {
		return
	}
	cursor := model.content_closure(program, {0})
	if sequence != "" {
		for name in strings.split(sequence, " ") {
			cursor = model.match_child(program, cursor, name)
			if len(cursor) == 0 {
				break
			}
		}
	}
	testing.expect_value(t, slice.contains(cursor, program.end), want)
}

// Match the prefix of a synthetic parent governed by this expression.
expression_parent :: proc(
	t: ^testing.T,
	expression: string,
	before: b.Fragment,
) -> (
	model.Schema,
	model.Fit_Parent,
) {
	schema := b.schema(t)
	program, parsed := model.compile_content(expression, schema.types)
	testing.expect(t, parsed)
	schema.nodes["parent"] = {
		expression = new_clone(program),
	}
	return schema, model.parent_after(schema, "parent", before.nodes[0].content)
}

expect_fill :: proc(t: ^testing.T, expression: string, before, after, want: b.Fragment) {
	schema, parent := expression_parent(t, expression, before)
	if !testing.expect(t, len(parent.states) > 0, "prefix did not match") {
		return
	}
	added, fits := transform.fill_before(schema, parent, after.nodes[0].content, true)
	if !testing.expect_value(t, fits, len(want.nodes) != 0) || !fits {
		return
	}
	testing.expect(t, b.equal_nodes(added, want.nodes[0].content))
}

expect_two_fills :: proc(
	t: ^testing.T,
	expression: string,
	before, mid, after, left: b.Fragment,
	right := b.Fragment{},
) {
	schema, parent := expression_parent(t, expression, before)
	if !testing.expect(t, len(parent.states) > 0, "prefix did not match") {
		return
	}
	first, fits := transform.fill_before(schema, parent, mid.nodes[0].content, false)
	second: []model.Node
	if fits {
		prefix: [dynamic]model.Node
		append(&prefix, ..before.nodes[0].content)
		append(&prefix, ..first)
		append(&prefix, ..mid.nodes[0].content)
		parent = model.parent_after(schema, parent.name, prefix[:])
		if !testing.expect(t, len(parent.states) > 0, "filled prefix did not match") {
			return
		}
		second, fits = transform.fill_before(schema, parent, after.nodes[0].content, true)
	}
	if !testing.expect_value(t, fits, len(left.nodes) != 0) || !fits {
		return
	}
	testing.expect(t, b.equal_nodes(first, left.nodes[0].content))
	testing.expect(t, b.equal_nodes(second, right.nodes[0].content))
}
