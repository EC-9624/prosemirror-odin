package transform

import "../model"
import "core:slice"

// Range replacement (as opposed to raw step replay) may expand across fully
// covered ancestors. Defining nodes also influence the preferred paste context.
@(private = "file")
covered_depths :: proc(
	schema: model.Schema,
	a, b: model.Resolved_Pos,
	allocator := context.temp_allocator,
) -> [dynamic]int {
	out := make([dynamic]int, allocator)
	ad, bd := len(a.path) - 1, len(b.path) - 1
	for d := min(ad, bd); d >= 0; d -= 1 {
		left, right := a.path[d], b.path[d]
		if left.start < a.pos - (ad - d) || right.end > b.pos + (bd - d) {
			break
		}
		across :=
			d > 0 &&
			d == ad &&
			d == bd &&
			model.is_textblock(schema, left.type) &&
			model.is_textblock(schema, right.type) &&
			b.path[d - 1].start == left.start - 1
		if left.start == right.start || across {
			append(&out, d)
		}
	}
	return out
}

can_remove :: proc(schema: model.Schema, node: model.Node, first, last: int) -> bool {
	if first > last || last > len(node.content) {
		return false
	}
	return model.can_replace_children(schema, node, first, last)
}

@(private = "file")
deletion_range :: proc(
	schema: model.Schema,
	doc: model.Document,
	root: model.Node,
	left, right: model.Resolved_Pos,
) -> (int, int) {
	a, b := left, right
	ad, bd := len(a.path) - 1, len(b.path) - 1
	if a.parent_offset == 0 &&
	   b.parent_offset == 0 &&
	   a.path[ad].start != b.path[bd].start &&
	   model.is_textblock(schema, a.path[ad].type) &&
	   model.is_textblock(schema, b.path[bd].type) {
		from, to := a.pos, b.pos
		for d := ad; d > 0 && from == a.path[d].start; d -= 1 {
			from -= 1
		}
		for d := bd; d > 0 && to == b.path[d].start; d -= 1 {
			to -= 1
		}
		a, _ = model.resolve(doc, from, context.temp_allocator)
		b, _ = model.resolve(doc, to, context.temp_allocator)
		ad, bd = len(a.path) - 1, len(b.path) - 1
	}
	covered := covered_depths(schema, a, b, context.temp_allocator)
	for d, i in covered {
		last := i == len(covered) - 1
		// Keep a covered parent only if the schema permits it to be empty.
		// Compiled content expressions carry that rule in their start state.
		if (last && d == 0) || model.content_fits(schema, a.path[d].type, nil) {
			return a.path[d].start, b.path[d].end
		}
		if d > 0 &&
		   (last ||
				   can_remove(
					   schema,
					   model.node_at_depth(root, a, d - 1),
					   a.path[d - 1].index,
					   model.index_after(b, d - 1),
				   )) {
			return a.path[d].start - 1, b.path[d].end + 1
		}
	}
	for d in 1 ..= min(ad, bd) {
		if a.pos - a.path[d].start == ad - d &&
		   b.pos > a.path[d].end &&
		   b.path[d].end - b.pos != bd - d &&
		   a.path[d - 1].start == b.path[d - 1].start &&
		   can_remove(
			   schema,
			   model.node_at_depth(root, a, d - 1),
			   a.path[d - 1].index,
			   b.path[d - 1].index,
		   ) {
			return a.path[d].start - 1, b.pos
		}
	}
	return a.pos, b.pos
}

// A target identifies the parent in which to insert. Some candidates move
// only the left boundary; a fully covered ancestor can move both boundaries.
@(private = "file")
Replacement_Target :: struct {
	parent_depth: int,
	expand_end: bool,
}

@(private = "file")
replacement_targets :: proc(
	schema: model.Schema,
	left, right: model.Resolved_Pos,
) -> ([]Replacement_Target, int) {
	covered := covered_depths(schema, left, right, context.temp_allocator)
	if len(covered) > 0 && covered[len(covered) - 1] == 0 {
		pop(&covered) // Never replace the document node itself.
	}

	depth := len(left.path) - 1
	targets := make([dynamic]Replacement_Target, context.temp_allocator)
	append(&targets, Replacement_Target{parent_depth = depth})
	preferred_depth: Maybe(int)
	start_only := make([dynamic]Replacement_Target, context.temp_allocator)
	for d := depth; d > 0; d -= 1 {
		ancestor := left.path[d]
		rule := schema.nodes[ancestor.type]
		if rule.flags & {.Defining, .Defining_Context, .Isolating} != {} {
			break
		}
		if slice.contains(covered[:], d) {
			preferred_depth = d
		} else if ancestor.start == left.pos - (depth - d) {
			append(&start_only, Replacement_Target{parent_depth = d - 1})
		}
	}

	// Try start-only candidates outside-in and fully covered ones inside-out.
	preferred_index := 0
	for i := len(start_only) - 1; i >= 0; i -= 1 {
		append(&targets, start_only[i])
	}
	for d in covered {
		if pref, has_pref := preferred_depth.?; has_pref && d == pref {
			preferred_index = len(targets)
		}
		append(&targets, Replacement_Target{parent_depth = d - 1, expand_end = true})
	}
	return targets[:], preferred_index
}

