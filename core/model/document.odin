package model

import "core:slice"
import "core:strings"
import "core:unicode/utf16"
import "core:unicode/utf8"

// A position counts UTF-16 code units and node boundaries. The root has
// no opening or closing token; its content starts at position zero.
Token_Kind :: enum {
	Open,
	Close,
	Unit,
	Leaf,
}

Token :: struct {
	kind: Token_Kind,
	name: string,
	unit: u16,
	marks: u64,
	attrs: Attrs, // immutable; only opening and leaf tokens carry node attributes
	styles: []Mark, // canonical mark set, including attributed and marked block nodes
}

Document :: struct {
	root: ^Tree_Node `json:"-"`,
	// Non-zero id of the schema whose content rules were validated on this tree.
	// Unvalidated documents still take the general replacement path.
	validated_schema: u64 `json:"-"`,
}

is_validated :: proc(doc: Document, schema: Schema) -> bool {
	return doc.root != nil && doc.validated_schema != 0 && doc.validated_schema == schema.id
}

document_attrs :: proc(doc: Document) -> Attrs {
	if doc.root == nil {
		return nil
	}
	return doc.root.value.attrs
}

with_root_attrs :: proc(doc: Document, attrs: Attrs) -> Document {
	if doc.root == nil {
		return doc
	}
	root := new_clone(doc.root^)
	root.value.attrs = attrs
	root.markup.attrs = attrs
	return {root = root, validated_schema = doc.validated_schema}
}

@(private)
utf16_scalar_boundary :: proc(units: []u16, pos: int) -> bool {
	if pos <= 0 || pos >= len(units) {
		return true
	}
	left, right := units[pos - 1], units[pos]
	return !(left >= 0xd800 && left <= 0xdbff && right >= 0xdc00 && right <= 0xdfff)
}

doc_scalar_boundary :: proc(doc: Document, pos: int) -> bool {
	if doc.root == nil || pos <= 0 || pos >= document_size(doc) {
		return true
	}
	left, right := token_at(doc, pos - 1), token_at(doc, pos)
	return !(left.kind == .Unit &&
		right.kind == .Unit &&
		left.unit >= 0xd800 &&
		left.unit <= 0xdbff &&
		right.unit >= 0xdc00 &&
		right.unit <= 0xdfff)
}

tokens_scalar_boundary :: proc(tokens: []Token, pos: int) -> bool {
	if pos <= 0 || pos >= len(tokens) {
		return true
	}
	left, right := tokens[pos - 1], tokens[pos]
	return !(left.kind == .Unit &&
		right.kind == .Unit &&
		left.unit >= 0xd800 &&
		left.unit <= 0xdbff &&
		right.unit >= 0xdc00 &&
		right.unit <= 0xdfff)
}

scalar_boundary :: proc {
	doc_scalar_boundary,
	tokens_scalar_boundary,
}

mark_bit :: proc(schema: Schema, name: string) -> u64 {
	for mark, i in schema.marks {
		if name == mark && i < 64 {
			return u64(1) << uint(i)
		}
	}
	return 0
}

text_tokens :: proc(text: string, marks: u64 = 0) -> []Token {
	units := make([]u16, utf16_length(text), context.temp_allocator)
	count := utf16.encode_string(units, text)
	out := make([]Token, count)
	for u, i in units[:count] {
		out[i] = {
			kind = .Unit,
			unit = u,
			marks = marks,
		}
	}
	return out
}

@(private = "file")
has_attr_spec :: proc(specs: []Attribute_Spec, name: string) -> bool {
	for spec in specs {
		if spec.name == name {
			return true
		}
	}
	return false
}

