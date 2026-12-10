package transform

import "../model"
import "core:slice"

// Transform-level slice fitting, adapted from prosemirror-transform/replace.ts.
//
// Invariant for `Fitter.frontier` and `Fitter.placed`:
//
//   frontier:  [ doc(state) | blockquote(state) | paragraph(state) ]
//                 depth 0         depth 1             depth 2 (top)
//
//   placed:    [ Open(blockquote), Open(paragraph), ...emitted tokens... ]
//                 ^--- mirrors frontier[1..] ---^    (no Close tokens yet)
//
// - `frontier` is the stack of currently open ancestor content-match states,
//   from the root container (`frontier[0]`, which has no Open/Close tokens)
//   down to the active insertion parent (`frontier[len(frontier) - 1]`).
// - `placed` holds the linear token stream emitted so far. Ancestors still on
//   `frontier` have emitted their `.Open` token (for depth >= 1) and any
//   children placed inside them, but do NOT have a `.Close` token in `placed`
//   until they are popped via `close_frontier` or finalized at the end of
//   `fit_step`.
@(private = "file")
Fitter :: struct {
	schema: model.Schema,
	doc: model.Document,
	root: model.Node,
	frontier: [dynamic]model.Fit_Parent,
	placed: [dynamic]model.Token,
}

fill_before :: proc(
	schema: model.Schema,
	parent: model.Fit_Parent,
	tail: []model.Node,
	end: bool,
) -> (filler: []model.Node, ok: bool) {
	rule, known := schema.nodes[parent.name]
	if !known || rule.expression == nil {
		return nil, false
	}
	names := make([]string, len(tail), context.temp_allocator)
	for node, i in tail {
		names[i] = node.type
	}
	fill := model.fill_content(
		rule.expression^,
		parent.states,
		names,
		end,
		schema.types,
		context.temp_allocator,
	) or_return
	if len(fill) == 0 {
		return nil, true
	}
	filler = make([]model.Node, len(fill))
	for name, i in fill {
		filler[i] = model.default_node(schema, name, nil) or_return
	}
	return filler, true
}

find_wrappers :: proc(
	schema: model.Schema,
	parent: model.Fit_Parent,
	target: string,
	allocator := context.allocator,
) -> ([]string, bool) {
	Candidate :: struct {
		parent: model.Fit_Parent,
		path: []string,
	}
	queue := make([dynamic]Candidate, context.temp_allocator)
	append(&queue, Candidate{parent, nil})
	seen := make(map[string]bool, allocator = context.temp_allocator)
	for i := 0; i < len(queue); i += 1 {
		current := queue[i]
		rule := schema.nodes[current.parent.name]
		if model.accepts_next(schema, current.parent, target) {
			return slice.clone(current.path, allocator), true
		}
		for name in rule.children {
			child_rule := schema.nodes[name]
			if seen[name] ||
			   name == "text" ||
			   child_rule.flags & {.Leaf, .Required_Attrs} != {} {
				continue
			}
			next := current.parent
			if !model.advance(schema, &next, name, context.temp_allocator) {
				continue
			}
			if len(current.path) > 0 &&
			   rule.expression != nil &&
			   !slice.contains(next.states, rule.expression.end) {
				continue
			}
			path := make([]string, len(current.path) + 1, context.temp_allocator)
			copy(path, current.path)
			path[len(current.path)] = name
			append(&queue, Candidate{model.parent_after(schema, name, nil, context.temp_allocator), path})
			seen[name] = true
		}
	}
	return nil, false
}

@(private = "package")
spine_depth :: proc(schema: model.Schema, nodes: []model.Node, right: bool) -> int {
	children := nodes
	depth := 0
	for len(children) > 0 {
		node := children[len(children) - 1] if right else children[0]
		if node.type == "text" || node.leaf || .Leaf in schema.nodes[node.type].flags {
			break
		}
		depth += 1
		children = node.content
	}
	return depth
}

@(private = "file")
drop_first :: proc(content: []model.Node, depth, count: int) -> []model.Node {
	if depth == 0 {
		if count >= len(content) {
			return nil
		}
		return content[count:]
	}
	if len(content) == 0 {
		return nil
	}
	out := make([]model.Node, len(content))
	copy(out, content)
	out[0].content = drop_first(content[0].content, depth - 1, count)
	return out
}

