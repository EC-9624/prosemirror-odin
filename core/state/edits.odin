package state

import "../model"
import "../transform"

// Build a step against the current snapshot, then commit it through add_step
// so selection mapping and inverse recording happen together.
replace_at :: proc(tr: ^Transaction, from, to: int, s: model.Slice) -> bool {
	schema, doc := tr.current.schema, tr.current.doc
	step, ok := transform.fit_at(schema, doc, model.to_node(schema, doc), from, to, s)
	if !ok || step == nil {
		return ok
	}
	return add_step(tr, step)
}

lift_range :: proc(tr: ^Transaction, from, to: int, min_depth := 0) -> bool {
	candidates := transform.lift_candidates(tr.current.doc, from, to, min_depth)
	for step in transform.next_lift_step(&candidates) {
		if add_step(tr, step) {
			return true
		}
	}
	return false
}

split_at :: proc(tr: ^Transaction, pos, depth: int, new_textblock := "") -> bool {
	after := make([]model.Node, depth, context.temp_allocator) if depth > 0 else nil
	if len(after) > 0 {
		after[depth - 1].type = new_textblock
	}
	return split_as(tr, pos, depth, after)
}

split_as :: proc(tr: ^Transaction, pos, depth: int, after: []model.Node) -> bool {
	step, ok := transform.split_step(tr.current.schema, tr.current.doc, pos, depth, after)
	return ok && add_step(tr, step)
}

wrap_range :: proc(tr: ^Transaction, start, end: int, wrappers: []model.Node) -> bool {
	step, ok := transform.wrap_step(tr.current.schema, start, end, wrappers)
	return ok && add_step(tr, step)
}