node_markup :: proc(schema: Schema, node: Node) -> (bits: u64, valid: bool) {
	if node.type != "text" {
		rule, known := schema.nodes[node.type]
		if !known || node.text != "" {
			return 0, false
		}
		for key in node.attrs {
			if !(key in rule.default_attrs) && !has_attr_spec(rule.attributes, key) {
				return 0, false
			}
		}
		if validate_attrs(node.type, node.attrs, rule.attributes, context.temp_allocator).kind != .None {
			return 0, false
		}
		if .Leaf in rule.flags && len(node.content) != 0 {
			return 0, false
		}
	} else if node.text == "" ||
	   !utf8.valid_string(node.text) ||
	   len(node.content) != 0 ||
	   len(node.attrs) != 0 {
		return 0, false
	}
	for mark in node.marks {
		rank := mark_rank(schema.mark_rules, mark)
		if rank < 0 {
			return 0, false
		}
		mrule := schema.mark_rules[rank]
		for key in mark.attrs {
			if !has_attr_spec(mrule.attributes, key) {
				return 0, false
			}
		}
		if validate_attrs(mark.type, mark.attrs, mrule.attributes, context.temp_allocator).kind != .None {
			return 0, false
		}
		if rank < 64 {
			bits |= u64(1) << uint(rank)
		}
	}
	return bits, true
}

known_fragment :: proc(schema: Schema, nodes: []Node) -> bool {
	for node in nodes {
		if _, ok := node_markup(schema, node); !ok {
			return false
		}
		if !known_fragment(schema, node.content) {
			return false
		}
	}
	return true
}

flatten :: proc(schema: Schema, nodes: []Node, dest: ^[dynamic]Token) -> bool {
	for node in nodes {
		bits, ok := node_markup(schema, node)
		if !ok {
			return false
		}
		styles: []Mark
		if len(node.marks) > 0 {
			styles = make([]Mark, len(node.marks))
			for mark, i in node.marks {
				styles[i] = clone_mark(mark)
			}
		}
		rule := schema.nodes[node.type]
		if node.type == "text" || .Leaf in rule.flags {
			start := len(dest^)
			if node.type == "text" {
				units := make([]u16, utf16_length(node.text), context.temp_allocator)
				count := utf16.encode_string(units, node.text)
				resize(dest, start + count)
				for unit, i in units[:count] {
					dest^[start + i] = {kind = .Unit, unit = unit, marks = bits}
				}
			} else {
				append(
					dest,
					Token {
						kind = .Leaf,
						name = strings.clone(node.type),
						marks = bits,
						attrs = effective_attrs(rule, node.attrs),
					},
				)
			}
			run := dest^[start:]
			if len(styles) > 0 {
				for &unit in run {
					unit.styles = styles
				}
			}
		} else {
			name := strings.clone(node.type)
			append(
				dest,
				Token {
					kind = .Open,
					name = name,
					attrs = effective_attrs(rule, node.attrs),
					marks = bits,
					styles = styles,
				},
			)
			if !flatten(schema, node.content, dest) {
				return false
			}
			append(dest, Token{kind = .Close, name = name})
		}
	}
	return true
}

@(private = "file")
tokens_after_node :: proc(tokens: []Token, open: int) -> int {
	if open < 0 {
		return 0
	}
	if open >= len(tokens) {
		return len(tokens)
	}
	depth := 0
	for i := open; i < len(tokens); i += 1 {
		switch tokens[i].kind {
		case .Open:
			depth += 1
		case .Close:
			depth -= 1
		case .Unit, .Leaf:
		}
		if depth == 0 {
			return i + 1
		}
	}
	return len(tokens)
}

// Unchanged subtrees in a replacement are shared by the tree model. A
// pre-existing unchecked child isn't revalidated when its parent changes.
valid_document :: proc(schema: Schema, tokens: []Token, retained: [][2]int = nil) -> bool {
	return valid_root_content(schema, schema_top_node(schema), tokens, retained)
}

