package transform_tests

import "pm:model"
import "pm:state"
import tx "pm:transform"
import b "../builders"
import "core:testing"

structure_schema :: proc(t: ^testing.T) -> model.Schema {
	return b.compile(
		t,
		{
			{name = "doc", content = "head? block* sect* closing?"},
			{name = "para", content = "text*", group = "block"},
			{name = "head", content = "text*", flags = {.No_Marks}},
			{name = "figure", content = "caption figureimage", group = "block"},
			{name = "quote", content = "block+", group = "block"},
			{name = "figureimage"},
			{name = "caption", content = "text*", flags = {.No_Marks}},
			{name = "sect", content = "head block* sect*"},
			{name = "closing", content = "text*"},
			{name = "text", group = "inline", flags = {.Inline}},
			{name = "fixed", group = "block", content = "head para closing"},
		},
		{"em"},
	)
}

n :: proc(name: string, children: ..b.Child) -> b.Fragment {
	part := b.node(name, nil, ..children)
	if name == "figureimage" {
		part.nodes[0].leaf = true
	}
	return part
}

structure_doc :: proc(t: ^testing.T) -> state.State {
	fixture := b.doc(
		n("head", "Head"),
		n("para", "Intro"),
		n(
			"sect",
			n("head", "Section head"),
			n(
				"sect",
				n("head", "Subsection head"),
				n("para", "Subtext"),
				n("figure", n("caption", "Figure caption"), n("figureimage")),
				n("quote", n("para", "!")),
			),
		),
		n("sect", n("head", "S2"), n("para", "Yes")),
		n("closing", "fin"),
	)
	schema := structure_schema(t)
	return {schema = schema, doc = b.document(t, schema, fixture)}
}

range_at :: proc(state: state.State, from, to: int) -> (int, int, bool) {
	blocks, found := model.block_range_between(state.schema, state.doc, from, to)
	return blocks.start, blocks.end, found
}

expect_lift_target :: proc(t: ^testing.T, state: state.State, start, end: int, expected: Maybe(int)) {
	from, to, found := range_at(state, start, end)
	if !testing.expect(t, found, "expected a block range before calling lift_target") {
		return
	}
	depth, liftable := tx.lift_target(state.schema, state.doc, from, to)
	want_depth, want_target := expected.(int)
	if testing.expect_value(t, liftable, want_target) && liftable {
		testing.expect_value(t, depth, want_depth)
	}
}

// The pinned yes/no helpers test a depth's truthiness; a target at depth 0 is falsy.
expect_nonzero_lift_target :: proc(t: ^testing.T, state: state.State, pos: int, want: bool) {
	from, to, found := range_at(state, pos, pos)
	if !found {
		testing.expect_value(t, false, want)
		return
	}
	depth, liftable := tx.lift_target(state.schema, state.doc, from, to)
	testing.expect_value(t, liftable && depth != 0, want)
}

expect_wrapping :: proc(t: ^testing.T, state: state.State, start, end: int, name: string, want: bool) {
	from, to, found := range_at(state, start, end)
	if !found {
		testing.expect_value(t, false, want)
		return
	}
	_, fits := tx.wrapping_for_range(state.schema, state.doc, from, to, name, nil)
	testing.expect_value(t, fits, want)
}
