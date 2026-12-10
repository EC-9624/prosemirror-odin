package model

import "core:slice"
import "core:strings"

@(private)
utf16_length :: proc(s: string) -> int {
	size := 0
	for r in s {
		size += 2 if r > 0xffff else 1
	}
	return size
}

node_size :: proc(node: Node) -> int {
	if node.type == "text" {
		return utf16_length(node.text)
	}
	if node.leaf {
		return 1
	}
	return 2 + fragment_size_nodes(node.content)
}

fragment_size_nodes :: proc(nodes: []Node) -> int {
	size := 0
	for node in nodes {
		size += node_size(node)
	}
	return size
}

fragment_size_schema :: proc(schema: Schema, nodes: []Node) -> int {
	size := 0
	for node in nodes {
		if node.type == "text" {
			size += utf16_length(node.text)
		} else if node.leaf || .Leaf in schema.nodes[node.type].flags {
			size += 1
		} else {
			size += 2 + fragment_size_schema(schema, node.content)
		}
	}
	return size
}

fragment_size :: proc {
	fragment_size_nodes,
	fragment_size_schema,
}

// Already-normalized fragment content is immutable and may be shared.
// Adjacent text nodes with equal marks become one run.
fragment_from_node :: proc(node: Node, allocator := context.allocator) -> []Node {
	return slice.clone([]Node{node}, allocator)
}

fragment_from_nodes :: proc(nodes: []Node) -> []Node {
	out: [dynamic]Node
	for n, i in nodes {
		if i > 0 &&
		   n.type == "text" &&
		   nodes[i - 1].type == "text" &&
		   same_marks(n.marks, nodes[i - 1].marks) {
			if len(out) == 0 {
				append(&out, ..nodes[:i])
			}
			last := &out[len(out) - 1]
			last.text = strings.concatenate({last.text, n.text})
		} else if len(out) > 0 {
			append(&out, n)
		}
	}
	return out[:] if len(out) > 0 else nodes
}

fragment_from :: proc {
	fragment_from_node,
	fragment_from_nodes,
}