valid_root_content :: proc(
	schema: Schema,
	root_type: string,
	tokens: []Token,
	retained: [][2]int = nil,
) -> bool {
	root_rule, root_known := schema.nodes[root_type]
	if !root_known || root_rule.expression == nil {
		return false
	}

	Frame :: struct {
		name: string,
		mask: u64,
		states: []int,
	}
	make_frame :: proc(name: string, g: Content_Program) -> Frame {
		if len(g.edges) <= 64 {
			return {name = name, mask = content_closure_mask(g, 1)}
		}
		return {name = name, states = content_closure(g, {0}, context.temp_allocator)}
	}
	frame_accepted :: proc(frame: Frame, g: Content_Program) -> bool {
		if len(g.edges) <= 64 {
			return g.end >= 0 && g.end < len(g.edges) && (frame.mask & (u64(1) << uint(g.end))) != 0
		}
		return slice.contains(frame.states, g.end)
	}

	stack := make([dynamic]Frame, context.temp_allocator)
	append(&stack, make_frame(root_type, root_rule.expression^))

	for i := 0; i < len(tokens); i += 1 {
		token := tokens[i]
		parent := &stack[len(stack) - 1]
		rule, known := schema.nodes[parent.name]
		if !known || rule.expression == nil {
			return false
		}

		if token.kind == .Close {
			if len(stack) == 1 ||
			   parent.name != token.name ||
			   !frame_accepted(parent^, rule.expression^) {
				return false
			}
			pop(&stack)
			continue
		}

		child := "text" if token.kind == .Unit else token.name
		if (token.marks != 0 || len(token.styles) != 0) && .No_Marks in rule.flags {
			return false
		}
		continues_text := token.kind == .Unit && i > 0 && same_run(tokens[i - 1], token)
		if continues_text {
			continue
		}

		g := rule.expression^
		if len(g.edges) <= 64 {
			parent.mask = match_child_mask(g, parent.mask, child)
			if parent.mask == 0 {
				return false
			}
		} else {
			parent.states = match_child(g, parent.states, child, context.temp_allocator)
			if len(parent.states) == 0 {
				return false
			}
		}

		if token.kind == .Open {
			shared := false
			for span in retained {
				if i < span[0] || i >= span[1] {
					continue
				}
				end := tokens_after_node(tokens, i)
				if end <= span[1] {
					i, shared = end - 1, true
					break
				}
			}
			if !shared {
				child_rule, child_known := schema.nodes[child]
				if !child_known || child_rule.expression == nil {
					return false
				}
				append(&stack, make_frame(child, child_rule.expression^))
			}
		}
	}

	return len(stack) == 1 && frame_accepted(stack[0], root_rule.expression^)
}

from_node :: proc(schema: Schema, node: Node, check_content := true) -> (doc: Document, ok: bool) {
	top := schema_top_node(schema)
	if node.type != top || node.text != "" || len(node.marks) != 0 {
		return {}, false
	}
	root := import_tree(schema, node, check_content) or_return
	doc = Document {
		root = root,
	}
	if check_content && schema.id != 0 {
		doc.validated_schema = schema.id
	}
	return doc, true
}

// Reconstitute the tree and merge adjacent text runs with identical marks.
same_run :: proc(a, b: Token) -> bool {
	return a.kind == .Unit && b.kind == .Unit && a.marks == b.marks && same_marks(a.styles, b.styles)
}

token_marks :: proc(schema: Schema, t: Token) -> []Mark {
	if len(t.styles) > 0 {
		return t.styles
	}
	return run_marks(schema, t.marks)
}

run_marks :: proc(schema: Schema, bits: u64) -> []Mark {
	if bits == 0 {
		return nil
	}
	marks: [dynamic]Mark
	for name, i in schema.marks {
		if i >= 64 || bits & (u64(1) << uint(i)) == 0 {
			continue
		}
		append(&marks, Mark{type = name})
	}
	return marks[:]
}

read_children :: proc(schema: Schema, tokens: []Token, index: ^int) -> []Node {
	out: [dynamic]Node
	for index^ < len(tokens) {
		token := tokens[index^]
		index^ += 1
		switch token.kind {
		case .Close:
			return out[:]
		case .Open:
			children := read_children(schema, tokens, index)
			append(
				&out,
				Node {
					type = token.name,
					attrs = token.attrs,
					content = children,
					marks = token_marks(schema, token),
				},
			)
		case .Leaf:
			append(
				&out,
				Node {
					type = token.name,
					attrs = token.attrs,
					marks = token_marks(schema, token),
					leaf = true,
				},
			)
		case .Unit:
			start := index^ - 1
			for index^ < len(tokens) && same_run(tokens[index^], token) {
				index^ += 1
			}
			units := make([]u16, index^ - start, context.temp_allocator)
			for item, i in tokens[start:index^] {
				units[i] = item.unit
			}
			append(
				&out,
				Node {
					type = "text",
					text = decode_utf16_string(units),
					marks = token_marks(schema, token),
				},
			)
		}
	}
	return out[:]
}

to_node :: proc(schema: Schema, doc: Document) -> Node {
	if doc.root == nil {
		return {type = schema_top_node(schema)}
	}
	return doc.root.value
}
