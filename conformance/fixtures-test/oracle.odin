package oracle_tests

import "pm:history"
import "pm:model"
import "pm:schema_basic"
import "pm:state"
import "pm:transform"
import "../../tools/replay"
import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:testing"

Snapshot :: struct {
	doc: model.Node,
	selection: struct {
		type: string,
		anchor, head: int,
	},
	stored_marks: Maybe([]model.Mark) `json:"storedMarks"`,
}

Observed_Step :: struct {
	step, inverse: transform.Wire_Step,
	positions, deletion: [][2]int,
}

Wire_Resolved_Pos :: struct {
	pos: int,
	parent_offset: int `json:"parentOffset"`,
	text_offset: int `json:"textOffset"`,
	path: []model.Ancestor,
}

Turn :: struct {
	action: replay.Action,
	handled: bool,
	steps: []Observed_Step,
	expected: Snapshot,
}

Case :: struct {
	name: string,
	initial: Snapshot,
	turns: []Turn,
	positions: []Wire_Resolved_Pos,
}

// Compare wire values, treating an absent optional array like an empty one.
same_nodes :: proc(a, b: []model.Node) -> bool {
	if len(a) != len(b) {
		return false
	}
	for n, i in a {
		m := b[i]
		if n.type != m.type ||
		   n.text != m.text ||
		   len(n.marks) != len(m.marks) ||
		   !model.same_attrs(n.attrs, m.attrs) {
			return false
		}
		for mark, j in n.marks {
			if !model.same_mark(mark, m.marks[j]) {
				return false
			}
		}
		if !same_nodes(n.content, m.content) {
			return false
		}
	}
	return true
}

same_step :: proc(a, b: transform.Step) -> bool {
	switch sa in a {
	case transform.Replace_Step:
		sb, ok := b.(transform.Replace_Step)
		return ok && sa.from == sb.from && sa.to == sb.to && sa.structure == sb.structure &&
		       sa.slice.open_start == sb.slice.open_start && sa.slice.open_end == sb.slice.open_end &&
		       same_nodes(sa.slice.content, sb.slice.content)
	case transform.Replace_Around_Step:
		sb, ok := b.(transform.Replace_Around_Step)
		return ok && sa.from == sb.from && sa.to == sb.to &&
		       sa.gap_from == sb.gap_from && sa.gap_to == sb.gap_to && sa.insert == sb.insert &&
		       sa.structure == sb.structure &&
		       sa.slice.open_start == sb.slice.open_start && sa.slice.open_end == sb.slice.open_end &&
		       same_nodes(sa.slice.content, sb.slice.content)
	case transform.Add_Mark_Step:
		sb, ok := b.(transform.Add_Mark_Step)
		return ok && sa.from == sb.from && sa.to == sb.to && model.same_mark(sa.mark, sb.mark)
	case transform.Remove_Mark_Step:
		sb, ok := b.(transform.Remove_Mark_Step)
		return ok && sa.from == sb.from && sa.to == sb.to && model.same_mark(sa.mark, sb.mark)
	case transform.Mark_Set_Step:
		sb, ok := b.(transform.Mark_Set_Step)
		if !ok || len(sa.steps) != len(sb.steps) {
			return false
		}
		for s, i in sa.steps {
			if !same_step(s, sb.steps[i]) {
				return false
			}
		}
		return true
	case transform.Attr_Step:
		sb, ok := b.(transform.Attr_Step)
		return ok && sa.pos == sb.pos && sa.attr == sb.attr && sa.value == sb.value
	case transform.Doc_Attr_Step:
		sb, ok := b.(transform.Doc_Attr_Step)
		return ok && sa.attr == sb.attr && sa.value == sb.value
	case transform.Add_Node_Mark_Step:
		sb, ok := b.(transform.Add_Node_Mark_Step)
		return ok && sa.pos == sb.pos && model.same_mark(sa.mark, sb.mark)
	case transform.Remove_Node_Mark_Step:
		sb, ok := b.(transform.Remove_Node_Mark_Step)
		return ok && sa.pos == sb.pos && model.same_mark(sa.mark, sb.mark)
	case nil:
		return b == nil
	}
	return false
}

