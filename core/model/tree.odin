package model

import "core:slice"
import "core:strings"
import "core:unicode/utf16"

// Published nodes and all slices reachable from them are immutable. The node
// value is a borrowed schema/JSON view of the same children, not a deep copy.
Tree_Node :: struct {
	value: Node,
	markup: Token,
	children: []^Tree_Node,
	ends: []int, // cumulative child sizes, relative to the start of content
	units: []u16,
	size: int, // includes both boundaries for a non-leaf
}

@(private)
utf16_utf8_byte_length :: proc(units: []u16) -> int {
	n := 0
	for i := 0; i < len(units); i += 1 {
		u := units[i]
		if u < 0x80 {
			n += 1
		} else if u < 0x800 {
			n += 2
		} else if u >= 0xd800 &&
		   u <= 0xdbff &&
		   i + 1 < len(units) &&
		   units[i + 1] >= 0xdc00 &&
		   units[i + 1] <= 0xdfff {
			n += 4
			i += 1
		} else {
			n += 3
		}
	}
	return n
}

@(private)
decode_utf16_string :: proc(units: []u16, allocator := context.allocator) -> string {
	if len(units) == 0 {
		return ""
	}
	bytes := make([]u8, utf16_utf8_byte_length(units), allocator)
	n := utf16.decode_to_utf8(bytes, units)
	return string(bytes[:n])
}

// Import an owned, normalized tree without allocating a Token per text unit.
import_tree :: proc(schema: Schema, value: Node, check: bool) -> (result: ^Tree_Node, ok: bool) {
	bits := node_markup(schema, value) or_return
	t := Token {
		marks = bits,
	}
	if len(value.marks) > 0 {
		t.styles = make([]Mark, len(value.marks))
		for mark, i in value.marks {
			t.styles[i] = clone_mark(mark)
		}
	}

	if value.type == "text" {
		t.kind = .Unit
		count := utf16_length(value.text)
		units := make([]u16, count)
		utf16.encode_string(units, value.text)
		return new_clone(
			Tree_Node {
				value = {
					type = "text",
					text = strings.clone(value.text),
					marks = token_marks(schema, t),
				},
				markup = t,
				units = units,
				size = count,
			},
		), true
	}

	rule := schema.nodes[value.type]
	t.name = strings.clone(value.type)
	t.attrs = effective_attrs(rule, value.attrs)
	if .Leaf in rule.flags {
		t.kind = .Leaf
		return new_clone(
			Tree_Node {
				markup = t,
				size = 1,
				value = {
					type = t.name,
					attrs = t.attrs,
					marks = token_marks(schema, t),
					leaf = true,
				},
			},
		), true
	}

	t.kind = .Open
	b := Tree_Builder {
		schema = schema,
		stack = make([dynamic]Tree_Frame, 0, 8, context.temp_allocator),
		check = check,
	}
	append(&b.stack, Tree_Frame{markup = t})
	for child in value.content {
		n := import_tree(schema, child, check) or_return
		tree_append(&b, n)
	}
	return tree_close(&b, t.name)
}

tree_text :: proc(schema: Schema, markup: Token, units: []u16) -> ^Tree_Node {
	return new_clone(
		Tree_Node {
			value = {
				type = "text",
				text = decode_utf16_string(units),
				marks = token_marks(schema, markup),
			},
			markup = markup,
			units = units,
			size = len(units),
		},
	)
}

tree_container :: proc(schema: Schema, markup: Token, children: []^Tree_Node) -> ^Tree_Node {
	values := make([]Node, len(children))
	ends := make([]int, len(children))
	size := 0
	for child, i in children {
		size += child.size
		ends[i], values[i] = size, child.value
	}
	return new_clone(
		Tree_Node {
			value = {
				type = markup.name,
				attrs = markup.attrs,
				marks = token_marks(schema, markup),
				content = values,
			},
			markup = markup,
			children = children,
			ends = ends,
			size = size + 2,
		},
	)
}

document_size :: proc(doc: Document) -> int {
	if doc.root == nil {
		return 0
	}
	return max(0, doc.root.size - 2)
}

tree_root :: proc(doc: Document) -> ^Tree_Node {
	return doc.root
}

tree_children :: proc(node: ^Tree_Node) -> []^Tree_Node {
	if node == nil {
		return nil
	}
	return node.children
}

tree_text_units :: proc(node: ^Tree_Node) -> []u16 {
	if node == nil {
		return nil
	}
	return node.units
}

