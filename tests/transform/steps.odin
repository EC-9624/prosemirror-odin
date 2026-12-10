package transform_tests

import "pm:model"
import tx "pm:transform"
import b "../builders"
import "core:testing"

Merge_Input :: struct {
	from, to: int, value: Maybe(string),
}

merge_step :: proc(t: ^testing.T, schema: model.Schema, input: Merge_Input) -> tx.Step {
	value, present := input.value.(string)
	if !present {
		return tx.Replace_Step{from = input.from, to = input.to}
	} // null in mkStep selects Slice.empty.
	switch value {
	case "+em":
		return tx.Add_Mark_Step{from = input.from, to = input.to, mark = schema_mark(t, schema, "em")}
	case "-em":
		return tx.Remove_Mark_Step{from = input.from, to = input.to, mark = schema_mark(t, schema, "em")}
	case:
		return tx.Replace_Step {
			from = input.from,
			to = input.to,
			slice = {content = model.fragment_from(model.Node{type = "text", text = value})},
		}
	}
}

expect_merge :: proc(t: ^testing.T, left, right: Merge_Input, expected: bool) {
	schema := b.schema(t)
	a := merge_step(t, schema, left)
	b_step := merge_step(t, schema, right)
	merged, ok := tx.merge_replacements(schema, a, b_step)
	if !testing.expect_value(t, ok, expected) || !expected {
		return
	}
	doc := b.document(t, schema, b.doc(b.p("foobar")))
	once, ok_merged := tx.apply_step(schema, doc, merged)
	if !testing.expect(t, ok_merged, "apply merged step") {
		return
	}
	first, ok_a := tx.apply_step(schema, doc, a)
	if !testing.expect(t, ok_a, "apply first step") {
		return
	}
	twice, ok_b := tx.apply_step(schema, first.doc, b_step)
	if !testing.expect(t, ok_b, "apply second step to first result") {
		return
	}
	testing.expect(t, b.equal_nodes({model.to_node(schema, once.doc)}, {model.to_node(schema, twice.doc)}))
}

mapping :: proc(ranges: []tx.Map_Range, mirrors: [][2]int = nil) -> tx.Mapping {
	maps := make([]tx.Step_Map, len(ranges))
	for _, i in ranges {
		maps[i].ranges = ranges[i:i + 1]
	}
	return {maps = maps, mirrors = mirrors, to = len(maps)}
}

Mapping_Example :: struct {
	from, to, bias: int, lossy: bool,
}

mapped :: proc(from, to: int, bias := 1, lossy := false) -> Mapping_Example {
	return {from, to, bias, lossy}
}

expect_mapped :: proc(t: ^testing.T, m: tx.Mapping, examples: []Mapping_Example) {
	inverted := tx.append_mapping({}, m, true)
	for row in examples {
		testing.expect_value(t, tx.map_pipeline(m, row.from, row.bias).pos, row.to)
		if !row.lossy {
			testing.expect_value(t, tx.map_pipeline(inverted, row.to, row.bias).pos, row.from)
		}
	}
}

// A slice is a view over the same maps and mirrors; its bounds belong to the view.
mapping_slice :: proc(m: tx.Mapping, from: int, to := -1) -> tx.Mapping {
	view := m
	view.from = from
	view.to = len(m.maps) if to < 0 else to
	return view
}

expect_deleted :: proc(t: ^testing.T, m: tx.Mapping, pos, bias: int, expected: string) {
	r := tx.map_pipeline(m, pos, bias)
	flags: [dynamic]u8
	if r.deleted {
		append(&flags, 'd')
	}
	if r.deleted_before {
		append(&flags, 'b')
	}
	if r.deleted_after {
		append(&flags, 'a')
	}
	if r.deleted_across {
		append(&flags, 'x')
	}
	testing.expect_value(t, string(flags[:]), expected)
}
