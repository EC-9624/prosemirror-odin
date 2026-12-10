package model

import "core:slice"

allows_child :: proc(rule: Rule, child: string) -> bool {
	return slice.contains(rule.children, child)
}

is_textblock :: proc(schema: Schema, name: string) -> bool {
	return slice.contains(schema.nodes[name].children, "text")
}

// Generate only schema-required nodes. A recursive rule with no finite
// default must fail rather than recursing forever.
default_node :: proc(schema: Schema, name: string, parents: []string = nil) -> (node: Node, ok: bool) {
	rule, known := schema.nodes[name]
	if !known || .Required_Attrs in rule.flags || name == "text" || rule.expression == nil {
		return {}, false
	}
	if slice.contains(parents, name) {
		return {}, false
	}
	node = Node {
		type = name,
		leaf = .Leaf in rule.flags,
		attrs = effective_attrs(rule, nil),
	}
	path := make([]string, len(parents) + 1, context.temp_allocator)
	copy(path, parents)
	path[len(parents)] = name
	g := rule.expression^
	names: []string
	if len(g.edges) <= 64 {
		names = fill_content_mask(
			g,
			content_closure_mask(g, 1),
			nil,
			true,
			schema.types,
			context.temp_allocator,
		) or_return
	} else {
		names = fill_content(
			g,
			content_closure(g, {0}, context.temp_allocator),
			nil,
			true,
			schema.types,
			context.temp_allocator,
		) or_return
	}
	if len(names) > 0 {
		children := make([]Node, len(names))
		for child, i in names {
			children[i] = default_node(schema, child, path) or_return
		}
		node.content = children
	}
	return node, true
}

// Validate the immediate children only. A proposed wrapper may still be
// empty while checking how its type fits in the enclosing node.
content_fits :: proc(schema: Schema, name: string, nodes: []Node) -> bool {
	rule, known := schema.nodes[name]
	if !known || rule.expression == nil {
		return false
	}
	g := rule.expression^
	if len(g.edges) <= 64 {
		cur := content_closure_mask(g, 1)
		for n in nodes {
			if .No_Marks in rule.flags && len(n.marks) != 0 {
				return false
			}
			cur = match_child_mask(g, cur, n.type)
			if cur == 0 {
				return false
			}
		}
		return g.end >= 0 && g.end < len(g.edges) && (cur & (u64(1) << uint(g.end))) != 0
	}
	cur := content_closure(g, {0}, context.temp_allocator)
	for n in nodes {
		if .No_Marks in rule.flags && len(n.marks) != 0 {
			return false
		}
		cur = match_child(g, cur, n.type, context.temp_allocator)
		if len(cur) == 0 {
			return false
		}
	}
	return slice.contains(cur, g.end)
}

@(private)
content_fits_tree :: proc(schema: Schema, name: string, nodes: []^Tree_Node) -> bool {
	rule, known := schema.nodes[name]
	if !known || rule.expression == nil {
		return false
	}
	g := rule.expression^
	if len(g.edges) <= 64 {
		cur := content_closure_mask(g, 1)
		for n in nodes {
			if .No_Marks in rule.flags && len(n.value.marks) != 0 {
				return false
			}
			cur = match_child_mask(g, cur, n.value.type)
			if cur == 0 {
				return false
			}
		}
		return g.end >= 0 && g.end < len(g.edges) && (cur & (u64(1) << uint(g.end))) != 0
	}
	cur := content_closure(g, {0}, context.temp_allocator)
	for n in nodes {
		if .No_Marks in rule.flags && len(n.value.marks) != 0 {
			return false
		}
		cur = match_child(g, cur, n.value.type, context.temp_allocator)
		if len(cur) == 0 {
			return false
		}
	}
	return slice.contains(cur, g.end)
}