@(private = "file")
close_start :: proc(schema: model.Schema, node: model.Node, left, right: int) -> (out_node: model.Node, ok: bool) {
	if left <= 0 {
		return node, true
	}
	copy_node := node
	children := make([]model.Node, len(node.content))
	copy(children, node.content)
	if left > 1 {
		if len(children) == 0 {
			return {}, false
		}
		inner := close_start(
			schema,
			children[0],
			left - 1,
			right - 1 if len(children) == 1 else 0,
		) or_return
		children[0] = inner
	}
	prefix := fill_before(
		schema,
		model.parent_after(schema, node.type, nil, context.temp_allocator),
		children,
		false,
	) or_return
	out := make([dynamic]model.Node, 0, len(prefix) + len(children))
	append(&out, ..prefix)
	append(&out, ..children)
	if right <= 0 {
		suffix := fill_before(
			schema,
			model.parent_after(schema, node.type, out[:], context.temp_allocator),
			nil,
			true,
		) or_return
		append(&out, ..suffix)
	}
	copy_node.content = out[:]
	return copy_node, true
}

@(private = "file")
close_frontier :: proc(fitter: ^Fitter) -> bool {
	if len(fitter.frontier) == 0 {
		return false
	}
	parent := pop(&fitter.frontier)
	fill := fill_before(fitter.schema, parent, nil, true) or_return
	if !model.flatten(fitter.schema, fill, &fitter.placed) {
		return false
	}
	append(&fitter.placed, model.Token{kind = .Close, name = parent.name})
	return true
}

@(private = "file")
open_frontier :: proc(
	fitter: ^Fitter,
	name: string,
	fill: []model.Node = nil,
	attrs: model.Attrs = nil,
) -> bool {
	if len(fitter.frontier) == 0 {
		return false
	}
	top := &fitter.frontier[len(fitter.frontier) - 1]
	if !model.advance(fitter.schema, top, name, context.temp_allocator) {
		return false
	}
	append(
		&fitter.placed,
		model.Token {
			kind = .Open,
			name = name,
			attrs = model.effective_attrs(fitter.schema.nodes[name], attrs),
		},
	)
	append(&fitter.frontier, model.parent_after(fitter.schema, name, fill, context.temp_allocator))
	return model.flatten(fitter.schema, fill, &fitter.placed)
}

@(private = "file")
Placement :: struct {
	slice_depth: int, // Open level of the incoming slice to take children from.
	depth: int, // Open level of the destination frontier to place them into.
	fragment: []model.Node,
	parent: string,
	inject: []model.Node,
	wrap: []string,
}

@(private = "file")
find_placement :: proc(fitter: ^Fitter, incoming: model.Slice) -> (Placement, bool) {
	if len(fitter.frontier) == 0 {
		return {}, false
	}
	spine := make([][]model.Node, incoming.open_start + 1, context.temp_allocator)
	spine[0] = incoming.content
	for i in 0 ..< incoming.open_start {
		if len(spine[i]) == 0 {
			return {}, false
		}
		spine[i + 1] = spine[i][0].content
	}
	limit := incoming.open_start
	right := incoming.open_end
	for depth in 0 ..< limit {
		if len(spine[depth]) == 0 {
			limit = depth
			break
		}
		if len(spine[depth]) > 1 {
			right = 0
		}
		if .Isolating in fitter.schema.nodes[spine[depth][0].type].flags && right <= depth {
			limit = depth
			break
		}
	}
	for pass in 0 ..< 2 {
		start_depth := limit if pass == 0 else incoming.open_start
		for slice_depth := start_depth; slice_depth >= 0; slice_depth -= 1 {
			nodes := spine[slice_depth]
			parent := "" if slice_depth == 0 else spine[slice_depth - 1][0].type
			for depth := len(fitter.frontier) - 1; depth >= 0; depth -= 1 {
				top := fitter.frontier[depth]
				fit := Placement {
					slice_depth = slice_depth,
					depth = depth,
					fragment = nodes,
					parent = parent,
				}
				if len(nodes) == 0 {
					if pass == 0 && parent != "" && model.compatible(fitter.schema, top.name, parent) {
						return fit, true
					}
				} else if pass == 1 {
					if wrap, ok := find_wrappers(fitter.schema, top, nodes[0].type, context.temp_allocator); ok {
						fit.wrap = wrap
						return fit, true
					}
				} else if model.accepts_next(fitter.schema, top, nodes[0].type) {
					return fit, true
				} else if inject, ok := fill_before(fitter.schema, top, nodes[:1], false); ok {
					fit.inject = inject
					return fit, true
				}
				if parent != "" && model.accepts_next(fitter.schema, top, parent) {
					break
				}
			}
		}
	}
	return {}, false
}