check_state :: proc(t: ^testing.T, cur: state.State, expected: Snapshot, label: string) {
	actual := model.to_node(cur.schema, cur.doc)
	testing.expect(t, same_nodes({actual}, {expected.doc}), label)
	actual_selection := state.wire_state(cur).selection
	testing.expect(t, actual_selection.type == expected.selection.type, label)
	if anchor, ok := actual_selection.anchor.(int); ok {
		testing.expect(t, anchor == expected.selection.anchor, label)
	}
	if head, ok := actual_selection.head.(int); ok {
		testing.expect(t, head == expected.selection.head, label)
	}
	expected_marks, has_expected := expected.stored_marks.?
	actual_stored, has_actual := cur.stored_marks.?
	testing.expect(t, has_actual == has_expected, label)
	if has_expected && has_actual {
		bits: u64
		for m in expected_marks {
			bits |= model.mark_bit(cur.schema, m.type)
		}
		testing.expect(t, actual_stored.bits == bits, label)
	}
}

@(test)
upstream_compatibility :: proc(t: ^testing.T) {
	arena: virtual.Arena
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)
	cases: []Case
	err := json.unmarshal(#load("../fixtures.json"), &cases)
	if !testing.expect_value(t, err, nil) {
		return
	}
	schema := schema_basic.schema()
	count := 0
	for fixture in cases {
		doc, valid := model.from_node(schema, fixture.initial.doc)
		if !testing.expect(t, valid, fixture.name) {
			return
		}
		for expected in fixture.positions {
			actual, resolved := model.resolve(doc, expected.pos)
			testing.expect(t, resolved)
			testing.expect_value(t, actual.parent_offset, expected.parent_offset)
			testing.expect_value(t, actual.text_offset, expected.text_offset)
			if !testing.expect_value(t, len(actual.path), len(expected.path)) {
				return
			}
			for frame, i in actual.path {
				testing.expect_value(t, frame, expected.path[i])
			}
		}
		sel := fixture.initial.selection
		cur, ok := state.create_state(schema, doc, {sel.anchor, sel.head})
		if !testing.expect(t, ok, fixture.name) {
			return
		}
		before := fixture.initial
		hist: history.History
		for turn in fixture.turns {
			action := turn.action
			label := fmt.tprintf("%s: %s", fixture.name, action.kind)
			tr, handled := replay.run(cur, &hist, action)
			testing.expect(t, handled == turn.handled, label)
			if !testing.expect(t, len(tr.steps) == len(turn.steps), label) {
				return
			}
			replayed_doc := cur.doc
			for obs, i in turn.steps {
				expected_step, step_ok := transform.step_from_wire(obs.step)
				expected_inverse, inv_ok := transform.step_from_wire(obs.inverse)
				if !testing.expect(t, step_ok && inv_ok, label) {
					return
				}
				testing.expect(t, same_step(tr.steps[i], expected_step), label)
				testing.expect(t, same_step(tr.inverses[i], expected_inverse), label)
				for pair, pos in obs.positions {
					testing.expect(t, transform.map_pos(tr.maps[i], pos, -1) == pair[0], label)
					testing.expect(t, transform.map_pos(tr.maps[i], pos, 1) == pair[1], label)
					for flags, side in obs.deletion[pos] {
						r := transform.map_result(tr.maps[i], pos, 2 * side - 1)
						actual :=
							int(r.deleted) |
							int(r.deleted_before) << 1 |
							int(r.deleted_after) << 2 |
							int(r.deleted_across) << 3
						testing.expect(t, actual == flags, label)
					}
				}
				forward, accepted := transform.apply_step(schema, replayed_doc, expected_step)
				if !testing.expect(t, accepted, label) {
					return
				}
				back, inverted := transform.apply_step(schema, forward.doc, expected_inverse)
				if !testing.expect(t, inverted, label) {
					return
				}
				testing.expect(
					t,
					same_nodes({model.to_node(schema, replayed_doc)}, {model.to_node(schema, back.doc)}),
					label,
				)
				replayed_doc = forward.doc
			}
			if handled {
				next, applied := state.apply_transaction(cur, tr)
				if !testing.expect(t, applied, label) {
					return
				}
				history.record(&hist, tr, count, !action.group)
				check_state(t, cur, before, label)
				cur = next
			}
			check_state(t, cur, turn.expected, label)
			before = turn.expected
			count += 1
		}
	}
	fmt.printf("ProseMirror oracle: %d cases, %d actions\n", len(cases), count)
}