can_replace_children :: proc(schema: Schema, node: Node, first, last: int, insert: []Node = nil) -> bool {
	if first < 0 || last < first || last > len(node.content) {
		return false
	}
	rule, known := schema.nodes[node.type]
	if !known || rule.expression == nil {
		return false
	}
	g := rule.expression^
	segments := [3][]Node{node.content[:first], insert, node.content[last:]}
	if len(g.edges) <= 64 {
		cur := content_closure_mask(g, 1)
		for seg in segments {
			for n in seg {
				if .No_Marks in rule.flags && len(n.marks) != 0 {
					return false
				}
				cur = match_child_mask(g, cur, n.type)
				if cur == 0 {
					return false
				}
			}
		}
		return g.end >= 0 && g.end < len(g.edges) && (cur & (u64(1) << uint(g.end))) != 0
	}
	cur := content_closure(g, {0}, context.temp_allocator)
	for seg in segments {
		for n in seg {
			if .No_Marks in rule.flags && len(n.marks) != 0 {
				return false
			}
			cur = match_child(g, cur, n.type, context.temp_allocator)
			if len(cur) == 0 {
				return false
			}
		}
	}
	return slice.contains(cur, g.end)
}

inline_node :: proc(schema: Schema, name: string) -> bool {
	return name == "text" || .Inline in schema.nodes[name].flags
}

// Match the children following a prefix by tracking NFA expression states.
Fit_Parent :: struct {
	name: string,
	states: []int,
}

parent_after :: proc(
	schema: Schema,
	name: string,
	children: []Node,
	allocator := context.allocator,
) -> Fit_Parent {
	p := Fit_Parent {
		name = name,
	}
	rule, known := schema.nodes[name]
	if !known || rule.expression == nil {
		return p
	}
	g := rule.expression^
	if len(g.edges) <= 64 {
		mask := content_closure_mask(g, 1)
		for n in children {
			mask = match_child_mask(g, mask, n.type)
			if mask == 0 {
				return p
			}
		}
		p.states = mask_to_states(mask, allocator)
		return p
	}
	states := content_closure(g, {0}, context.temp_allocator)
	for n in children {
		states = match_child(g, states, n.type, context.temp_allocator)
		if len(states) == 0 {
			return p
		}
	}
	p.states = slice.clone(states, allocator)
	return p
}

advance :: proc(
	schema: Schema,
	p: ^Fit_Parent,
	name: string,
	allocator := context.allocator,
) -> bool {
	rule, known := schema.nodes[p.name]
	if !known || rule.expression == nil {
		return false
	}
	next := match_child(rule.expression^, p.states, name, allocator)
	if len(next) == 0 {
		return false
	}
	p.states = next
	return true
}

accepts_next :: proc(schema: Schema, p: Fit_Parent, name: string) -> bool {
	rule, known := schema.nodes[p.name]
	if !known || rule.expression == nil {
		return false
	}
	g := rule.expression^
	if len(g.edges) <= 64 {
		return match_child_mask(g, states_to_mask(p.states), name) != 0
	}
	next := p
	return advance(schema, &next, name, context.temp_allocator)
}

compatible :: proc(schema: Schema, a, b: string) -> bool {
	if a == b {
		return true
	}
	rule_a, ok_a := schema.nodes[a]
	rule_b, ok_b := schema.nodes[b]
	if !ok_a || !ok_b || rule_a.expression == nil || rule_b.expression == nil {
		return false
	}
	if len(rule_a.expression.edges) <= 64 && len(rule_b.expression.edges) <= 64 {
		left := content_closure_mask(rule_a.expression^, 1)
		right := content_closure_mask(rule_b.expression^, 1)
		for child in rule_a.children {
			if match_child_mask(rule_a.expression^, left, child) != 0 &&
			   match_child_mask(rule_b.expression^, right, child) != 0 {
				return true
			}
		}
		return false
	}
	left := parent_after(schema, a, nil, context.temp_allocator)
	right := parent_after(schema, b, nil, context.temp_allocator)
	for child in rule_a.children {
		if accepts_next(schema, left, child) && accepts_next(schema, right, child) {
			return true
		}
	}
	return false
}