@(private = "file")
place_nodes :: proc(fitter: ^Fitter, unplaced: ^model.Slice, fit: Placement) -> bool {
	for len(fitter.frontier) - 1 > fit.depth {
		if !close_frontier(fitter) {
			return false
		}
	}
	for name in fit.wrap {
		if !open_frontier(fitter, name) {
			return false
		}
	}
	if len(fitter.frontier) == 0 {
		return false
	}
	current_slice := unplaced^
	top := &fitter.frontier[len(fitter.frontier) - 1]
	if !model.flatten(fitter.schema, fit.inject, &fitter.placed) {
		return false
	}
	for filler_node in fit.inject {
		model.advance(fitter.schema, top, filler_node.type, context.temp_allocator)
	}

	inner := fit.fragment
	left := current_slice.open_start - fit.slice_depth
	right :=
		model.fragment_size(fitter.schema, inner) +
		fit.slice_depth -
		(model.fragment_size(fitter.schema, current_slice.content) - current_slice.open_end)
	taken := 0
	for taken < len(inner) {
		node := inner[taken]
		if !model.accepts_next(fitter.schema, top^, node.type) {
			break
		}
		taken += 1
		if taken == 1 && left > 0 && len(node.content) == 0 {
			continue
		}
		model.advance(fitter.schema, top, node.type, context.temp_allocator)
		if .No_Marks in fitter.schema.nodes[top.name].flags {
			node.marks = nil
		}

		placed := close_start(
			fitter.schema,
			node,
			left if taken == 1 else 0,
			right if taken == len(inner) else -1,
		) or_return
		tokens := make([dynamic]model.Token, context.temp_allocator)
		if !model.flatten(fitter.schema, {placed}, &tokens) {
			return false
		}

		open := max(right, 0) if taken == len(inner) else 0
		if open > len(tokens) {
			return false
		}
		append(&fitter.placed, ..tokens[:len(tokens) - open])
		for _ in 0 ..< open {
			append(
				&fitter.frontier,
				model.parent_after(fitter.schema, placed.type, placed.content, context.temp_allocator),
			)
			if len(placed.content) > 0 {
				placed = placed.content[len(placed.content) - 1]
			}
		}
	}

	if taken != len(inner) {
		unplaced^ = {
			drop_first(current_slice.content, fit.slice_depth, taken),
			fit.slice_depth,
			current_slice.open_end,
		}
		return taken > 0
	}
	if right < 0 && len(fitter.frontier) > 1 && fit.parent == fitter.frontier[len(fitter.frontier) - 1].name {
		if !close_frontier(fitter) {
			return false
		}
	}
	if fit.slice_depth == 0 {
		unplaced^ = {}
		return true
	}
	next_depth := fit.slice_depth - 1
	unplaced^ = {
		drop_first(current_slice.content, next_depth, 1),
		next_depth,
		current_slice.open_end if right < 0 else next_depth,
	}
	return true
}

