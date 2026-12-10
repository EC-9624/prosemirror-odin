package transform

import "../model"

remove_node_mark_steps :: proc(
	schema: model.Schema,
	doc: model.Document,
	pos: int,
	mark: model.Mark,
	by_type: bool,
	allocator := context.allocator,
) -> ([]Step, bool) {
	if pos < 0 || pos >= model.document_size(doc) {
		return nil, false
	}
	steps := make([dynamic]Step, allocator)
	marks := model.token_marks(schema, model.token_at(doc, pos))
	for index := len(marks) - 1; index >= 0; index -= 1 {
		old := marks[index]
		if old.type == mark.type && (by_type || model.same_mark(old, mark)) {
			append(&steps, Remove_Node_Mark_Step{pos = pos, mark = old})
		}
	}
	return steps[:], true
}

@(private = "file")
emit_mark_for_token :: proc(
	schema: model.Schema,
	out: ^[dynamic]Step,
	last_seen: ^[dynamic]int,
	ordinal: ^int,
	parent_name: string,
	t: model.Token,
	lo, hi: int,
	mark: model.Mark,
	add, by_type: bool,
) {
	marks := model.token_marks(schema, t)
	if add {
		if model.has_mark(marks, mark) || .No_Marks in schema.nodes[parent_name].flags {
			return
		}
		push_mark_change(out, true, lo, hi, mark)
		return
	}
	ordinal^ += 1
	for old in marks {
		if mark.type != "" && (old.type != mark.type || (!by_type && !model.same_mark(old, mark))) {
			continue
		}
		merged := false
		for &s, j in out^ {
			if rm, ok := &s.(Remove_Mark_Step);
			   ok && last_seen^[j] == ordinal^ - 1 && model.same_mark(rm.mark, old) {
				rm.to, last_seen^[j], merged = hi, ordinal^, true
				break
			}
		}
		if !merged {
			append(out, Remove_Mark_Step{from = lo, to = hi, mark = old})
			append(last_seen, ordinal^)
		}
	}
}

@(private = "file")
walk_mark_steps :: proc(
	schema: model.Schema,
	parent: ^model.Tree_Node,
	content_start, lo_bound, hi_bound: int,
	out: ^[dynamic]Step,
	last_seen: ^[dynamic]int,
	ordinal: ^int,
	mark: model.Mark,
	add, by_type: bool,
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
			emit_mark_for_token(
				schema,
				out,
				last_seen,
				ordinal,
				parent.value.type,
				child.markup,
				max(child_start, lo_bound),
				min(child_end, hi_bound),
				mark,
				add,
				by_type,
			)
		case .Leaf:
			if is_markable_inline(schema, child.markup, add) {
				emit_mark_for_token(
					schema,
					out,
					last_seen,
					ordinal,
					parent.value.type,
					child.markup,
					child_start,
					min(child_end, hi_bound),
					mark,
					add,
					by_type,
				)
			}
		case .Open:
			if is_markable_inline(schema, child.markup, add) {
				emit_mark_for_token(
					schema,
					out,
					last_seen,
					ordinal,
					parent.value.type,
					child.markup,
					max(child_start, lo_bound),
					min(child_end, hi_bound),
					mark,
					add,
					by_type,
				)
			}
			if len(model.tree_children(child)) > 0 &&
			   child_start + 1 < hi_bound &&
			   child_end - 1 > lo_bound {
				walk_mark_steps(
					schema,
					child,
					child_start + 1,
					lo_bound,
					hi_bound,
					out,
					last_seen,
					ordinal,
					mark,
					add,
					by_type,
				)
			}
		case .Close:
		}
	}
}

// Emit mark changes in document order. A removal spanning a block boundary
// stays one step when consecutive inline nodes carry the same mark.
mark_steps :: proc(
	schema: model.Schema,
	doc: model.Document,
	from, to: int,
	mark: model.Mark,
	add, by_type: bool,
	allocator := context.allocator,
) -> []Step {
	root := model.tree_root(doc)
	if root == nil || from > to {
		return nil
	}
	size := model.document_size(doc)
	if from == to && (from <= 0 || from >= size) {
		return nil
	}
	lo_bound := max(0, from)
	hi_bound := min(to, size)
	if from < to && lo_bound >= hi_bound {
		return nil
	}
	out := make([dynamic]Step, allocator)
	last_seen := make([dynamic]int, context.temp_allocator)
	ordinal := 0

	if lo_bound == hi_bound {
		node := root
		content_start := 0
		for node != nil {
			children := model.tree_children(node)
			idx := model.tree_child_index(node, lo_bound - content_start)
			if idx >= len(children) {
				break
			}
			child := children[idx]
			child_start := content_start + model.tree_child_start(node, idx)
			if lo_bound == child_start {
				break
			}
			switch child.markup.kind {
			case .Unit:
				emit_mark_for_token(
					schema,
					&out,
					&last_seen,
					&ordinal,
					node.value.type,
					child.markup,
					lo_bound,
					lo_bound,
					mark,
					add,
					by_type,
				)
				return out[:]
			case .Open:
				if is_markable_inline(schema, child.markup, add) {
					emit_mark_for_token(
						schema,
						&out,
						&last_seen,
						&ordinal,
						node.value.type,
						child.markup,
						lo_bound,
						lo_bound,
						mark,
						add,
						by_type,
					)
				}
				node = child
				content_start = child_start + 1
			case .Leaf, .Close:
				return out[:]
			}
		}
		return out[:]
	}

	walk_mark_steps(
		schema,
		root,
		0,
		lo_bound,
		hi_bound,
		&out,
		&last_seen,
		&ordinal,
		mark,
		add,
		by_type,
	)
	return out[:]
}

@(private = "package")
push_mark_change :: proc(parts: ^[dynamic]Step, is_add: bool, from, to: int, mark: model.Mark) {
	if len(parts^) > 0 {
		last := &parts^[len(parts^) - 1]
		if is_add {
			if prev, ok := &last.(Add_Mark_Step); ok && prev.to == from && model.same_mark(prev.mark, mark) {
				prev.to = to
				return
			}
		} else {
			if prev, ok := &last.(Remove_Mark_Step); ok && prev.to == from && model.same_mark(prev.mark, mark) {
				prev.to = to
				return
			}
		}
	}
	if is_add {
		append(parts, Add_Mark_Step{from = from, to = to, mark = mark})
	} else {
		append(parts, Remove_Mark_Step{from = from, to = to, mark = mark})
	}
}
