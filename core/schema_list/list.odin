// Package schema_list implements ProseMirror list editing commands: wrapping
// block ranges into lists (`wrap_blocks` / `wrap_in_list`), sinking and
// lifting list items, and splitting regular or empty nested list items.
//
// Command convention: every command mutates a caller-provided
// `tr: ^state.Transaction` and returns `bool` reporting whether it applied.
// Multi-step commands stage edits on a scratch transaction and append them to
// `tr` only after every step succeeds, leaving `tr` unchanged on rejection.
//
// Memory contract: committed document and step updates live on
// `context.allocator` (typically a caller-managed arena); transient resolution
// paths, wrapper slices, and staged transaction buffers use
// `context.temp_allocator`.
package schema_list

import "../model"
import editor "../state"
import "../transform"
import "core:slice"

@(private = "package")
scratch_transaction :: proc(state: editor.State) -> editor.Transaction {
	return {
		before = state,
		current = state,
		steps = make([dynamic]transform.Step, context.temp_allocator),
		inverses = make([dynamic]transform.Step, context.temp_allocator),
		maps = make([dynamic]transform.Step_Map, context.temp_allocator),
	}
}

@(private = "package")
default_attrs :: proc(schema: model.Schema, name: string) -> model.Attrs {
	attrs := schema.nodes[name].default_attrs
	return attrs if len(attrs) > 0 else nil
}

@(private = "file")
is_item :: proc(item_types: []string, name: string) -> bool {
	return name == "list_item" if item_types == nil else slice.contains(item_types, name)
}

@(private = "file")
List_Range :: struct {
	list: model.Node,
	from, to, first, last: int, // item boundaries, then the half-open child indices
	start, end: int, // list content boundaries
	nested: bool,
}

@(private = "file")
selected_items :: proc(state: editor.State, item_types: []string = nil) -> (items: List_Range, ok: bool) {
	a := model.resolve(state.doc, editor.selection_from(state.selection), context.temp_allocator) or_return
	b := model.resolve(state.doc, editor.selection_to(state.selection), context.temp_allocator) or_return
	root := model.to_node(state.schema, state.doc)
	for d := min(len(a.path), len(b.path)) - 1; d > 0; d -= 1 {
		frame := a.path[d]
		if frame.start != b.path[d].start {
			continue
		}
		list := model.node_at_depth(root, a, d)
		if len(list.content) == 0 || !is_item(item_types, list.content[0].type) {
			continue
		}
		first, last := frame.index, model.index_after(b, d)
		if first >= last {
			return {}, false
		}
		start := frame.start + model.fragment_size(list.content[:first])
		return {
				list,
				start,
				start + model.fragment_size(list.content[first:last]),
				first,
				last,
				frame.start,
				frame.end,
				is_item(item_types, a.path[d - 1].type),
			},
			true
	}
	return {}, false
}

sink_list_item :: proc(tr: ^editor.Transaction, item_types: []string = nil) -> bool {
	r, ok := selected_items(tr.current, item_types)
	if !ok || r.first == 0 {
		return false
	}
	before := r.list.content[r.first - 1]
	if !is_item(item_types, before.type) {
		return false
	}
	list := model.Node {
		type = r.list.type,
		attrs = default_attrs(tr.current.schema, r.list.type),
	}
	depth := 1
	if len(before.content) > 0 && before.content[len(before.content) - 1].type == list.type {
		inner := before.content[len(before.content) - 1]
		if len(inner.content) == 0 {
			return false
		}
		name := inner.content[len(inner.content) - 1].type
		list.content = {{type = name, attrs = default_attrs(tr.current.schema, name)}}
		depth = 3
	}
	return editor.add_step(
		tr,
		transform.Replace_Around_Step {
			from = r.from - depth,
			to = r.to,
			gap_from = r.from,
			gap_to = r.to,
			slice = {
				content = {
					{
						type = before.type,
						attrs = default_attrs(tr.current.schema, before.type),
						content = {list},
					},
				},
				open_start = depth,
			},
			insert = 1,
			structure = true,
		},
	)
}

