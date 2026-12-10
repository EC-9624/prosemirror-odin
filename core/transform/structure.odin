package transform

import "../model"
import "core:slice"

wrap_fragment :: proc(name: string, attrs: model.Attrs, children: []model.Node) -> []model.Node {
	out := make([]model.Node, 1)
	out[0] = {
		type = name,
		attrs = attrs,
		content = children,
	}
	return out
}

default_block :: proc(schema: model.Schema, node: model.Node, index: int) -> string {
	parent := model.parent_after(schema, node.type, node.content[:index], context.temp_allocator)
	for name in schema.nodes[node.type].children {
		if model.accepts_next(schema, parent, name) &&
		   !model.inline_node(schema, name) &&
		   model.is_textblock(schema, name) &&
		   !(.Required_Attrs in schema.nodes[name].flags) {
			return name
		}
	}
	return ""
}

insert_point :: proc(schema: model.Schema, doc: model.Document, pos: int, name: string) -> (point: int, ok: bool) {
	resolved := model.resolve(doc, pos, context.temp_allocator) or_return
	root := model.to_node(schema, doc)
	depth := len(resolved.path) - 1
	frame := resolved.path[depth]
	node := model.node_at_depth(root, resolved, depth)
	item := []model.Node{{type = name}}
	if model.can_replace_children(schema, node, frame.index, frame.index, item) {
		return pos, true
	}
	// Insertion can move outside the parent only at its start or end. Stop
	// climbing at the first sibling on that side: moving farther would cross it.
	directions := [2]int{-1, 1}
	for dir in directions {
		if pos != (frame.start if dir < 0 else frame.end) {
			continue
		}
		for parent_depth := depth - 1; parent_depth >= 0; parent_depth -= 1 {
			parent := model.node_at_depth(root, resolved, parent_depth)
			child_index := resolved.path[parent_depth].index + int(dir > 0)
			if model.can_replace_children(schema, parent, child_index, child_index, item) {
				child := resolved.path[parent_depth + 1]
				return child.start - 1 if dir < 0 else child.end + 1, true
			}
			if child_index != (0 if dir < 0 else len(parent.content)) {
				break
			}
		}
	}
	return 0, false
}

replace_range_with :: proc(
	schema: model.Schema,
	doc: model.Document,
	from, to: int,
	node: model.Node,
) -> (step: Step, ok: bool) {
	at := from
	if from == to && !model.inline_node(schema, node.type) {
		p := model.resolve(doc, from, context.temp_allocator) or_return
		frame := p.path[len(p.path) - 1]
		if frame.end > frame.start {
			if point, found := insert_point(schema, doc, from, node.type); found {
				at = point
			}
		}
	}
	content := make([]model.Node, 1)
	content[0] = node
	return fit_replacement(schema, doc, at, at if from == to else to, {content = content})
}

drop_point :: proc(schema: model.Schema, doc: model.Document, pos: int, s: model.Slice) -> (point: int, ok: bool) {
	p := model.resolve(doc, pos, context.temp_allocator) or_return
	if len(s.content) == 0 {
		return pos, true
	}
	root := model.to_node(schema, doc)
	content := s.content
	for _ in 0 ..< s.open_start {
		if len(content) == 0 {
			return 0, false
		}
		content = content[0].content
	}
	passes := 2 if s.open_start == 0 else 1
	for pass in 0 ..< passes {
		for d := len(p.path) - 1; d >= 0; d -= 1 {
			parent := model.node_at_depth(root, p, d)
			dir := 0
			if d + 1 < len(p.path) {
				dir = -1 if pos * 2 <= p.path[d + 1].start + p.path[d + 1].end else 1
			}
			for _ in 0 ..< 2 {
				i := p.path[d].index + int(dir > 0)
				fits := false
				if pass == 0 {
					fits = model.can_replace_children(schema, parent, i, i, content)
				} else if len(content) > 0 {
					w, wrapped := find_wrappers(
						schema,
						model.parent_after(schema, parent.type, parent.content[:i], context.temp_allocator),
						content[0].type,
						context.temp_allocator,
					)
					if wrapped && len(w) > 0 {
						fits = model.can_replace_children(schema, parent, i, i, {{type = w[0]}})
					}
				}
				if fits {
					if dir == 0 {
						return pos, true
					}
					return p.path[d + 1].start - 1 if dir < 0 else p.path[d + 1].end + 1, true
				}
				if dir == 0 {
					break
				}
				dir = -dir
			}
		}
	}
	return 0, false
}

