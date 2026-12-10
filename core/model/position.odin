package model

// Return the closing boundary after the subtree beginning at open.
after_node :: proc(doc: Document, open: int) -> int {
	size := document_size(doc)
	if doc.root == nil || open < 0 {
		return 0
	}
	if open >= size {
		return size
	}
	node, offset := doc.root, open
	for {
		i := tree_child_index(node, offset)
		offset -= tree_child_start(node, i)
		node = node.children[i]
		if offset == 0 && node.markup.kind == .Open {
			return open + node.size
		}
		if node.markup.kind != .Open || offset == node.size - 1 {
			return open + 1
		}
		offset -= 1
	}
}

node_at_depth :: proc(root: Node, p: Resolved_Pos, depth: int) -> Node {
	node := root
	for d in 0 ..< depth {
		node = node.content[p.path[d].index]
	}
	return node
}

index_after :: proc(p: Resolved_Pos, depth: int) -> int {
	return p.path[depth].index + int(depth < len(p.path) - 1 || p.text_offset != 0)
}

// The indices of enclosing opening tokens, outermost first.
resolve_path :: proc(doc: Document, pos: int, allocator := context.allocator) -> (opens: []int, ok: bool) {
	p := resolve(doc, pos, context.temp_allocator) or_return
	opens = make([]int, len(p.path) - 1, allocator)
	for &open, i in opens {
		open = p.path[i + 1].start - 1
	}
	return opens, true
}

Ancestor :: struct {
	type: string,
	start, end: int, // content interval, excluding the opening and closing tokens
	index: int, // index of the child containing or immediately after pos
}

Resolved_Pos :: struct {
	pos, parent_offset, text_offset: int,
	path: []Ancestor, // root through parent; depth = len(path)-1
}

resolve :: proc(doc: Document, pos: int, allocator := context.allocator) -> (Resolved_Pos, bool) {
	return resolve_content(doc, pos, "", allocator)
}

resolve_content :: proc(
	doc: Document,
	pos: int,
	root_type := "",
	allocator := context.allocator,
) -> (Resolved_Pos, bool) {
	if doc.root == nil || pos < 0 || pos > document_size(doc) {
		return {}, false
	}
	path := make([dynamic]Ancestor, allocator)
	node, start := doc.root, 0
	for {
		offset := pos - start
		i := tree_child_index(node, offset)
		name := node.value.type
		if len(path) == 0 && root_type != "" {
			name = root_type
		}
		append(&path, Ancestor{name, start, start + node.size - 2, i})
		if i == len(node.children) {
			return {pos, offset, 0, path[:]}, true
		}
		at := start + tree_child_start(node, i)
		if pos == at {
			return {pos, offset, 0, path[:]}, true
		}
		node = node.children[i]
		if node.markup.kind == .Unit {
			return {pos, offset, pos - at, path[:]}, true
		}
		start = at + 1
	}
}

// The wrapper occupies [before, after); the top node has no wrapper.
// At one level below the parent both edges denote the resolved position.
ancestor_bounds :: proc(p: Resolved_Pos, depth: int) -> (before, after: int, ok: bool) {
	d := depth if depth >= 0 else len(p.path) - 1 + depth
	if d <= 0 || d > len(p.path) {
		return 0, 0, false
	}
	if d == len(p.path) {
		return p.pos, p.pos, true
	}
	return p.path[d].start - 1, p.path[d].end + 1, true
}

Block_Range :: struct {
	start, end, depth: int,
}

// Find the innermost parent whose adjacent block children cover the two
// positions. The returned [start, end) includes those children's wrappers.
block_range_between :: proc(schema: Schema, doc: Document, a, b: int) -> (result: Block_Range, ok: bool) {
	left := resolve(doc, min(a, b), context.temp_allocator) or_return
	right := resolve(doc, max(a, b), context.temp_allocator) or_return
	depth := len(left.path) - 1
	children := schema.nodes[left.path[depth].type].children
	if a == b || (len(children) > 0 && inline_node(schema, children[0])) {
		depth -= 1
	}
	for depth >= 0 && right.pos > left.path[depth].end {
		depth -= 1
	}
	if depth < 0 {
		return {}, false
	}
	start, _, _ := ancestor_bounds(left, depth + 1)
	_, end, _ := ancestor_bounds(right, depth + 1)
	return {start, end, depth}, true
}

position_at_index :: proc(root: Node, p: Resolved_Pos, index: int, at_depth: Maybe(int) = nil) -> int {
	depth, specified := at_depth.(int)
	if !specified {
		depth = len(p.path) - 1
	} else if depth < 0 {
		depth += len(p.path) - 1
	}
	anc := p.path[depth]
	if index == 0 {
		return anc.start
	}
	if depth + 1 < len(p.path) {
		if index == anc.index {
			return p.path[depth + 1].start - 1
		}
		if index == anc.index + 1 {
			return p.path[depth + 1].end + 1
		}
	} else if index == anc.index {
		return p.pos - p.text_offset
	}
	parent := node_at_depth(root, p, depth)
	n := len(parent.content)
	if index == n {
		return anc.end
	}

	// Walk from the nearest known child boundary instead of always starting at 0.
	best_idx, best_pos := 0, anc.start
	best_dist := index
	check_anchor :: proc(target, idx, pos: int, best_idx, best_pos, best_dist: ^int) {
		dist := abs(target - idx)
		if dist < best_dist^ {
			best_idx^, best_pos^, best_dist^ = idx, pos, dist
		}
	}
	check_anchor(index, n, anc.end, &best_idx, &best_pos, &best_dist)
	if depth + 1 < len(p.path) {
		check_anchor(index, anc.index, p.path[depth + 1].start - 1, &best_idx, &best_pos, &best_dist)
		check_anchor(index, anc.index + 1, p.path[depth + 1].end + 1, &best_idx, &best_pos, &best_dist)
	} else {
		check_anchor(index, anc.index, p.pos - p.text_offset, &best_idx, &best_pos, &best_dist)
	}
	if index > best_idx {
		return best_pos + fragment_size(parent.content[best_idx:index])
	}
	return best_pos - fragment_size(parent.content[index:best_idx])
}

node_beside :: proc(schema: Schema, root: Node, p: Resolved_Pos, before: bool) -> (Node, bool) {
	partial_text: Node
	node := node_beside_ref(schema, root, p, before, &partial_text)
	if node == nil {
		return {}, false
	}
	return node^, true
}

// Whole neighbors borrow their slot in root.content or a descendant's content.
// Inside a text run, the result points to the caller's partial_text instead.
node_beside_ref :: proc(
	schema: Schema,
	root: Node,
	p: Resolved_Pos,
	before: bool,
	partial_text: ^Node,
) -> ^Node {
	depth := len(p.path) - 1
	parent := node_at_depth(root, p, depth)
	index := p.path[depth].index
	if p.text_offset != 0 {
		text := parent.content[index]
		from, to := 0, p.text_offset
		if !before {
			from, to = p.text_offset, utf16_length(text.text)
		}
		part, ok := cut_node(schema, text, from, to)
		if !ok {
			return nil
		}
		partial_text^ = part
		return partial_text
	}
	if before {
		index -= 1
	}
	if index < 0 || index >= len(parent.content) {
		return nil
	}
	return &parent.content[index]
}
