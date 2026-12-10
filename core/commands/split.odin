package commands

import "../model"
import editor "../state"
import "../transform"

split_block :: proc(tr: ^editor.Transaction, override := model.Node{}, keep_marks := false) -> bool {
	return split_block_with_type(tr, override, keep_marks, nil)
}

Split_Block_Type :: proc(block: model.Node, at_end: bool) -> model.Node

split_block_as :: proc(tr: ^editor.Transaction, choose_type: Split_Block_Type) -> bool {
	return split_block_with_type(tr, {}, false, choose_type)
}

@(private = "file")
split_block_with_type :: proc(
	tr: ^editor.Transaction,
	override: model.Node,
	keep_marks: bool,
	choose_type: Split_Block_Type,
) -> bool {
	if node_sel, is_node := tr.current.selection.(editor.Node_Selection); is_node {
		pos := node_sel.pos
		cursor, resolved := model.resolve(tr.current.doc, pos, context.temp_allocator)
		if !resolved || len(cursor.path) == 0 {
			return false
		}
		parent := cursor.path[len(cursor.path) - 1]
		if !model.is_textblock(tr.current.schema, parent.type) {
			return cursor.parent_offset > 0 && editor.split_at(tr, pos, 1)
		}
	}
	// Stage both steps together: a schema-rejected split must not delete a selection.
	stage := scratch_transaction(tr.current)
	if !editor.replace_selection(&stage, {}) {
		return false
	}
	doc, schema := stage.current.doc, stage.current.schema
	pos := editor.selection_head(stage.current.selection)
	cursor := model.resolve(doc, pos, context.temp_allocator) or_return
	if len(cursor.path) < 2 {
		return false
	}

	cursor_depth := len(cursor.path) - 1
	block_depth := cursor_depth
	for block_depth > 0 && model.inline_node(schema, cursor.path[block_depth].type) {
		block_depth -= 1
	}
	if block_depth == 0 {
		return false
	}
	block := cursor.path[block_depth]
	parent_depth := block_depth - 1
	parent := model.node_at_depth(model.to_node(schema, doc), cursor, parent_depth)
	default_type := transform.default_block(schema, parent, model.index_after(cursor, parent_depth))

	// Inline wrappers between the cursor and its block each contribute one
	// boundary on either side. Split those wrappers along with the block.
	inline_depth := cursor_depth - block_depth
	at_end := pos + inline_depth == block.end
	at_start := pos - inline_depth == block.start
	after := make([]model.Node, inline_depth + 1, context.temp_allocator)
	after[0] = override
	index := cursor.path[parent_depth].index
	if choose_type != nil {
		if index < 0 || index >= len(parent.content) {
			return false
		}
		after[0] = choose_type(parent.content[index], at_end)
	}
	if at_end && after[0].type == "" {
		after[0].type = default_type
	}
	if !transform.can_split(schema, doc, pos, len(after), after) {
		after[0] = {
			type = default_type,
		}
		if !transform.can_split(schema, doc, pos, len(after), after) {
			return false
		}
	}
	if !editor.split_as(&stage, pos, len(after), after) {
		return false
	}

	reset_empty_block := at_start && !at_end && default_type != "" && block.type != default_type
	if reset_empty_block &&
	   model.can_replace_children(schema, parent, index, index + 1, {{type = default_type}}) {
		if !editor.change_block(&stage, block.start - 1, {type = default_type}) {
			return false
		}
	}
	if keep_marks && (tr.current.stored_marks != nil || cursor.parent_offset != 0) {
		old_marks := editor.input_marks(tr.current)
		new_marks := editor.input_marks(stage.current, context.temp_allocator)
		if !model.same_marks(old_marks, new_marks) {
			stage.current.stored_marks = editor.stored_marks_for(schema, old_marks)
		}
	}
	editor.append_transaction(tr, stage)
	return true
}
