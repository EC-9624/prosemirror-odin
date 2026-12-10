package state

import "../model"
import "../transform"

set_node_markup :: proc(
	tr: ^Transaction,
	pos: int,
	name: string,
	attrs: model.Attrs,
	marks: []model.Mark = nil,
) -> bool {
	step, ok := transform.node_markup_step(tr.current.schema, tr.current.doc, pos, name, attrs, marks)
	return ok && add_step(tr, step)
}

remove_node_mark :: proc(tr: ^Transaction, pos: int, mark: model.Mark, by_type := false) -> bool {
	steps, ok := transform.remove_node_mark_steps(
		tr.current.schema,
		tr.current.doc,
		pos,
		mark,
		by_type,
		context.temp_allocator,
	)
	if !ok {
		return false
	}
	stage := scratch_transaction(tr.current)
	for step in steps {
		if !add_step(&stage, step) {
			return false
		}
	}
	append_transaction(tr, stage)
	return true
}

change_block :: proc(tr: ^Transaction, start: int, node: model.Node) -> bool {
	return add_step(tr, transform.change_block_step(tr.current.doc, start, node))
}

// These public operations can also be part of a join or a block change. Those
// callers already have a private transaction for the whole operation.
clear_inline :: proc(tr: ^Transaction, pos: int, name: string) -> bool {
	stage := scratch_transaction(tr.current)
	if !apply_inline_cleanup(&stage, pos, name) {
		return false
	}
	append_transaction(tr, stage)
	return true
}

@(private = "package")
apply_inline_cleanup :: proc(stage: ^Transaction, pos: int, name: string) -> bool {
	for step in transform.clear_inline_steps(
		stage.current.schema,
		stage.current.doc,
		pos,
		name,
		context.temp_allocator,
	) {
		if !add_step(stage, step) {
			return false
		}
	}
	return true
}

convert_breaks :: proc(tr: ^Transaction, pos: int, to_text: bool) -> bool {
	stage := scratch_transaction(tr.current)
	if !apply_break_conversions(&stage, pos, to_text) {
		return false
	}
	append_transaction(tr, stage)
	return true
}

@(private = "package")
apply_break_conversions :: proc(stage: ^Transaction, pos: int, to_text: bool) -> bool {
	baseline := len(stage.maps)
	for step in transform.linebreak_steps(
		stage.current.doc,
		pos,
		stage.current.schema.linebreak,
		to_text,
		context.temp_allocator,
	) {
		mapped := step.(transform.Replace_Step)
		width := mapped.to - mapped.from
		mapped.from = transform.map_through(stage.maps[baseline:], mapped.from)
		mapped.to = mapped.from + width
		if !add_step(stage, mapped) {
			return false
		}
	}
	return true
}

Block_Attrs :: transform.Block_Attrs

@(private = "file")
walk_set_block_range :: proc(
	stage: ^Transaction,
	schema: model.Schema,
	parent: ^model.Tree_Node,
	content_start, first, limit: int,
	replacement: model.Node,
	conversion: transform.Break_Conversion,
	for_node: Block_Attrs,
	data: rawptr,
) -> bool {
	children := model.tree_children(parent)
	if len(children) == 0 {
		return true
	}
	offset := max(0, first - content_start)
	for i := model.tree_child_index(parent, offset); i < len(children); i += 1 {
		pos := content_start + model.tree_child_start(parent, i)
		if pos >= limit {
			break
		}
		child := children[i]
		if child.markup.kind != .Open {
			continue
		}
		if model.is_textblock(schema, child.markup.name) {
			node := replacement
			if for_node != nil {
				node.attrs = model.effective_attrs(schema.nodes[node.type], for_node(child.value, pos, data))
			}
			if child.markup.name == node.type && model.same_attrs(child.markup.attrs, node.attrs) {
				continue
			}
			if !model.can_replace_children(schema, parent.value, i, i + 1, {node}) {
				continue
			}
			at := transform.map_through(stage.maps[:], pos)
			if conversion == .To_Text_Before && !apply_break_conversions(stage, at, true) {
				return false
			}
			if !apply_inline_cleanup(stage, at, replacement.type) || !change_block(stage, at, node) {
				return false
			}
			if conversion == .To_Nodes_After && !apply_break_conversions(stage, at, false) {
				return false
			}
		} else if !walk_set_block_range(
			stage,
			schema,
			child,
			pos + 1,
			first,
			limit,
			replacement,
			conversion,
			for_node,
			data,
		) {
			return false
		}
	}
	return true
}

set_block_range :: proc(
	tr: ^Transaction,
	first, last: int,
	name: string,
	attrs: model.Attrs,
	for_node: Block_Attrs = nil,
	data: rawptr = nil,
) -> bool {
	schema, doc := tr.current.schema, tr.current.doc
	root := model.tree_root(doc)
	if root == nil {
		return false
	}
	replacement := model.Node{type = name, attrs = attrs}
	if _, valid := model.node_markup(schema, replacement); !valid || !model.is_textblock(schema, name) {
		return false
	}
	replacement.attrs = model.effective_attrs(schema.nodes[name], attrs)
	conversion := transform.block_break_conversion(schema, name)
	limit := min(last, model.document_size(doc))
	if limit <= 0 {
		return false
	}
	stage := scratch_transaction(tr.current)
	if !walk_set_block_range(&stage, schema, root, 0, first, limit, replacement, conversion, for_node, data) {
		return false
	}
	if len(stage.steps) == 0 {
		return false
	}
	append_transaction(tr, stage)
	return true
}
