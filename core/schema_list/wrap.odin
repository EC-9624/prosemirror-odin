package schema_list

import "../model"
import editor "../state"
import "../transform"

// A list wrapper accepts only non-textblock container items (such as
// list_item or task_item) rather than direct textblocks/blocks.
@(private = "file")
is_list_wrapper :: proc(schema: model.Schema, name: string) -> bool {
	rule, known := schema.nodes[name]
	if !known || .Leaf in rule.flags || model.is_textblock(schema, name) || len(rule.children) == 0 {
		return false
	}
	for child in rule.children {
		child_rule, child_ok := schema.nodes[child]
		if !child_ok ||
		   child == name ||
		   .Leaf in child_rule.flags ||
		   model.inline_node(schema, child) ||
		   model.is_textblock(schema, child) ||
		   len(child_rule.children) == 0 {
			return false
		}
	}
	return true
}

// Wrap the selected block range in `wrapper` with list-aware semantics.
//
// Unlike `commands.wrap_in` (which places the entire range inside a single
// wrapper instance), when `wrapper` is a list container (accepting only
// non-textblock container items such as `list_item`), `wrap_blocks` resolves
// both outer and inner schema wrappers, nests into an existing surrounding list
// when wrapping at the start of a list item, and splits each selected block
// into its own list item. Non-list wrappers fall back to a single
// `Replace_Around_Step` wrap.
wrap_blocks :: proc(tr: ^editor.Transaction, wrapper: string) -> bool {
	from, to, ok := editor.block_range(tr.current)
	if !ok {
		return false
	}

	is_list := is_list_wrapper(tr.current.schema, wrapper)
	start := from
	outside, inside: []string
	if is_list {
		p := model.resolve(tr.current.doc, from, context.temp_allocator) or_return
		if len(p.path) == 0 {
			return false
		}
		root := model.to_node(tr.current.schema, tr.current.doc)
		d := len(p.path) - 1
		parent := model.node_at_depth(root, p, d)
		first := p.path[d].index
		if first >= len(parent.content) {
			return false
		}

		outer_parent := parent
		index := first
		if d >= 2 && model.compatible(tr.current.schema, p.path[d - 1].type, wrapper) && first == 0 {
			if p.path[d - 1].index == 0 {
				return false
			}
			start -= 2
			to = p.path[d].end
			other := model.resolve(tr.current.doc, start, context.temp_allocator) or_return
			if d >= len(other.path) {
				return false
			}
			outer_parent = model.node_at_depth(root, other, d)
			index = other.path[d].index
		}

		valid, fits: bool
		outside, valid = transform.find_wrappers(
			tr.current.schema,
			model.parent_after(tr.current.schema, outer_parent.type, outer_parent.content[:index], context.temp_allocator),
			wrapper,
			context.temp_allocator,
		)
		if !valid {
			return false
		}
		inside, fits = transform.find_wrappers(
			tr.current.schema,
			model.parent_after(tr.current.schema, wrapper, nil, context.temp_allocator),
			parent.content[first].type,
			context.temp_allocator,
		)
		if !fits {
			return false
		}
	}

	stage := scratch_transaction(tr.current)
	content := model.Node {
		type = wrapper,
		attrs = default_attrs(tr.current.schema, wrapper),
	}
	depth := 1
	split_depth := 0

	if is_list {
		for i := len(inside) - 1; i >= 0; i -= 1 {
			wrapped := make([]model.Node, 1, context.temp_allocator)
			wrapped[0] = {
				type = inside[i],
				attrs = default_attrs(tr.current.schema, inside[i]),
				content = content.content,
			}
			content.content = wrapped
		}
		for i := len(outside) - 1; i >= 0; i -= 1 {
			wrapped := make([]model.Node, 1, context.temp_allocator)
			wrapped[0] = content
			content = model.Node {
				type = outside[i],
				attrs = default_attrs(tr.current.schema, outside[i]),
				content = wrapped,
			}
		}
		depth = len(outside) + 1 + len(inside)
		split_depth = len(inside)
	}

	step := transform.Replace_Around_Step {
		from = start,
		to = to,
		gap_from = from,
		gap_to = to,
		insert = depth,
		slice = {content = {content}},
		structure = true,
	}
	if !editor.add_step(&stage, step) {
		return false
	}

	if is_list {
		mapped := start + depth
		for i := from; i < to; {
			end := model.after_node(tr.current.doc, i)
			mapped += end - i
			if end < to && split_depth > 0 {
				if editor.split_at(&stage, mapped, split_depth) {
					mapped += 2 * split_depth
				}
			}
			i = end
		}
	}

	editor.append_transaction(tr, stage)
	return true
}

// Alias for `wrap_blocks` matching ProseMirror's `wrapInList` naming.
wrap_in_list :: wrap_blocks
