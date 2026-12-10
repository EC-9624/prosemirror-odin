package commands

import "../model"
import editor "../state"
import "../transform"
import "core:slice"

auto_join :: proc(tr: ^editor.Transaction, names: []string) {
	ranges := make([dynamic][2]int, context.temp_allocator)
	for m in tr.maps {
		for &r in ranges {
			r = {transform.map_pos(m, r[0]), transform.map_pos(m, r[1])}
		}
		offset := 0
		for r in m.ranges {
			start := r.start + offset
			append(&ranges, [2]int{start, start + r.new_size})
			offset += r.new_size - r.old_size
		}
	}

	doc := tr.current.doc
	root := model.to_node(tr.current.schema, doc)
	points := make([dynamic]int, context.temp_allocator)
	for r in ranges {
		p, ok := model.resolve(doc, r[0], context.temp_allocator)
		if !ok || len(p.path) == 0 {
			continue
		}
		d := len(p.path) - 1
		for d > 0 && r[1] > p.path[d].end {
			d -= 1
		}
		parent := model.node_at_depth(root, p, d)
		i := model.index_after(p, d)
		pos := p.path[d].start + model.fragment_size(parent.content[:i])
		for i < len(parent.content) && pos <= r[1] {
			n := parent.content[i]
			if i > 0 &&
			   parent.content[i - 1].type == n.type &&
			   slice.contains(names, n.type) &&
			   !slice.contains(points[:], pos) {
				append(&points, pos)
			}
			pos += model.node_size(n)
			i += 1
		}
	}

	slice.sort(points[:])
	for i := len(points) - 1; i >= 0; i -= 1 {
		editor.join_boundary(tr, points[i])
	}
}

// Find a sibling boundary, climbing out of first/last-child wrappers just
// as findCutBefore/After do when no browser view supplies bidi information.
@(private = "package")
edge_cut :: proc(state: editor.State, dir: int) -> (pos: int, at_edge: bool) {
	sel, is_text := state.selection.(editor.Text_Selection)
	if !is_text || sel.anchor != sel.head {
		return -1, false
	}
	p, ok := model.resolve(state.doc, sel.head, context.temp_allocator)
	if !ok || len(p.path) < 2 {
		return -1, false
	}
	block := p.path[len(p.path) - 1]
	if p.pos != (block.start if dir < 0 else block.end) {
		return -1, false
	}
	for d := len(p.path) - 1; d > 0; d -= 1 {
		child, parent := p.path[d], p.path[d - 1]
		if dir < 0 && child.start - 1 > parent.start {
			return child.start - 1, true
		}
		if dir > 0 && child.end + 1 < parent.end {
			return child.end + 1, true
		}
	}
	return -1, true
}

@(private = "file")
temp_wrap :: proc(name: string, attrs: model.Attrs, children: []model.Node) -> []model.Node {
	out := make([]model.Node, 1, context.temp_allocator)
	out[0] = {
		type = name,
		attrs = attrs,
		content = children,
	}
	return out
}

@(private = "file")
join_compatible_siblings :: proc(
	tr: ^editor.Transaction,
	parent: model.Node,
	index, cut: int,
	can_delete: bool,
) -> (handled: bool, ok: bool) {
	state := tr.current
	before, after := parent.content[index - 1], parent.content[index]
	if !model.compatible(state.schema, before.type, after.type) {
		return false, false
	}
	if len(before.content) == 0 && transform.can_remove(state.schema, parent, index - 1, index) {
		return true, editor.add_step(tr, transform.Replace_Step{from = cut - 2, to = cut})
	}
	if can_delete && editor.join_boundary(tr, cut) {
		return true, true
	}
	return false, false
}

@(private = "file")
wrap_into_previous_sibling :: proc(
	tr: ^editor.Transaction,
	before, after: model.Node,
	cut, end: int,
) -> bool {
	state := tr.current
	wrappers, ok := transform.find_wrappers(
		state.schema,
		model.parent_after(state.schema, before.type, before.content, context.temp_allocator),
		after.type,
		context.temp_allocator,
	)
	if !ok {
		return false
	}

	wrap: []model.Node
	for i := len(wrappers) - 1; i >= 0; i -= 1 {
		wrap = temp_wrap(wrappers[i], nil, wrap)
	}
	wrap = temp_wrap(before.type, before.attrs, wrap)
	step := transform.Replace_Around_Step {
		from = cut - 1,
		to = end,
		gap_from = cut,
		gap_to = end,
		slice = {content = wrap, open_start = 1},
		insert = len(wrappers),
		structure = true,
	}
	if !editor.add_step(tr, step) {
		return false
	}
	join := end + 2 * len(wrappers)
	if join < model.document_size(tr.current.doc) {
		tok := model.token_at(tr.current.doc, join)
		if tok.kind == .Open && tok.name == before.type {
			editor.join_boundary(tr, join)
		}
	}
	return true
}