@(private = "file")
after_fits :: proc(
	fitter: ^Fitter,
	resolved: model.Resolved_Pos,
	depth: int,
	open: bool,
	frontier_depth: Maybe(int) = nil,
) -> ([]model.Node, bool) {
	target_frontier_depth := frontier_depth.? or_else depth
	if target_frontier_depth < 0 ||
	   target_frontier_depth >= len(fitter.frontier) ||
	   depth < 0 ||
	   depth >= len(resolved.path) {
		return nil, false
	}
	node := model.node_at_depth(fitter.root, resolved, depth)
	index := model.index_after(resolved, depth) if open else resolved.path[depth].index
	top := fitter.frontier[target_frontier_depth]
	if index == len(node.content) && !model.compatible(fitter.schema, top.name, node.type) {
		return nil, false
	}
	if .No_Marks in fitter.schema.nodes[top.name].flags {
		for child in node.content[index:] {
			if len(child.marks) > 0 {
				return nil, false
			}
		}
	}
	return fill_before(fitter.schema, top, node.content[index:], true)
}

@(private = "file")
Close_Level :: struct {
	depth: int,
	fit: []model.Node,
	target: model.Resolved_Pos,
}

@(private = "file")
find_close :: proc(fitter: ^Fitter, resolved: model.Resolved_Pos) -> (Close_Level, bool) {
	max_depth := len(resolved.path) - 1
	scan: for depth := min(len(fitter.frontier) - 1, max_depth); depth >= 0; depth -= 1 {
		drop := depth < max_depth && resolved.path[depth + 1].end == resolved.pos + max_depth - depth - 1
		fill, ok := after_fits(fitter, resolved, depth, drop)
		if !ok {
			continue
		}
		for outer := depth - 1; outer >= 0; outer -= 1 {
			extra, fits := after_fits(fitter, resolved, outer, true)
			if !fits || len(extra) != 0 {
				continue scan
			}
		}
		target := resolved
		if drop {
			target, _ = model.resolve_content(
				fitter.doc,
				resolved.path[depth + 1].end + 1,
				fitter.root.type,
				context.temp_allocator,
			)
		}
		return {depth, fill, target}, true
	}
	return {}, false
}

// Each iteration places children, opens one more wrapper to expose its
// children, or discards a child that cannot fit. Stop when only open edges remain.
@(private = "file")
place_slice :: proc(fitter: ^Fitter, incoming: model.Slice) -> bool {
	unplaced := incoming
	for {
		size := model.fragment_size(fitter.schema, unplaced.content)
		remaining := size - unplaced.open_start - unplaced.open_end
		if remaining <= 0 {
			return true
		}
		if placement, ok := find_placement(fitter, unplaced); ok {
			if !place_nodes(fitter, &unplaced, placement) {
				return false
			}
			continue
		}

		if spine_depth(fitter.schema, unplaced.content, false) > unplaced.open_start {
			if remaining > 1 && spine_depth(fitter.schema, unplaced.content, true) > unplaced.open_end {
				unplaced.open_end += 1
			}
			unplaced.open_start += 1
			continue
		}

		inner := unplaced.content
		for _ in 0 ..< unplaced.open_start {
			if len(inner) == 0 {
				return true
			}
			inner = inner[0].content
		}
		if len(inner) <= 1 && unplaced.open_start > 0 {
			if size - unplaced.open_start <= unplaced.open_start + model.fragment_size(fitter.schema, inner) {
				unplaced.open_end = unplaced.open_start - 1
			}
			unplaced.open_start -= 1
		}
		unplaced.content = drop_first(unplaced.content, unplaced.open_start, 1)
	}
}

// If the trailing inline content fits at the current frontier top but its
// enclosing textblock cannot close there, move that trailing inline content
// into the gap of a Replace_Around_Step and close after the emptied block(s).
@(private = "file")
try_move_tail :: proc(
	fitter: ^Fitter,
	to_pos: model.Resolved_Pos,
	current_close: Close_Level,
	has_close: bool,
) -> (close: Close_Level, ok: bool, move_pos: Maybe(int)) {
	to_depth := len(to_pos.path) - 1
	to_parent := to_pos.path[to_depth]
	top := fitter.frontier[len(fitter.frontier) - 1]
	if to_depth > 0 &&
	   model.is_textblock(fitter.schema, top.name) &&
	   model.is_textblock(fitter.schema, to_parent.type) &&
	   !(to_depth == len(fitter.frontier) - 1 && has_close && current_close.depth == to_depth) {
		if _, fits := after_fits(fitter, to_pos, to_depth, false, len(fitter.frontier) - 1); fits {
			target_pos := to_parent.end + 1
			for depth := to_depth - 1; depth > 0 && target_pos == to_pos.path[depth].end; depth -= 1 {
				target_pos += 1
			}
			resolved, _ := model.resolve_content(
				fitter.doc,
				target_pos,
				fitter.root.type,
				context.temp_allocator,
			)
			next_close, next_ok := find_close(fitter, resolved)
			return next_close, next_ok, target_pos
		}
	}
	return current_close, has_close, nil
}

