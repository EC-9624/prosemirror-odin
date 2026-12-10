package model

import "core:slice"
import "core:strings"

Node :: struct {
	type: string,
	text: string `json:"text,omitempty"`,
	marks: []Mark `json:"marks,omitempty"`,
	content: []Node `json:"content,omitempty"`,
	attrs: Attrs `json:"attrs,omitempty"`,
	leaf: bool `json:"-"`, // for wire-independent sizing of user-defined leaf types
}

clone_nodes :: proc(schema: Schema, nodes: []Node) -> []Node {
	if len(nodes) == 0 {
		return nil
	}
	out := make([]Node, len(nodes))
	for node, i in nodes {
		marks: []Mark
		if len(node.marks) > 0 {
			marks = make([]Mark, len(node.marks))
			for mark, j in node.marks {
				marks[j] = clone_mark(mark)
			}
		}
		rule, known := schema.nodes[node.type]
		is_leaf := node.type != "text" && (.Leaf in rule.flags if known else node.leaf)
		out[i] = {
			type = strings.clone(node.type),
			text = strings.clone(node.text),
			marks = marks,
			content = clone_nodes(schema, node.content),
			attrs = effective_attrs(rule, node.attrs),
			leaf = is_leaf,
		}
	}
	return out
}

node_attribute_specs :: proc(schema: Schema, name: string) -> []Attribute_Spec {
	return schema.nodes[name].attributes
}

// Like NodeType.create, check attributes at construction. Child-content
// constraints are checked separately by check_node (or by a transform).
create_node :: proc(
	schema: Schema,
	name: string,
	attrs: Attrs = nil,
	content: []Node = nil,
	marks: []Mark = nil,
) -> (Node, Model_Error) {
	return create_node_from_fragment(schema, name, attrs, fragment_from(content), marks)
}

// Like NodeType.createChecked, validate the immediate child fragment before
// constructing the node. Descendants need not be checked again.
create_node_checked :: proc(
	schema: Schema,
	name: string,
	attrs: Attrs = nil,
	content: []Node = nil,
	marks: []Mark = nil,
) -> (Node, Model_Error) {
	if !(name in schema.nodes) {
		return {}, {kind = .Unknown_Node_Type, message = "unknown node type"}
	}
	children := fragment_from(content)
	if !content_fits(schema, name, children) {
		return {}, {
			kind = .Invalid_Content,
			message = strings.concatenate({"Invalid content for node ", name}),
		}
	}
	return create_node_from_fragment(schema, name, attrs, children, marks)
}

@(private = "file")
create_node_from_fragment :: proc(
	schema: Schema,
	name: string,
	attrs: Attrs,
	content: []Node,
	marks: []Mark,
) -> (Node, Model_Error) {
	rule, known := schema.nodes[name]
	if !known {
		return {}, {kind = .Unknown_Node_Type, message = "unknown node type"}
	}
	if name == "text" {
		return {}, {
			kind = .Cannot_Create_Text,
			message = "NodeType.create can't construct text nodes",
		}
	}
	if err := validate_attrs(name, attrs, rule.attributes); err.kind != .None {
		return {}, err
	}
	ordered := slice.clone(marks)
	for i in 1 ..< len(ordered) {
		for j := i;
		    j > 0 && mark_rank(schema.mark_rules, ordered[j - 1]) > mark_rank(schema.mark_rules, ordered[j]);
		    j -= 1 {
			ordered[j], ordered[j - 1] = ordered[j - 1], ordered[j]
		}
	}
	return {
			type = name,
			attrs = effective_attrs(rule, attrs),
			content = content,
			marks = ordered,
			leaf = .Leaf in rule.flags,
		},
		{}
}

check_node :: proc(schema: Schema, n: Node) -> Model_Error {
	rule, known := schema.nodes[n.type]
	if !known {
		return {
			kind = .Unknown_Node_Type,
			message = strings.concatenate({"Unknown node type ", n.type}),
		}
	}
	if !content_fits(schema, n.type, n.content) {
		return {
			kind = .Invalid_Content,
			message = strings.concatenate({"Invalid content for node ", n.type}),
		}
	}
	if err := validate_attrs(n.type, n.attrs, rule.attributes); err.kind != .None {
		return err
	}
	set: []Mark
	for m in n.marks {
		if rank := mark_rank(schema.mark_rules, m); rank >= 0 {
			if err := validate_attrs(m.type, m.attrs, schema.mark_rules[rank].attributes); err.kind != .None {
				return err
			}
		}
		set = add_to_set(schema.mark_rules, set, m, context.temp_allocator)
	}
	if !same_marks(set, n.marks) {
		return {
			kind = .Invalid_Mark,
			message = strings.concatenate({"Invalid collection of marks for node ", n.type}),
		}
	}
	for c in n.content {
		if err := check_node(schema, c); err.kind != .None {
			return err
		}
	}
	return {}
}

Visit_Node :: proc(node: Node, pos: int, parent: Node, index: int, user_data: rawptr) -> bool

@(private = "file")
nodes_between_walk :: proc(
	parent: Node,
	from, to: int,
	visit: Visit_Node,
	user_data: rawptr,
	start: int,
) -> int {
	at := start
	for node, i in parent.content {
		if at >= to {
			break
		}
		if at < from {
			end := at + node_size(node)
			if end > from && visit(node, at, parent, i, user_data) && len(node.content) > 0 {
				nodes_between_walk(node, from, to, visit, user_data, at + 1)
			}
			at = end
			continue
		}
		if node.type == "text" {
			end := at + utf16_length(node.text)
			if end > from {
				visit(node, at, parent, i, user_data)
			}
			at = end
			continue
		}
		if node.leaf && len(node.content) == 0 {
			visit(node, at, parent, i, user_data)
			at += 1
			continue
		}
		descend := visit(node, at, parent, i, user_data)
		if len(node.content) == 0 {
			at += 1 if node.leaf else 2
		} else if descend {
			inner_end := nodes_between_walk(node, from, to, visit, user_data, at + 1)
			at = inner_end + 1
		} else {
			at += node_size(node)
		}
	}
	return at
}

nodes_between :: proc(
	parent: Node,
	from, to: int,
	visit: Visit_Node,
	user_data: rawptr = nil,
	start := 0,
) {
	nodes_between_walk(parent, from, to, visit, user_data, start)
}

node_at :: proc(doc: Node, pos: int) -> (Node, bool) {
	node := node_at_ref(doc, pos)
	if node == nil {
		return {}, false
	}
	return node^, true
}

// The result points into the tree's content storage. Treat it as read-only
// and keep that storage alive while using the reference.
node_at_ref :: proc(doc: Node, pos: int) -> ^Node {
	if pos < 0 {
		return nil
	}
	parent := doc
	start := 0
	for {
		found := false
		for &node in parent.content {
			if pos == start && (node.type != "text" || len(node.text) > 0) {
				return &node
			}
			end := start + node_size(node)
			if pos < end {
				if node.type == "text" {
					return &node
				}
				parent = node
				start += 1
				found = true
				break
			}
			start = end
		}
		if !found {
			return nil
		}
	}
}