@(private = "file")
join_nested_textblocks :: proc(
	tr: ^editor.Transaction,
	before, after: model.Node,
	cut, end: int,
) -> bool {
	state := tr.current
	right := after
	right_depth := 1
	for !model.is_textblock(state.schema, right.type) {
		if len(right.content) != 1 {
			return false
		}
		right = right.content[0]
		right_depth += 1
	}

	left := before
	path := make([dynamic]model.Node, context.temp_allocator)
	for {
		append(&path, left)
		if model.is_textblock(state.schema, left.type) {
			break
		}
		if len(left.content) == 0 {
			return false
		}
		left = left.content[len(left.content) - 1]
	}
	if !model.can_replace_children(state.schema, left, len(left.content), len(left.content), right.content) {
		return false
	}

	wrap: []model.Node
	for i := len(path) - 1; i >= 0; i -= 1 {
		wrap = temp_wrap(path[i].type, path[i].attrs, wrap)
	}
	return editor.add_step(
		tr,
		transform.Replace_Around_Step {
			from = cut - len(path),
			to = end,
			gap_from = cut + right_depth,
			gap_to = end - right_depth,
			slice = {content = wrap, open_start = len(path)},
			structure = true,
		},
	)
}

@(private = "file")
delete_barrier :: proc(tr: ^editor.Transaction, cut: int) -> bool {
	state := tr.current
	root := model.to_node(state.schema, state.doc)
	p := model.resolve(state.doc, cut, context.temp_allocator) or_return
	if len(p.path) == 0 {
		return false
	}
	depth := len(p.path) - 1
	parent := model.node_at_depth(root, p, depth)
	index := p.path[depth].index
	if index <= 0 || index >= len(parent.content) {
		return false
	}

	before, after := parent.content[index - 1], parent.content[index]
	end := model.after_node(state.doc, cut)
	can_delete := transform.can_remove(state.schema, parent, index, index + 1)

	if handled, ok := join_compatible_siblings(tr, parent, index, cut, can_delete); handled {
		return ok
	}
	if can_delete && wrap_into_previous_sibling(tr, before, after, cut, end) {
		return true
	}

	pos, found := editor.near_text(state, cut, 1)
	if !found || pos <= cut {
		return false
	}
	next := model.resolve(state.doc, pos, context.temp_allocator) or_return
	if len(next.path) == 0 {
		return false
	}
	block := next.path[len(next.path) - 1]
	if editor.lift_range(tr, block.start - 1, block.end + 1, depth) {
		return true
	}
	return can_delete && join_nested_textblocks(tr, before, after, cut, end)
}

create_paragraph_near :: proc(tr: ^editor.Transaction) -> bool {
	state := tr.current
	node_sel, is_node := state.selection.(editor.Node_Selection)
	if !is_node {
		return false
	}
	a := model.resolve(state.doc, node_sel.pos, context.temp_allocator) or_return
	b := model.resolve(state.doc, node_sel.end, context.temp_allocator) or_return
	if len(b.path) == 0 {
		return false
	}
	d := len(b.path) - 1
	parent := model.node_at_depth(model.to_node(state.schema, state.doc), b, d)
	if model.is_textblock(state.schema, parent.type) {
		return false
	}
	name := transform.default_block(state.schema, parent, model.index_after(b, d))
	if name == "" {
		return false
	}
	pos := b.pos
	if a.parent_offset == 0 && b.path[d].index < len(parent.content) {
		pos = a.pos
	}
	node, ok := model.default_node(state.schema, name, nil)
	return(
		ok &&
		editor.add_step(tr, transform.Replace_Step{from = pos, to = pos, slice = {content = {node}}}) &&
		editor.set_selection(tr, {pos + 1, pos + 1}) \
	)
}

