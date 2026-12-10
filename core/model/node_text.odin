package model

import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:unicode/utf16"

// Hooks may provide per-node representations. The empty string is a valid
// rendering for a leaf, and suppresses its surrounding block separator.
Node_Text :: proc(node: Node, pos: int) -> string

text_content :: proc(schema: Schema, node: Node, leaf_text: Node_Text = nil) -> string {
	if node.type == "text" {
		return node.text
	}
	rule := schema.nodes[node.type]
	if node.leaf || .Leaf in rule.flags {
		render := leaf_text if leaf_text != nil else rule.leaf_text
		return render(node, -1) if render != nil else ""
	}
	return text_between(schema, node, 0, fragment_size(schema, node.content), "", leaf_text)
}

text_between :: proc(
	schema: Schema,
	parent: Node,
	from, to: int,
	separator: string,
	leaf_text: Node_Text,
) -> string {
	Data :: struct {
		schema: Schema,
		from, to: int,
		sep: string,
		hook: Node_Text,
		first: bool,
		b: strings.Builder,
	}
	if parent.type == "text" {
		n, ok := cut_node(schema, parent, from, to)
		return n.text if ok else ""
	}
	data := Data {
		schema = schema,
		from = from,
		to = to,
		sep = separator,
		hook = leaf_text,
		first = true,
	}
	nodes_between(
		parent,
		from,
		to,
		proc(n: Node, pos: int, _: Node, _: int, user_data: rawptr) -> bool {
			d := (^Data)(user_data)
			text := ""
			if n.type == "text" {
				if _, valid := node_markup(d.schema, n); valid {
					text_len := utf16_length(n.text)
					a := max(0, d.from - pos)
					b := min(text_len, d.to - pos)
					if a == 0 && b == text_len {
						text = n.text
					} else if a <= b {
						units := make([]u16, text_len, context.temp_allocator)
						count := utf16.encode_string(units, n.text)
						units = units[:count]
						if utf16_scalar_boundary(units, a) && utf16_scalar_boundary(units, b) {
							text = decode_utf16_string(units[a:b], context.temp_allocator)
						}
					}
				}
			} else if rule := d.schema.nodes[n.type]; n.leaf || .Leaf in rule.flags {
				render := d.hook if d.hook != nil else rule.leaf_text
				if render != nil {
					text = render(n, pos)
				}
			}
			if is_textblock(d.schema, n.type) || (text != "" && !inline_node(d.schema, n.type)) {
				if !d.first {
					strings.write_string(&d.b, d.sep)
				}
				d.first = false
			}
			strings.write_string(&d.b, text)
			return true
		},
		&data,
	)
	return strings.to_string(data.b)
}

node_debug :: proc(node: Node, hook: Node_Text = nil, start := 0) -> string {
	return schema_node_debug({}, node, hook, start)
}

@(private = "file")
write_node_debug :: proc(b: ^strings.Builder, schema: Schema, node: Node, hook: Node_Text, start: int) {
	if render := schema.nodes[node.type].to_debug_string; render != nil {
		strings.write_string(b, render(node, start))
		return
	}
	if hook != nil {
		if text := hook(node, start); text != "" {
			strings.write_string(b, text)
			return
		}
	}
	for mark in node.marks {
		strings.write_string(b, mark.type)
		strings.write_byte(b, '(')
	}
	if node.type == "text" {
		bytes, _ := json.marshal(node.text, allocator = context.temp_allocator)
		strings.write_bytes(b, bytes)
	} else {
		strings.write_string(b, node.type)
		if len(node.content) > 0 {
			strings.write_byte(b, '(')
			pos := start + 1
			for child, i in node.content {
				if i > 0 {
					strings.write_string(b, ", ")
				}
				write_node_debug(b, schema, child, hook, pos)
				if i + 1 < len(node.content) {
					pos += node_size(child)
				}
			}
			strings.write_byte(b, ')')
		}
	}
	for _ in node.marks {
		strings.write_byte(b, ')')
	}
}

schema_node_debug :: proc(schema: Schema, node: Node, hook: Node_Text = nil, start := 0) -> string {
	b := strings.builder_make()
	write_node_debug(&b, schema, node, hook, start)
	return strings.to_string(b)
}

fragment_debug :: proc(content: []Node, hook: Node_Text = nil) -> string {
	return schema_fragment_debug({}, content, hook)
}

schema_fragment_debug :: proc(schema: Schema, content: []Node, hook: Node_Text = nil) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '<')
	pos := 0
	for child, i in content {
		if i > 0 {
			strings.write_string(&b, ", ")
		}
		write_node_debug(&b, schema, child, hook, pos)
		if i + 1 < len(content) {
			pos += node_size(child)
		}
	}
	strings.write_byte(&b, '>')
	return strings.to_string(b)
}

slice_debug :: proc(s: Slice, schema: Schema = {}) -> string {
	return fmt.aprintf("%s(%d,%d)", schema_fragment_debug(schema, s.content), s.open_start, s.open_end)
}