tree_child_index :: proc(node: ^Tree_Node, offset: int) -> int {
	lo, hi := 0, len(node.ends)
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if node.ends[mid] <= offset {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

tree_child_start :: proc(node: ^Tree_Node, i: int) -> int {
	return 0 if i == 0 else node.ends[i - 1]
}

// Copy a subtree into the current allocator without revalidating content rules.
clone_tree_node :: proc(schema: Schema, node: ^Tree_Node) -> (^Tree_Node, bool) {
	if node == nil {
		return nil, false
	}
	return import_tree(schema, node.value, false)
}

// Re-import a document into the current allocator under schema, optionally
// preserving its validated state for arena compaction.
clone_document :: proc(schema: Schema, doc: Document, validated := false) -> (out: Document, ok: bool) {
	if doc.root == nil {
		return {}, false
	}
	root := import_tree(schema, doc.root.value, false) or_return
	out = Document {
		root = root,
	}
	if validated && schema.id != 0 {
		out.validated_schema = schema.id
	}
	return out, true
}

// Rebuild the document root with a new top-level children slice (e.g. during
// generational compaction), cloning root attributes into the current allocator.
rebuild_root_with_children :: proc(
	schema: Schema,
	doc: Document,
	children: []^Tree_Node,
	validated := false,
) -> Document {
	name := doc.root.value.type if doc.root != nil else schema_top_node(schema)
	attrs := clone_attrs(document_attrs(doc))
	root := tree_container(schema, {kind = .Open, name = strings.clone(name), attrs = attrs}, children)
	out := Document {
		root = root,
	}
	if validated && schema.id != 0 {
		out.validated_schema = schema.id
	}
	return out
}

// Return the Tree_Node whose opening boundary (or leaf) sits at pos.
tree_node_at :: proc(doc: Document, pos: int) -> (^Tree_Node, bool) {
	if doc.root == nil || pos < 0 || pos >= document_size(doc) {
		return nil, false
	}
	node, offset := doc.root, pos
	for {
		i := tree_child_index(node, offset)
		offset -= tree_child_start(node, i)
		node = node.children[i]
		if node.markup.kind == .Unit {
			return nil, false
		}
		if offset == 0 {
			return node, true
		}
		if offset == node.size - 1 {
			return nil, false
		}
		offset -= 1
	}
}

token_at :: proc(doc: Document, pos: int) -> Token {
	if doc.root == nil || pos < 0 || pos >= document_size(doc) {
		return {}
	}
	node, offset := doc.root, pos
	for {
		i := tree_child_index(node, offset)
		offset -= tree_child_start(node, i)
		node = node.children[i]
		if node.markup.kind == .Unit {
			t := node.markup
			t.unit = node.units[offset]
			return t
		}
		if offset == 0 {
			return node.markup
		}
		if offset == node.size - 1 {
			return {kind = .Close, name = node.value.type}
		}
		offset -= 1
	}
}

// A frontier of open containers. Complete retained subtrees pass straight
// through it by pointer; only cut text runs and open ancestors are rebuilt.
@(private = "file")
Tree_Frame :: struct {
	markup: Token,
	children: [dynamic]^Tree_Node,
}

@(private = "file")
Tree_Builder :: struct {
	schema: Schema,
	stack: [dynamic]Tree_Frame,
	check: bool,
}

@(private = "file")
tree_append :: proc(b: ^Tree_Builder, child: ^Tree_Node) {
	children := &b.stack[len(b.stack) - 1].children
	if child.markup.kind == .Unit && len(children^) > 0 {
		last := children^[len(children^) - 1]
		if same_run(last.markup, child.markup) {
			units := make([]u16, last.size + child.size)
			copy(units, last.units)
			copy(units[last.size:], child.units)
			children^[len(children^) - 1] = tree_text(b.schema, last.markup, units)
			return
		}
	}
	if cap(children^) == 0 {
		children^ = make([dynamic]^Tree_Node, 0, 4, context.temp_allocator)
	}
	append(children, child)
}

@(private = "file")
tree_close :: proc(b: ^Tree_Builder, name: string) -> (^Tree_Node, bool) {
	if len(b.stack) == 0 {
		return nil, false
	}
	frame := pop(&b.stack)
	if !compatible(b.schema, frame.markup.name, name) {
		return nil, false
	}
	if b.check && !content_fits_tree(b.schema, frame.markup.name, frame.children[:]) {
		return nil, false
	}
	node := tree_container(b.schema, frame.markup, slice.clone(frame.children[:]))
	if len(b.stack) > 0 {
		tree_append(b, node)
	}
	return node, true
}

@(private = "file")
tree_feed :: proc(b: ^Tree_Builder, tokens: []Token) -> bool {
	for i := 0; i < len(tokens); {
		t := tokens[i]
		i += 1
		if len(b.stack) == 0 {
			return false
		}
		switch t.kind {
		case .Open:
			append(&b.stack, Tree_Frame{markup = t})
		case .Close:
			if len(b.stack) < 2 {
				return false
			}
			if _, ok := tree_close(b, t.name); !ok {
				return false
			}
		case .Leaf:
			tree_append(
				b,
				new_clone(
					Tree_Node {
						markup = t,
						size = 1,
						value = {
							type = t.name,
							attrs = t.attrs,
							marks = token_marks(b.schema, t),
							leaf = true,
						},
					},
				),
			)
		case .Unit:
			start := i - 1
			for i < len(tokens) && same_run(t, tokens[i]) {
				i += 1
			}
			units := make([]u16, i - start)
			for unit, j in tokens[start:i] {
				units[j] = unit.unit
			}
			tree_append(b, tree_text(b.schema, t, units))
		}
	}
	return true
}

// Copy a content interval into the frontier, preserving open edges.
@(private = "file")
tree_range :: proc(b: ^Tree_Builder, parent: ^Tree_Node, from, to: int) -> bool {
	for i := tree_child_index(parent, from); i < len(parent.children); i += 1 {
		start := tree_child_start(parent, i)
		if start >= to {
			break
		}
		child := parent.children[i]
		a, z := max(0, from - start), min(child.size, to - start)
		if z <= a {
			continue
		}
		if a == 0 && z == child.size {
			tree_append(b, child)
		} else if child.markup.kind == .Unit {
			tree_append(b, tree_text(b.schema, child.markup, child.units[a:z]))
		} else {
			if a == 0 {
				append(&b.stack, Tree_Frame{markup = child.markup})
			}
			if !tree_range(b, child, max(0, a - 1), min(child.size - 2, z - 1)) {
				return false
			}
			if z == child.size {
				if len(b.stack) < 2 {
					return false
				}
				if _, ok := tree_close(b, child.value.type); !ok {
					return false
				}
			}
		}
	}
	return true
}

tree_from_tokens :: proc(
	schema: Schema,
	tokens: []Token,
	name := "",
	attrs: Attrs = nil,
	check := false,
) -> (doc: Document, ok: bool) {
	root_name := name if name != "" else schema_top_node(schema)
	b := Tree_Builder {
		schema = schema,
		stack = make([dynamic]Tree_Frame, 0, 8, context.temp_allocator),
		check = check,
	}
	append(&b.stack, Tree_Frame{markup = {kind = .Open, name = root_name, attrs = attrs}})
	if !tree_feed(&b, tokens) || len(b.stack) != 1 {
		return {}, false
	}
	root := tree_close(&b, root_name) or_return
	doc = Document {
		root = root,
	}
	if check && root_name == schema_top_node(schema) && schema.id != 0 {
		doc.validated_schema = schema.id
	}
	return doc, true
}

// Change a single surviving text run without rebuilding or revalidating the
// sequence of siblings. The caller has checked both UTF-16 scalar boundaries.
@(private = "file")
edit_run :: proc(parent: ^Tree_Node, from, to: int, insert: []Token) -> ^Tree_Node {
	index := tree_child_index(parent, from)
	// At a boundary, typing can inherit its left neighbor's marks (including
	// at the end of a paragraph). Otherwise try the child on the right.
	if from == to &&
	   index > 0 &&
	   parent.ends[index - 1] == from &&
	   len(insert) > 0 &&
	   same_run(parent.children[index - 1].markup, insert[0]) {
		index -= 1
	}
	if index == len(parent.children) || to > parent.ends[index] {
		return nil
	}

	child := parent.children[index]
	start := tree_child_start(parent, index)
	a, b := from - start, to - start
	next: ^Tree_Node
	if child.markup.kind == .Open {
		if a == 0 || b >= child.size {
			return nil
		}
		next = edit_run(child, a - 1, b - 1, insert)
		if next == nil {
			return nil
		}
	} else {
		if child.markup.kind != .Unit || child.size + len(insert) == b - a {
			return nil
		}
		for t in insert {
			if !same_run(t, child.markup) {
				return nil
			}
		}

		// Every UTF-16 unit takes at least one UTF-8 byte. Equal lengths mean
		// ASCII, so no scan is needed in that common case.
		old := child.value.text
		byte_a, byte_b := a, b
		if len(old) != child.size {
			if a <= child.size - b {
				byte_a = utf16_utf8_byte_length(child.units[:a])
				byte_b = byte_a + utf16_utf8_byte_length(child.units[a:b])
			} else {
				byte_b = len(old) - utf16_utf8_byte_length(child.units[b:])
				byte_a = byte_b - utf16_utf8_byte_length(child.units[a:b])
			}
		}

		units := make([]u16, child.size + len(insert) - (b - a))
		copy(units, child.units[:a])
		for t, i in insert {
			units[a + i] = t.unit
		}
		copy(units[a + len(insert):], child.units[b:])
		added := decode_utf16_string(units[a:a + len(insert)], context.temp_allocator)
		next = new_clone(child^)
		next.units, next.size = units, len(units)
		next.value.text = strings.concatenate({old[:byte_a], added, old[byte_b:]})
	}

	out := new_clone(parent^)
	out.children = slice.clone(parent.children)
	out.value.content = slice.clone(parent.value.content)
	out.children[index], out.value.content[index] = next, next.value
	delta := next.size - child.size
	if delta != 0 {
		out.size += delta
		out.ends = slice.clone(parent.ends)
		for &end in out.ends[index:] {
			end += delta
		}
	}
	return out
}

tree_splice :: proc(
	schema: Schema,
	doc: Document,
	from, to: int,
	left, right: []Token,
	gap_from, gap_to: int,
	check := true,
) -> (result: Document, ok: bool) {
	if doc.root == nil {
		return {}, false
	}
	size := document_size(doc)
	if from < 0 || to < from || to > size || gap_from < 0 || gap_to < gap_from || gap_to > size {
		return {}, false
	}
	if !scalar_boundary(doc, from) || !scalar_boundary(doc, to) {
		return {}, false
	}
	if gap_from != gap_to && (!scalar_boundary(doc, gap_from) || !scalar_boundary(doc, gap_to)) {
		return {}, false
	}
	if check && gap_from == gap_to && len(right) == 0 && is_validated(doc, schema) {
		if root := edit_run(doc.root, from, to, left); root != nil {
			return {root = root, validated_schema = doc.validated_schema}, true
		}
	}
	b := Tree_Builder {
		schema = schema,
		stack = make([dynamic]Tree_Frame, 0, 8, context.temp_allocator),
		check = check,
	}
	append(&b.stack, Tree_Frame{markup = doc.root.markup})
	if !tree_range(&b, doc.root, 0, from) ||
	   !tree_feed(&b, left) ||
	   !tree_range(&b, doc.root, gap_from, gap_to) ||
	   !tree_feed(&b, right) ||
	   !tree_range(&b, doc.root, to, size) ||
	   len(b.stack) != 1 {
		return {}, false
	}
	root := tree_close(&b, doc.root.value.type) or_return
	validated := doc.validated_schema if doc.validated_schema == schema.id else 0
	return {root = root, validated_schema = validated}, true
}

@(private = "file")
collect_tokens :: proc(parent: ^Tree_Node, from, to: int, out: []Token, cursor: ^int) {
	for i := tree_child_index(parent, from); i < len(parent.children); i += 1 {
		start := tree_child_start(parent, i)
		if start >= to {
			break
		}
		child := parent.children[i]
		a, z := max(0, from - start), min(child.size, to - start)
		if z <= a {
			continue
		}
		switch child.markup.kind {
		case .Unit:
			t := child.markup
			for u in child.units[a:z] {
				t.unit = u
				out[cursor^] = t
				cursor^ += 1
			}
		case .Leaf:
			out[cursor^] = child.markup
			cursor^ += 1
		case .Open:
			if a == 0 {
				out[cursor^] = child.markup
				cursor^ += 1
			}
			inner_from := max(0, a - 1)
			inner_to := min(child.size - 2, z - 1)
			if inner_from < inner_to {
				collect_tokens(child, inner_from, inner_to, out, cursor)
			}
			if z == child.size {
				out[cursor^] = Token{kind = .Close, name = child.value.type}
				cursor^ += 1
			}
		case .Close:
		}
	}
}

// Materialize a token interval in a single O(depth + (to - from)) walk.
token_range :: proc(doc: Document, from, to: int, allocator := context.allocator) -> []Token {
	if doc.root == nil || from < 0 || to <= from || to > document_size(doc) {
		return nil
	}
	out := make([]Token, to - from, allocator)
	cursor := 0
	collect_tokens(doc.root, from, to, out, &cursor)
	return out[:cursor]
}
