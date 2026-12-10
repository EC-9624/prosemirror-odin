// Package model implements the ProseMirror document model: schemas, compiled
// content expressions, persistent tree-backed documents, positions, slices,
// fragments, marks, and structural diff and replacement primitives.
//
// Key types: Schema, Rule, Node, Mark, Document, Tree_Node, Slice, Resolved_Pos,
// and Model_Error.
//
// Memory contract: persistent document trees, schemas, and returned values are
// allocated on context.allocator (typically a caller-managed arena); transient
// scratch buffers during traversal, validation, and slicing use
// context.temp_allocator.
package model

Node_Flag :: enum {
	Defining,
	Defining_Content,
	Defining_Context,
	Leaf,
	Inline,
	Isolating,
	No_Marks,
	Required_Attrs,
	Atom,
	Linebreak,
	Code,
	Non_Selectable,
}

Node_Flags :: bit_set[Node_Flag]

Rule :: struct {
	children: []string,
	default_attrs: Attrs,
	attributes: []Attribute_Spec,
	expression: ^Content_Program,
	flags: Node_Flags,
	leaf_text: Node_Text,
	to_debug_string: Node_Text,
}

Schema :: struct {
	id: u64,
	top_node: string,
	nodes: map[string]Rule,
	marks: []string, // rank order
	types: []Content_Type,
	mark_rules: []Mark_Rule,
	linebreak: string,
}

schema_top_node :: proc(schema: Schema) -> string {
	return schema.top_node if schema.top_node != "" else "doc"
}
