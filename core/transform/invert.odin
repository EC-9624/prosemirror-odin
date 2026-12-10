package transform

import "../model"

@(private = "file")
emit_invert_mark :: proc(
	schema: model.Schema,
	parts: ^[dynamic]Step,
	markup: model.Token,
	start, end: int,
	mark: model.Mark,
	is_add: bool,
) {
	marks := model.token_marks(schema, markup)
	if is_add {
		added := model.add_to_set(schema.mark_rules, marks, mark, context.temp_allocator)
		if !model.same_marks(marks, added) {
			push_mark_change(parts, false, start, end, mark)
			for old in marks {
				if !model.has_mark(added, old) {
					push_mark_change(parts, true, start, end, old)
				}
			}
		}
	} else if model.has_mark(marks, mark) {
		push_mark_change(parts, true, start, end, mark)
	}
}

@(private = "file")
walk_invert_marks :: proc(
	schema: model.Schema,
	parent: ^model.Tree_Node,
	content_start, lo_bound, hi_bound: int,
	parts: ^[dynamic]Step,
	mark: model.Mark,
	is_add: bool,
) {
	children := model.tree_children(parent)
	if len(children) == 0 {
		return
	}
	first := model.tree_child_index(parent, max(0, lo_bound - content_start))
	for i := first; i < len(children); i += 1 {
		child_start := content_start + model.tree_child_start(parent, i)
		if child_start >= hi_bound {
			break
		}
		child := children[i]
		child_end := child_start + child.size
		switch child.markup.kind {
		case .Unit:
			emit_invert_mark(
				schema,
				parts,
				child.markup,
				max(child_start, lo_bound),
				min(child_end, hi_bound),
				mark,
				is_add,
			)
		case .Leaf:
			if is_markable_inline(schema, child.markup) {
				emit_invert_mark(
					schema,
					parts,
					child.markup,
					child_start,
					min(child_end, hi_bound),
					mark,
					is_add,
				)
			}
		case .Open:
			if child_start >= lo_bound && is_markable_inline(schema, child.markup) {
				emit_invert_mark(
					schema,
					parts,
					child.markup,
					child_start,
					min(child_end, hi_bound),
					mark,
					is_add,
				)
			}
			if len(model.tree_children(child)) > 0 &&
			   child_start + 1 < hi_bound &&
			   child_end - 1 > lo_bound {
				walk_invert_marks(
					schema,
					child,
					child_start + 1,
					lo_bound,
					hi_bound,
					parts,
					mark,
					is_add,
				)
			}
		case .Close:
		}
	}
}

@(private = "file")
invert_mark_range :: proc(
	schema: model.Schema,
	before: model.Document,
	from, to: int,
	mark: model.Mark,
	is_add: bool,
) -> Step {
	parts: [dynamic]Step
	root := model.tree_root(before)
	size := model.document_size(before)
	if root == nil || from > to {
		return Mark_Set_Step{}
	}
	// nodesBetween visits a text node for an empty interval strictly inside
	// it. Inverting such a step can therefore emit a zero-length mark change.
	if from == to {
		if from > 0 && from < size {
			node := root
			content_start := 0
			for node != nil {
				children := model.tree_children(node)
				idx := model.tree_child_index(node, from - content_start)
				if idx >= len(children) {
					break
				}
				child := children[idx]
				child_start := content_start + model.tree_child_start(node, idx)
				if from == child_start {
					break
				}
				if child.markup.kind == .Unit {
					emit_invert_mark(schema, &parts, child.markup, from, from, mark, is_add)
					break
				}
				if child.markup.kind != .Open {
					break
				}
				node = child
				content_start = child_start + 1
			}
		}
	} else {
		lo_bound := max(0, from)
		hi_bound := min(to, size)
		if lo_bound < hi_bound {
			walk_invert_marks(schema, root, 0, lo_bound, hi_bound, &parts, mark, is_add)
		}
	}
	if len(parts) == 1 {
		return parts[0]
	}
	return Mark_Set_Step{steps = parts[:]}
}

invert_step :: proc(
	schema: model.Schema,
	before: model.Document,
	step: Step,
	mapping: Step_Map,
) -> Step {
	switch s in step {
	case Doc_Attr_Step:
		attrs := model.document_attrs(before)
		return Doc_Attr_Step {
			attr = s.attr,
			value = model.clone_attr(attrs[s.attr]),
		}

	case Attr_Step:
		attrs := model.token_at(before, s.pos).attrs
		return Attr_Step {
			pos = s.pos,
			attr = s.attr,
			value = model.clone_attr(attrs[s.attr]),
		}

	case Add_Node_Mark_Step:
		previous := model.token_marks(schema, model.token_at(before, s.pos))
		next := model.add_to_set(schema.mark_rules, previous, s.mark, context.temp_allocator)
		if len(next) != len(previous) {
			return Remove_Node_Mark_Step{pos = s.pos, mark = s.mark}
		}
		for m in previous {
			if !model.has_mark(next, m) {
				return Add_Node_Mark_Step{pos = s.pos, mark = m}
			}
		}
		return s

	case Remove_Node_Mark_Step:
		previous := model.token_marks(schema, model.token_at(before, s.pos))
		if model.has_mark(previous, s.mark) {
			return Add_Node_Mark_Step{pos = s.pos, mark = s.mark}
		}
		return s

	case Replace_Step:
		new_size := mapping.ranges[0].new_size if len(mapping.ranges) > 0 else 0
		return Replace_Step {
			from = s.from,
			to = s.from + new_size,
			slice = model.slice_between(schema, before, s.from, s.to),
		}

	case Replace_Around_Step:
		slice := model.slice_between(schema, before, s.from, s.to)
		tokens := make([dynamic]model.Token, context.temp_allocator)
		model.flatten(schema, slice.content, &tokens)
		start := slice.open_start + s.gap_from - s.from
		gap := s.gap_to - s.gap_from
		if start >= 0 && start + gap <= len(tokens) {
			remaining := make([dynamic]model.Token, 0, len(tokens) - gap, context.temp_allocator)
			append(&remaining, ..tokens[:start])
			append(&remaining, ..tokens[start + gap:])
			index := 0
			slice.content = model.read_children(schema, remaining[:], &index)
		}
		left_size := mapping.ranges[0].new_size if len(mapping.ranges) > 0 else 0
		right_size := mapping.ranges[1].new_size if len(mapping.ranges) > 1 else 0
		return Replace_Around_Step {
			from = s.from,
			to = s.from + left_size + gap + right_size,
			gap_from = s.from + s.insert,
			gap_to = s.from + s.insert + gap,
			insert = s.gap_from - s.from,
			slice = slice,
			structure = s.structure,
		}

	case Mark_Set_Step:
		parts := make([]Step, len(s.steps))
		for part, i in s.steps {
			parts[i] = invert_step(schema, before, part, {})
		}
		return Mark_Set_Step{steps = parts}

	case Add_Mark_Step:
		return invert_mark_range(schema, before, s.from, s.to, s.mark, true)

	case Remove_Mark_Step:
		return invert_mark_range(schema, before, s.from, s.to, s.mark, false)
	}
	return nil
}
