package transform

import "../model"
import "core:slice"

// Keep the inline content as the gap so positions inside it survive the edit.
change_block_step :: proc(doc: model.Document, start: int, node: model.Node) -> Step {
	end := model.after_node(doc, start)
	return Replace_Around_Step {
		from = start,
		to = end,
		gap_from = start + 1,
		gap_to = end - 1,
		insert = 1,
		slice = {content = model.fragment_from_node(node)},
		structure = true,
	}
}

node_markup_step :: proc(
	schema: model.Schema,
	doc: model.Document,
	pos: int,
	name: string,
	attrs: model.Attrs,
	marks: []model.Mark,
) -> (Step, bool) {
	old, ok := model.node_at(model.to_node(schema, doc), pos)
	if !ok || old.type == "text" {
		return nil, false
	}
	type := name if name != "" else old.type
	node := model.Node {
		type = type,
		attrs = model.effective_attrs(schema.nodes[type], attrs),
		marks = old.marks if marks == nil else marks,
	}
	if old.leaf || .Leaf in schema.nodes[old.type].flags {
		content := model.fragment_from_node(node)
		return Replace_Step{from = pos, to = pos + 1, slice = {content = content}}, true
	}
	if !model.content_fits(schema, type, old.content) {
		return nil, false
	}
	return change_block_step(doc, pos, node), true
}

Block_Attrs :: proc(node: model.Node, pos: int, data: rawptr) -> model.Attrs

Break_Conversion :: enum {
	None,
	To_Text_Before,
	To_Nodes_After,
}

block_break_conversion :: proc(schema: model.Schema, destination: string) -> Break_Conversion {
	if schema.linebreak == "" {
		return .None
	}
	return .To_Text_Before if .Code in schema.nodes[destination].flags else .To_Nodes_After
}

// The range, position and callback all address the document before the first
// block change. Only the eventual edit position is mapped through earlier steps.
replacement_block_at :: proc(
	schema: model.Schema,
	doc: model.Document,
	first, pos: int,
	replacement: model.Node,
	for_node: Block_Attrs,
	data: rawptr,
) -> (node: model.Node, ok: bool) {
	token := model.token_at(doc, pos)
	if token.kind != .Open || !model.is_textblock(schema, token.name) || model.after_node(doc, pos) <= first {
		return {}, false
	}
	node = replacement
	if for_node != nil {
		old, _ := model.node_at(model.to_node(schema, doc), pos)
		node.attrs = model.effective_attrs(schema.nodes[node.type], for_node(old, pos, data))
	}
	if token.name == node.type && model.same_attrs(token.attrs, node.attrs) {
		return {}, false
	}
	resolved := model.resolve(doc, pos, context.temp_allocator) or_return
	depth := len(resolved.path) - 1
	parent := model.node_at_depth(model.to_node(schema, doc), resolved, depth)
	index := resolved.path[depth].index
	return node, model.can_replace_children(schema, parent, index, index + 1, {node})
}

// Clear disallowed marks in document order. Deletions and newline replacements
// run right to left, so their ranges still address this input document.
clear_inline_steps :: proc(
	schema: model.Schema,
	doc: model.Document,
	pos: int,
	name: string,
	allocator := context.allocator,
) -> []Step {
	block, found := model.tree_node_at(doc, pos)
	if !found || block.markup.kind != .Open {
		return nil
	}
	rule := schema.nodes[name]
	steps := make([dynamic]Step, allocator)
	replacements := make([dynamic]Step, context.temp_allocator)
	is_code := .Code in rule.flags
	cursor := pos + 1
	for child in model.tree_children(block) {
		start := cursor
		end := start + child.size
		cursor = end
		child_name := child.markup.name if child.markup.kind != .Unit else "text"
		if !model.allows_child(rule, child_name) {
			append(&replacements, Replace_Step{from = start, to = end})
			continue
		}
		marks := model.token_marks(schema, child.markup)
		if .No_Marks in rule.flags {
			for mark in marks {
				append(&steps, Remove_Mark_Step{from = start, to = end, mark = mark})
			}
			marks = nil
		}
		if is_code || schema.linebreak != "" || child.markup.kind != .Unit {
			continue
		}
		units := model.tree_text_units(child)
		for at := 0; at < len(units); at += 1 {
			unit := units[at]
			if unit != '\n' && unit != '\r' {
				continue
			}
			after := at + 1
			if unit == '\r' && after < len(units) && units[after] == '\n' {
				after += 1
			}
			content := model.fragment_from_node({type = "text", text = " ", marks = marks}, allocator)
			append(&replacements, Replace_Step{from = start + at, to = start + after, slice = {content = content}})
			at = after - 1
		}
	}
	slice.reverse(replacements[:])
	append(&steps, ..replacements[:])
	return steps[:]
}

// Positions refer to the block before conversion. The caller maps each
// replacement through any earlier conversions in the same block.
linebreak_steps :: proc(
	doc: model.Document,
	pos: int,
	linebreak: string,
	to_text: bool,
	allocator := context.allocator,
) -> []Step {
	block, found := model.tree_node_at(doc, pos)
	if !found || block.markup.kind != .Open {
		return nil
	}
	steps := make([dynamic]Step, allocator)
	children := model.tree_children(block)
	cursor := pos + 1
	skip_leading_lf := false
	for child, idx in children {
		start := cursor
		cursor += child.size
		if to_text {
			if child.markup.kind == .Leaf && child.markup.name == linebreak {
				content := model.fragment_from_node({type = "text", text = "\n"}, allocator)
				append(&steps, Replace_Step{from = start, to = start + 1, slice = {content = content}})
			}
			continue
		}
		if child.markup.kind != .Unit {
			skip_leading_lf = false
			continue
		}
		units := model.tree_text_units(child)
		at := 0
		if skip_leading_lf && len(units) > 0 && units[0] == '\n' {
			at = 1
		}
		skip_leading_lf = false
		for ; at < len(units); at += 1 {
			unit := units[at]
			if unit != '\n' && unit != '\r' {
				continue
			}
			after := at + 1
			if unit == '\r' {
				if after < len(units) && units[after] == '\n' {
					after += 1
				} else if after == len(units) && idx + 1 < len(children) {
					next := children[idx + 1]
					next_units := model.tree_text_units(next)
					if next.markup.kind == .Unit && len(next_units) > 0 && next_units[0] == '\n' {
						after += 1
						skip_leading_lf = true
					}
				}
			}
			content := model.fragment_from_node({type = linebreak}, allocator)
			append(&steps, Replace_Step{from = start + at, to = start + after, slice = {content = content}})
			at = after - 1
		}
	}
	return steps[:]
}