lift_list_item :: proc(tr: ^editor.Transaction, item_types: []string = nil) -> bool {
	r, ok := selected_items(tr.current, item_types)
	if !ok {
		return false
	}

	stage := scratch_transaction(tr.current)
	wrapper := model.Node {
		type = r.list.type,
		attrs = r.list.attrs,
	}
	end := r.to

	if r.nested {
		if end < r.end {
			name := r.list.content[r.last - 1].type
			if !editor.add_step(
				&stage,
				transform.Replace_Around_Step {
					from = end - 1,
					to = r.end,
					gap_from = end,
					gap_to = r.end,
					slice = {
						content = {
							{
								type = name,
								attrs = default_attrs(tr.current.schema, name),
								content = {wrapper},
							},
						},
						open_start = 1,
					},
					insert = 1,
					structure = true,
				},
			) {
				return false
			}
			end = transform.map_through(stage.maps[:], r.end)
		}

		if !editor.lift_range(&stage, r.from, end) {
			return false
		}

		cut := transform.map_through(stage.maps[:], r.to, -1) - 1
		doc := stage.current.doc
		if cut > 0 && cut < model.document_size(doc) {
			left_tok := model.token_at(doc, cut - 1)
			right_tok := model.token_at(doc, cut)
			if left_tok.kind == .Close && right_tok.kind == .Open && left_tok.name == right_tok.name {
				editor.join_boundary(&stage, cut)
			}
		}
	} else {
		pos := end
		for i := r.last - 1; i > r.first; i -= 1 {
			pos -= model.node_size(r.list.content[i])
			if !editor.add_step(&stage, transform.Replace_Step{from = pos - 1, to = pos + 1}) {
				return false
			}
		}

		end = transform.map_through(stage.maps[:], end)
		left, right := int(r.from > r.start), int(r.to < r.end)
		content := make([]model.Node, left + right, context.temp_allocator)
		for &node in content {
			node = wrapper
		}
		if !editor.add_step(
			&stage,
			transform.Replace_Around_Step {
				from = r.from - 1 + left,
				to = end + 1 - right,
				gap_from = r.from + 1,
				gap_to = end - 1,
				slice = {content = content, open_start = left, open_end = right},
				insert = left,
			},
		) {
			return false
		}
	}

	editor.append_transaction(tr, stage)
	return true
}

split_list_item :: proc(
	tr: ^editor.Transaction,
	item_types: []string = nil,
	attrs: model.Attrs = nil,
) -> bool {
	state := tr.current
	from := editor.selection_from(state.selection)
	to := editor.selection_to(state.selection)
	left := model.resolve_path(state.doc, from, context.temp_allocator) or_return
	right := model.resolve_path(state.doc, to, context.temp_allocator) or_return
	if len(left) < 2 || len(right) != len(left) || left[len(left) - 1] != right[len(right) - 1] {
		return false
	}
	item := left[len(left) - 2]
	item_name := model.token_at(state.doc, item).name
	if !is_item(item_types, item_name) {
		return false
	}
	block := left[len(left) - 1]
	if model.after_node(state.doc, block) == block + 2 && model.after_node(state.doc, item) == block + 3 {
		return split_empty_nested_item(tr, from, item_types)
	}
	stage := scratch_transaction(state)
	after: [2]model.Node
	if attrs != nil {
		after[0] = {
			type = item_name,
			attrs = attrs,
		}
	}
	if to == model.after_node(state.doc, block) - 1 {
		after[1].type = transform.default_block(state.schema, {type = item_name}, 0)
	}
	if !editor.replace_selection(&stage, {}) ||
	   !transform.can_split(state.schema, stage.current.doc, from, 2, after[:]) ||
	   !editor.split_as(&stage, from, 2, after[:]) {
		return false
	}
	editor.append_transaction(tr, stage)
	return true
}

// At the end of a nested list, upstream splits its containing item. Keep
// the prefix wrappers and let the transform fitter reattach any later blocks.
@(private = "file")
split_empty_nested_item :: proc(tr: ^editor.Transaction, pos: int, item_types: []string = nil) -> bool {
	state := tr.current
	p := model.resolve(state.doc, pos, context.temp_allocator) or_return
	d := len(p.path) - 1
	if d < 4 || !is_item(item_types, p.path[d - 3].type) {
		return false
	}
	root := model.to_node(state.schema, state.doc)
	list := model.node_at_depth(root, p, d - 2)
	if p.path[d - 2].index != len(list.content) - 1 {
		return false
	}

	before := 3
	if p.path[d - 1].index > 0 {
		before = 1
	} else if p.path[d - 2].index > 0 {
		before = 2
	}

	outer := model.node_at_depth(root, p, d - 3)
	after := 3
	if p.path[d - 1].index + 1 < len(list.content) {
		after = 1
	} else if p.path[d - 2].index + 1 < len(outer.content) {
		after = 2
	}

	wrap: []model.Node
	for depth := d - before; depth >= d - 3; depth -= 1 {
		token := model.token_at(state.doc, p.path[depth].start - 1)
		parent := make([]model.Node, 1, context.temp_allocator)
		parent[0] = {
			type = token.name,
			attrs = token.attrs,
			content = wrap,
		}
		wrap = parent
	}

	item, valid := model.default_node(state.schema, outer.type, nil)
	if !valid {
		return false
	}
	slice := model.Slice {
		content = {wrap[0], item},
		open_start = 4 - before,
	}

	start := p.path[d - before + 1].start - 1
	left := model.resolve(state.doc, start, context.temp_allocator) or_return
	right := model.resolve(state.doc, p.path[d - after].end + 1, context.temp_allocator) or_return
	step, fits := transform.fit_step(state.schema, state.doc, root, left, right, slice)
	stage := scratch_transaction(state)
	if !fits || !editor.add_step(&stage, step) {
		return false
	}

	for token, i in model.token_range(stage.current.doc, start, model.document_size(stage.current.doc), context.temp_allocator) {
		if token.kind != .Open || !model.is_textblock(state.schema, token.name) {
			continue
		}
		caret := start + i + 1
		if model.token_at(stage.current.doc, caret).kind == .Close {
			if !editor.set_selection(&stage, {caret, caret}) {
				return false
			}
			break
		}
	}

	editor.append_transaction(tr, stage)
	return true
}
