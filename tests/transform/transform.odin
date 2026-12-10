package transform_tests

import "pm:model"
import "pm:state"
import tx "pm:transform"
import b "../builders"
import "core:encoding/json"
import "core:testing"

Transform :: struct {
	using tr: state.Transaction,
	input: b.Fragment,
	from, to: int,
}

transform :: proc(t: ^testing.T, input: b.Fragment, linebreak := false) -> Transform {
	schema := b.schema(t)
	if linebreak {
		// The upstream linebreak schema reuses the node specs, but declares no marks.
		for &spec in schema.types {
			if spec.name == "hard_break" {
				spec.flags += {.Linebreak}
			} else {
				spec.flags -= {.Linebreak}
			}
		}
		schema = b.compile(t, schema.types)
	}
	return custom_transform(t, schema, input)
}

// Mirrors transform/test/trans.ts: compare the result, undo all steps, replay
// serialized steps, then check every tagged position through both mappings.
expect_transform :: proc(t: ^testing.T, edit: Transform, expected: b.Fragment) {
	schema := edit.before.schema
	result := model.to_node(schema, edit.current.doc)
	testing.expect(t, b.equal_nodes({result}, expected.nodes), "transformed document")

	doc := edit.current.doc
	for i := len(edit.inverses) - 1; i >= 0; i -= 1 {
		back, ok := tx.apply_step(schema, doc, edit.inverses[i])
		if !testing.expect(t, ok, "inverse rejected") {
			return
		}
		doc = back.doc
	}
	testing.expect(t, b.equal_nodes({model.to_node(schema, doc)}, edit.input.nodes), "inverse document")

	doc = edit.before.doc
	for step in edit.steps {
		bytes, encoded := json.marshal(tx.wire_step(step))
		if !testing.expect_value(t, encoded, nil) {
			return
		}
		wire: tx.Wire_Step
		if !testing.expect_value(t, json.unmarshal(bytes, &wire), nil) {
			return
		}
		copy, decoded := tx.step_from_wire(wire)
		if !testing.expect(t, decoded, "step_from_wire failed") {
			return
		}
		replayed, ok := tx.apply_step(schema, doc, copy)
		if !testing.expect(t, ok, "decoded step rejected") {
			return
		}
		doc = replayed.doc
	}
	testing.expect(t, b.equal_nodes({model.to_node(schema, doc)}, {result}), "serialized step replay")

	count := len(edit.maps)
	round_trip := tx.Mapping {
		maps = make([]tx.Step_Map, 2 * count),
		mirrors = make([][2]int, count),
		to = 2 * count,
	}
	for m, i in edit.maps {
		mirror := 2 * count - 1 - i
		round_trip.maps[i] = tx.inverse_map(m)
		round_trip.maps[mirror] = m
		round_trip.mirrors[i] = {i, mirror}
	}
	for tag, want in expected.tags {
		pos, tagged := edit.input.tags[tag]
		if !testing.expect(t, tagged, tag) {
			return
		}
		testing.expect_value(t, tx.map_through(edit.maps[:], pos), want)
		testing.expect_value(t, tx.map_pipeline(round_trip, pos).pos, pos)
	}
}

source_slice :: proc(t: ^testing.T, schema: model.Schema, source: b.Fragment, parents := false) -> model.Slice {
	if len(source.nodes) != 1 {
		testing.fail_now(t, "source slice requires one donor root")
	}
	root := source.nodes[0]
	from, has_start := source.tags["a"]
	to, has_end := source.tags["b"]
	if !testing.expect(t, has_start && has_end, "source slice requires both <a> and <b>") {
		return {}
	}
	edge := 0 if root.type == "doc" else 1
	s, ok := model.slice_node(schema, root, from - edge, to - edge, parents)
	testing.expect(t, ok)
	return s
}

replace :: proc(t: ^testing.T, tr: ^state.Transaction, from, to: int, s: model.Slice) {
	testing.expect(t, state.replace_at(tr, from, to, s), "replacement fitter rejected the input")
}

replace_range_tagged :: proc(t: ^testing.T, edit: ^Transform, s: model.Slice) {
	from, to := replacement_range(t, edit.input)
	step, ok := tx.fit_replacement(edit.current.schema, edit.current.doc, from, to, s)
	if !testing.expect(t, ok, "replacement fitter rejected the input") {
		return
	}
	if step != nil {
		testing.expect(t, state.add_step(&edit.tr, step))
	}
}

mark_range :: proc(
	t: ^testing.T,
	tr: ^state.Transaction,
	from, to: int,
	mark: model.Mark,
	add: bool,
	by_type := false,
) {
	for step in tx.mark_steps(tr.current.schema, tr.current.doc, from, to, mark, add, by_type) {
		testing.expect(t, state.add_step(tr, step))
	}
}

tagged_block_range :: proc(edit: Transform) -> (int, int, bool) {
	return range_at(edit.current, edit.from, edit.to)
}

// The pinned replacement helpers require <a>; a missing or zero <b> means
// insert at <a>. Builder tags on a non-doc root include its opening token.
replacement_range :: proc(t: ^testing.T, input: b.Fragment) -> (int, int) {
	from, found := input.tags["a"]
	if !found {
		testing.fail_now(t, "replacement requires <a>")
	}
	edge := 0 if input.nodes[0].type == "doc" else 1
	to, has_end := input.tags["b"]
	if !has_end || to == edge {
		to = from
	}
	return from - edge, to - edge
}

replace_tagged :: proc(t: ^testing.T, edit: ^Transform, s: model.Slice) {
	from, to := replacement_range(t, edit.input)
	replace(t, &edit.tr, from, to, s)
}

replace_tagged_with_node :: proc(t: ^testing.T, edit: ^Transform, node: model.Node) {
	from, to := replacement_range(t, edit.input)
	step, fits := tx.replace_range_with(edit.current.schema, edit.current.doc, from, to, node)
	testing.expect(t, fits && state.add_step(&edit.tr, step))
}