can_split :: proc(schema: model.Schema, doc: model.Document, pos, depth: int, after: []model.Node) -> bool {
	p := model.resolve(doc, pos, context.temp_allocator) or_return
	if depth < 1 {
		return false
	}
	d := len(p.path) - 1
	base := d - depth
	if base < 0 || len(after) > depth {
		return false
	}
	root := model.to_node(schema, doc)
	for level := d; level > base; level -= 1 {
		node := model.node_at_depth(root, p, level)
		i := p.path[level].index
		if .Isolating in schema.nodes[node.type].flags {
			return false
		}
		cut := i + int(level < d)
		if !model.can_replace_children(schema, node, cut, len(node.content)) {
			return false
		}
		right := node.content[i:]
		k := level - base - 1
		if k + 1 < len(after) && after[k + 1].type != "" && len(right) > 0 {
			right = slice.clone(right, context.temp_allocator)
			right[0] = after[k + 1]
		}
		name := node.type
		if k < len(after) && after[k].type != "" {
			name = after[k].type
		}
		if !model.content_fits(schema, name, right) {
			return false
		}
	}
	i := model.index_after(p, base)
	type := p.path[base + 1].type
	if len(after) > 0 && after[0].type != "" {
		type = after[0].type
	}
	return model.can_replace_children(schema, model.node_at_depth(root, p, base), i, i, {{type = type}})
}

lift_target :: proc(schema: model.Schema, doc: model.Document, start, end: int) -> (depth: int, ok: bool) {
	a := model.resolve(doc, start, context.temp_allocator) or_return
	b := model.resolve(doc, end, context.temp_allocator) or_return
	if end < start {
		return 0, false
	}
	depth = len(a.path) - 1
	if depth >= len(b.path) || a.path[depth].start != b.path[depth].start {
		return 0, false
	}
	root := model.to_node(schema, doc)
	parent := model.node_at_depth(root, a, depth)
	items := parent.content[a.path[depth].index:b.path[depth].index]
	can_lift_into :: proc(
		schema: model.Schema,
		node: model.Node,
		first, last: int,
		items: []model.Node,
	) -> bool {
		if first <= last {
			return model.can_replace_children(schema, node, first, last, items)
		}
		// Splitting a single child in two puts one copy before items and one after.
		if last < 0 || first > len(node.content) {
			return false
		}
		children := make(
			[dynamic]model.Node,
			0,
			first + len(items) + len(node.content) - last,
			context.temp_allocator,
		)
		append(&children, ..node.content[:first])
		append(&children, ..items)
		append(&children, ..node.content[last:])
		return model.content_fits(schema, node.type, children[:])
	}
	before, after := 0, 0
	for d := depth; d >= 0; d -= 1 {
		node := model.node_at_depth(root, a, d)
		first, last := a.path[d].index + before, model.index_after(b, d) - after
		if d < depth && can_lift_into(schema, node, first, last, items) {
			return d, true
		}
		if d == 0 || .Isolating in schema.nodes[node.type].flags {
			break
		}
		if first > 0 && !model.can_replace_children(schema, node, first, len(node.content)) {
			break
		}
		if last < len(node.content) && !model.can_replace_children(schema, node, 0, last) {
			break
		}
		if first != 0 {
			before = 1
		}
		if last < len(node.content) {
			after = 1
		}
	}
	return 0, false
}

wrapping_for_range :: proc(
	schema: model.Schema,
	doc: model.Document,
	start, end: int,
	name: string,
	attrs: model.Attrs,
	allocator := context.allocator,
) -> (wrappers: []model.Node, ok: bool) {
	a := model.resolve(doc, start, context.temp_allocator) or_return
	b := model.resolve(doc, end, context.temp_allocator) or_return
	if len(a.path) != len(b.path) {
		return nil, false
	}
	d := len(a.path) - 1
	if a.path[d].start != b.path[d].start {
		return nil, false
	}
	parent := model.node_at_depth(model.to_node(schema, doc), a, d)
	first, last := a.path[d].index, b.path[d].index
	if first >= last {
		return nil, false
	}
	outside := find_wrappers(
		schema,
		model.parent_after(schema, parent.type, parent.content[:first], context.temp_allocator),
		name,
		context.temp_allocator,
	) or_return
	outer := name
	if len(outside) > 0 {
		outer = outside[0]
	}
	if !model.can_replace_children(schema, parent, first, last, {{type = outer}}) {
		return nil, false
	}
	items := parent.content[first:last]
	inside := find_wrappers(
		schema,
		model.parent_after(schema, name, nil, context.temp_allocator),
		items[0].type,
		context.temp_allocator,
	) or_return
	inner := name
	if len(inside) > 0 {
		inner = inside[len(inside) - 1]
	}
	if !model.content_fits(schema, inner, items) {
		return nil, false
	}
	out := make([dynamic]model.Node, 0, len(outside) + 1 + len(inside), allocator)
	for t in outside {
		append(&out, model.Node{type = t})
	}
	append(&out, model.Node{type = name, attrs = attrs})
	for t in inside {
		append(&out, model.Node{type = t})
	}
	return out[:], true
}