fit_step :: proc(
	schema: model.Schema,
	doc: model.Document,
	root: model.Node,
	from_pos, to_pos: model.Resolved_Pos,
	incoming: model.Slice,
) -> (Step, bool) {
	if len(from_pos.path) == 0 || len(to_pos.path) == 0 {
		return nil, false
	}
	fitter := Fitter {
		schema = schema,
		doc = doc,
		root = root,
		frontier = make([dynamic]model.Fit_Parent, 0, len(from_pos.path), context.temp_allocator),
		placed = make([dynamic]model.Token, context.temp_allocator),
	}

	// Seed each open parent with the children to the left of the requested cut.
	for frame, depth in from_pos.path {
		parent := model.node_at_depth(root, from_pos, depth)
		prefix := parent.content[:model.index_after(from_pos, depth)]
		append(&fitter.frontier, model.parent_after(schema, frame.type, prefix, context.temp_allocator))
		if depth > 0 {
			append(&fitter.placed, model.token_at(doc, frame.start - 1))
		}
	}
	if !place_slice(&fitter, incoming) || len(fitter.frontier) == 0 {
		return nil, false
	}

	open_start := len(from_pos.path) - 1
	to_depth := len(to_pos.path) - 1
	placed_size := len(fitter.placed) - open_start
	to_parent := to_pos.path[to_depth]
	initial_close, has_close := find_close(&fitter, to_pos)
	close, ok, move := try_move_tail(&fitter, to_pos, initial_close, has_close)

	// No depth can close against the existing tail. Transform.replace leaves
	// the document alone in this case, just as when it drops the whole slice.
	if !ok {
		return nil, true
	}

	for len(fitter.frontier) - 1 > close.depth {
		if !close_frontier(&fitter) {
			return nil, false
		}
	}
	if !model.flatten(schema, close.fit, &fitter.placed) {
		return nil, false
	}
	for filler_node in close.fit {
		model.advance(schema, &fitter.frontier[close.depth], filler_node.type, context.temp_allocator)
	}

	target := close.target
	for depth in close.depth + 1 ..< len(target.path) {
		node := model.node_at_depth(root, target, depth)
		fill, fits := fill_before(
			schema,
			model.parent_after(schema, node.type, nil, context.temp_allocator),
			node.content[target.path[depth].index:],
			true,
		)
		if !fits || !open_frontier(&fitter, node.type, fill, node.attrs) {
			return nil, false
		}
	}

	open_end := len(target.path) - 1
	for depth := len(fitter.frontier) - 1; depth > 0; depth -= 1 {
		append(&fitter.placed, model.Token{kind = .Close, name = fitter.frontier[depth].name})
	}

	index := 0
	content := model.read_children(schema, fitter.placed[:], &index)
	// A wrapper open on both sides carries no new structure of its own.
	for open_start > 0 && open_end > 0 && len(content) == 1 {
		content = content[0].content
		open_start -= 1
		open_end -= 1
	}

	result_slice := model.Slice {
		content = content,
		open_start = open_start,
		open_end = open_end,
	}
	if target_pos, is_around := move.?; is_around {
		return Replace_Around_Step {
			from = from_pos.pos,
			to = target_pos,
			gap_from = to_pos.pos,
			gap_to = to_parent.end,
			insert = placed_size,
			slice = result_slice,
		}, true
	}
	if from_pos.pos == to_pos.pos && model.fragment_size(schema, content) == open_start + open_end {
		return nil, true // upstream replaceStep returns null for a no-op
	}
	return Replace_Step {
		from = from_pos.pos,
		to = target.pos,
		slice = result_slice,
	}, true
}
