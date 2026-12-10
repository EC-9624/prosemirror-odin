package model

import "core:unicode/utf16"

Slice :: struct {
	// Open depths count ancestor wrappers cut through at each edge.
	// Slicing from inside one paragraph to inside the next retains both
	// paragraph wrappers in content, with open_start = open_end = 1.
	content: []Node `json:"content,omitempty"`,
	open_start: int `json:"openStart,omitempty"`,
	open_end: int `json:"openEnd,omitempty"`,
}

slice_between :: proc(
	schema: Schema,
	doc: Document,
	from, to: int,
	include_parents := false,
) -> (result: Slice, ok: bool) #optional_ok {
	if doc.root == nil || from < 0 || from > to || to > document_size(doc) {
		return {}, false
	}
	if from == to {
		return {}, true
	}
	left := resolve(doc, from, context.temp_allocator) or_return
	right := resolve(doc, to, context.temp_allocator) or_return
	d := 0
	parent := doc.root
	for !include_parents &&
	    d + 1 < min(len(left.path), len(right.path)) &&
	    left.path[d + 1].start == right.path[d + 1].start {
		parent = parent.children[left.path[d].index]
		d += 1
	}
	start := left.path[d].start
	return {
		content = cut_tree(schema, parent, from - start, to - start),
		open_start = len(left.path) - 1 - d,
		open_end = len(right.path) - 1 - d,
	}, true
}

@(private = "file")
cut_tree :: proc(schema: Schema, parent: ^Tree_Node, from, to: int) -> []Node {
	out: [dynamic]Node
	for i := tree_child_index(parent, from); i < len(parent.children); i += 1 {
		start := tree_child_start(parent, i)
		if start >= to {
			break
		}
		child := parent.children[i]
		a, z := max(0, from - start), min(child.size, to - start)
		node := child.value
		if a != 0 || z != child.size {
			if child.markup.kind == .Unit {
				node = tree_text(schema, child.markup, child.units[a:z]).value
			} else {
				node.content = cut_tree(schema, child, max(0, a - 1), min(child.size - 2, z - 1))
			}
		}
		append(&out, node)
	}
	return out[:]
}

// Slice positions are relative to the supplied node's content. Its own
// wrapper is excluded even when include_parents is set.
slice_node :: proc(schema: Schema, node: Node, from, to: int, include_parents := false) -> (result: Slice, ok: bool) {
	tree := import_tree(schema, node, false) or_return
	if from < 0 || from > to || to > max(0, tree.size - 2) || (tree.markup.kind != .Open && to > 0) {
		return {}, false
	}
	if tree.markup.kind != .Open {
		return {}, true
	}
	return slice_between(schema, {root = tree}, from, to, include_parents)
}

cut_node :: proc(schema: Schema, node: Node, from, to: int) -> (out: Node, ok: bool) {
	if node.type == "text" {
		if _, valid := node_markup(schema, node); !valid {
			return {}, false
		}
		units := make([]u16, utf16_length(node.text), context.temp_allocator)
		count := utf16.encode_string(units, node.text)
		if from < 0 || from > to || to > count {
			return {}, false
		}
		units = units[:count]
		if !utf16_scalar_boundary(units, from) || !utf16_scalar_boundary(units, to) {
			return {}, false
		}
		out = node
		out.text = decode_utf16_string(units[from:to])
		return out, true
	}
	tree := import_tree(schema, node, false) or_return
	if tree.markup.kind != .Open {
		if from == 0 && to == 0 {
			return node, true
		}
		return {}, false
	}
	doc := Document {
		root = tree,
	}
	if from < 0 || from > to || to > document_size(doc) || !scalar_boundary(doc, from) || !scalar_boundary(doc, to) {
		return {}, false
	}
	sliced := slice_between(schema, doc, from, to, true) or_return
	out = node
	out.content = sliced.content
	return out, true
}