// Keep a defining wrapper from the slice when it differs from the intended
// parent (for example, a pasted heading with a different level).
@(private = "file")
preferred_open_depth :: proc(schema: model.Schema, s: model.Slice, target_parent: model.Node) -> int {
	spine := make([]model.Node, s.open_start, context.temp_allocator)
	children := s.content
	for &node in spine {
		if len(children) == 0 {
			return s.open_start
		}
		node = children[0]
		children = node.content
	}
	preferred := s.open_start
	for depth := len(spine) - 1; depth >= 0; depth -= 1 {
		node := spine[depth]
		rule := schema.nodes[node.type]
		defining := rule.flags & {.Defining, .Defining_Content} != {}
		if defining &&
		   (node.type != target_parent.type || !model.same_attrs(node.attrs, target_parent.attrs)) {
			preferred = depth
		} else if defining || !model.is_textblock(schema, node.type) {
			break
		}
	}
	return preferred
}

fit_replacement :: proc(
	schema: model.Schema,
	doc: model.Document,
	from, to: int,
	s: model.Slice,
) -> (step: Step, ok: bool) {
	if !valid_replacement(schema, doc, from, to, s) {
		return nil, false
	}
	if from == to && model.fragment_size(schema, s.content) == s.open_start + s.open_end {
		return nil, true
	}

	left := model.resolve(doc, from, context.temp_allocator) or_return
	right := model.resolve(doc, to, context.temp_allocator) or_return
	depth := len(left.path) - 1
	parent := left.path[depth]
	same_parent := parent.start == right.path[len(right.path) - 1].start
	closed_slice := s.open_start == 0 && s.open_end == 0
	root := model.to_node(schema, doc)

	if same_parent && closed_slice {
		node := model.node_at_depth(root, left, depth)
		pos := parent.index
		if model.can_replace_children(schema, node, pos, right.path[depth].index, s.content) {
			return Replace_Step{from = from, to = to, slice = s}, true
		}
	}

	if len(s.content) == 0 {
		a, b := deletion_range(schema, doc, root, left, right)
		left, _ = model.resolve(doc, a, context.temp_allocator)
		right, _ = model.resolve(doc, b, context.temp_allocator)
		return fit_step(schema, doc, root, left, right, {})
	}

	targets, preferred_index := replacement_targets(schema, left, right)
	target_parent := model.node_at_depth(root, left, targets[preferred_index].parent_depth)
	open := preferred_open_depth(schema, s, target_parent)

	// Start at the preferred opening, then try successively more closed slices.
	// After the closed slice, wrap around to the original open_start.
	for _ in 0 ..= s.open_start {
		nodes := s.content
		for _ in 0 ..< open {
			if len(nodes) == 0 {
				break
			}
			nodes = nodes[0].content
		}
		for offset in 0 ..< len(targets) {
			if len(nodes) == 0 {
				break
			}
			target := targets[(preferred_index + offset) % len(targets)]
			d := target.parent_depth
			parent_node := model.node_at_depth(root, left, d)
			child_index := left.path[d].index
			if !model.can_replace_children(schema, parent_node, child_index, child_index, nodes[:1]) {
				continue
			}

			a, b := left, right
			if d != depth {
				a, _ = model.resolve(doc, left.path[d + 1].start - 1, context.temp_allocator)
			}
			if target.expand_end {
				b, _ = model.resolve(doc, right.path[d + 1].end + 1, context.temp_allocator)
			}

			content := s.content
			if open < s.open_start {
				closed, closed_ok := close_fragment(schema, content, 0, s.open_start, open)
				if !closed_ok {
					continue
				}
				content = closed
			}
			return fit_step(schema, doc, root, a, b, {content, open, s.open_end})
		}
		open = s.open_start if open == 0 else open - 1
	}

	a, b := left, right
	for i := len(targets) - 1; i >= 0; i -= 1 {
		if candidate, fitted := fit_step(schema, doc, root, a, b, s); fitted && candidate != nil {
			return candidate, true
		}
		if targets[i].expand_end {
			d := targets[i].parent_depth + 1
			a, _ = model.resolve(doc, left.path[d].start - 1, context.temp_allocator)
			b, _ = model.resolve(doc, right.path[d].end + 1, context.temp_allocator)
		}
	}
	return nil, true
}

@(private = "file")
close_fragment :: proc(
	schema: model.Schema,
	nodes: []model.Node,
	depth, old_open, new_open: int,
) -> (out: []model.Node, ok: bool) {
	if depth == old_open {
		return nodes, true
	}
	if len(nodes) == 0 {
		return nil, false
	}
	node := nodes[0]
	node.content = close_fragment(schema, node.content, depth + 1, old_open, new_open) or_return
	if depth + 1 > new_open {
		prefix := fill_before(
			schema,
			model.parent_after(schema, node.type, nil, context.temp_allocator),
			node.content,
			false,
		) or_return
		children := make([dynamic]model.Node, 0, len(prefix) + len(node.content))
		append(&children, ..prefix)
		append(&children, ..node.content)
		suffix := fill_before(
			schema,
			model.parent_after(schema, node.type, children[:], context.temp_allocator),
			nil,
			true,
		) or_return
		append(&children, ..suffix)
		node.content = children[:]
	}
	out = make([]model.Node, len(nodes))
	copy(out, nodes)
	out[0] = node
	return out, true
}