join_at_edge :: proc(tr: ^editor.Transaction, dir: int) -> bool {
	cut, at_edge := edge_cut(tr.current, dir)
	if !at_edge {
		return false
	}
	if cut < 0 {
		return dir < 0 && lift_blocks(tr)
	}
	if delete_barrier(tr, cut) {
		return true
	}

	state := tr.current
	p := model.resolve(state.doc, editor.selection_head(state.selection), context.temp_allocator) or_return
	if len(p.path) == 0 {
		return false
	}

	block := p.path[len(p.path) - 1]
	cut_path, _ := model.resolve_path(state.doc, cut, context.temp_allocator)
	atom_pos := cut - 1 if dir < 0 else cut
	if atom_pos >= 0 &&
	   atom_pos < model.document_size(state.doc) &&
	   model.token_at(state.doc, atom_pos).kind == .Leaf &&
	   (dir > 0 || len(p.path) == len(cut_path) + 2) {
		return editor.add_step(tr, transform.Replace_Step{from = atom_pos, to = atom_pos + 1})
	}
	if block.start != block.end {
		return false
	}

	root := model.to_node(state.schema, state.doc)
	for d := len(p.path) - 1; d > 0; d -= 1 {
		a, a_ok := model.resolve(state.doc, p.path[d].start - 1, context.temp_allocator)
		b, b_ok := model.resolve(state.doc, p.path[d].end + 1, context.temp_allocator)
		if !a_ok || !b_ok {
			continue
		}
		step, ok := transform.fit_step(state.schema, state.doc, root, a, b, {})
		if rep, is_replace := step.(transform.Replace_Step);
		   ok &&
		   is_replace &&
		   model.fragment_size(rep.slice.content) - rep.slice.open_start - rep.slice.open_end <
			   rep.to - rep.from {
			if !editor.add_step(tr, step) {
				return false
			}
			mapped_cut := cut
			if len(tr.maps) > 0 {
				mapped_cut = transform.map_pos(tr.maps[len(tr.maps) - 1], cut, dir)
			}
			pos, found := editor.near_text(tr.current, mapped_cut, dir)
			return found && editor.set_selection(tr, {pos, pos})
		}
		if dir > 0 || len(model.node_at_depth(root, p, d - 1).content) != 1 {
			break
		}
	}
	return false
}

join_textblocks :: proc(tr: ^editor.Transaction, dir: int) -> bool {
	cut, ok := edge_cut(tr.current, dir)
	if !ok || cut < 0 {
		return false
	}
	state := tr.current
	from, to := cut - 1, cut + 1
	for from > 0 && !model.is_textblock(state.schema, model.token_at(state.doc, from).name) {
		from -= 1
	}
	for to < model.document_size(state.doc) && !model.is_textblock(state.schema, model.token_at(state.doc, to - 1).name) {
		to += 1
	}
	a := model.resolve(state.doc, from, context.temp_allocator) or_return
	b := model.resolve(state.doc, to, context.temp_allocator) or_return
	step, fits := transform.fit_step(state.schema, state.doc, model.to_node(state.schema, state.doc), a, b, {})
	if !fits || step == nil {
		return false
	}
	step_from, _, has_range := transform.step_range(step)
	if !has_range || step_from != from {
		return false
	}
	if rep, is_replace := step.(transform.Replace_Step);
	   is_replace &&
	   model.fragment_size(rep.slice.content) - rep.slice.open_start - rep.slice.open_end >= to - from {
		return false
	}
	return editor.add_step(tr, step) && editor.set_selection(tr, {from, from})
}

join_sibling :: proc(tr: ^editor.Transaction, dir: int) -> bool {
	state := tr.current
	pos := editor.selection_from(state.selection) if dir < 0 else editor.selection_to(state.selection)
	p := model.resolve(state.doc, pos, context.temp_allocator) or_return
	doc := state.doc
	node_sel, is_node := state.selection.(editor.Node_Selection)
	if is_node && model.is_textblock(state.schema, model.token_at(doc, node_sel.pos).name) {
		return false
	}
	for d := len(p.path) - 1; d >= 0; d -= 1 {
		if pos > 0 &&
		   pos < model.document_size(doc) &&
		   model.token_at(doc, pos - 1).kind == .Close &&
		   model.token_at(doc, pos).kind == .Open &&
		   !model.is_textblock(state.schema, model.token_at(doc, pos - 1).name) &&
		   editor.join_boundary(tr, pos) {
			if is_node && dir < 0 {
				left, left_ok := model.resolve_path(doc, pos - 1, context.temp_allocator)
				return left_ok && len(left) > 0 && editor.select_node(tr, left[len(left) - 1])
			}
			return true
		}
		if is_node {
			break
		}
		pos = p.path[d].start - 1 if dir < 0 else p.path[d].end + 1
	}
	return false
}

join_backward :: proc(tr: ^editor.Transaction) -> bool {
	return join_at_edge(tr, -1)
}
