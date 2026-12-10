package commands

import "../model"
import editor "../state"
import "../transform"

Toggle_Options :: struct {
	include_whitespace: bool `json:"includeWhitespace"`,
	skip_atoms: bool,
	require_all: bool,
}

// Leave fully selected inline atoms' content alone, but include the atom
// boundaries: the mark may still apply to the atom itself.
@(private = "file")
Mark_Range :: struct {
	from, to: int,
}

@(private = "file")
is_markable_textblock :: proc(schema: model.Schema, name: string) -> bool {
	return model.is_textblock(schema, name) && !(.No_Marks in schema.nodes[name].flags)
}

@(private = "file")
has_markable_textblock :: proc(
	schema: model.Schema,
	node: ^model.Tree_Node,
	from, to: int,
	start := 0,
) -> bool {
	if node == nil || len(node.children) == 0 {
		return false
	}

	i := model.tree_child_index(node, max(0, from - start))
	for i < len(node.children) {
		at := start + model.tree_child_start(node, i)
		if at >= to {
			break
		}
		child := node.children[i]
		end := at + child.size
		if end > from && child.markup.kind == .Open {
			if is_markable_textblock(schema, child.value.type) {
				return true
			}
			if has_markable_textblock(schema, child, from, to, at + 1) {
				return true
			}
		}
		i += 1
	}
	return false
}

@(private = "file")
toggle_mark_ranges :: proc(
	state: editor.State,
	from, to: int,
	skip_atoms: bool,
	allocator := context.temp_allocator,
) -> []Mark_Range {
	ranges := make([dynamic]Mark_Range, allocator)
	start := from
	if skip_atoms {
		tokens := model.token_range(state.doc, from, to, context.temp_allocator)
		for i := 0; i < len(tokens); i += 1 {
			token := tokens[i]
			if token.kind != .Open ||
			   !model.inline_node(state.schema, token.name) ||
			   !(.Atom in state.schema.nodes[token.name].flags) {
				continue
			}
			pos := from + i
			end := model.after_node(state.doc, pos)
			if end <= to {
				append(&ranges, Mark_Range{start, pos + 1})
				start = end - 1
				i = end - 1 - from
			}
		}
	}
	if start < to {
		append(&ranges, Mark_Range{start, to})
	}

	return ranges[:]
}

@(private = "file")
token_has_mark_type :: proc(schema: model.Schema, token: model.Token, name: string, bit: u64) -> bool {
	if bit != 0 {
		return token.marks & bit != 0
	}
	for m in model.token_marks(schema, token) {
		if m.type == name {
			return true
		}
	}
	return false
}

toggle_mark :: proc(
	tr: ^editor.Transaction,
	name: string,
	attrs: model.Attrs = nil,
	options := Toggle_Options{},
) -> bool {
	state := tr.current
	rank := model.mark_rank(state.schema.mark_rules, {type = name})
	if rank < 0 {
		return false
	}

	specs := state.schema.mark_rules[rank].attributes
	for key in attrs {
		known := false
		for spec in specs {
			if spec.name == key {
				known = true
				break
			}
		}
		if !known {
			return false
		}
	}
	if !model.is_ok(model.validate_attrs(name, attrs, specs, context.temp_allocator)) {
		return false
	}

	from := editor.selection_from(state.selection)
	to := editor.selection_to(state.selection)
	root := model.tree_root(state.doc)
	top := root.value.type if root != nil else model.schema_top_node(state.schema)
	applicable := is_markable_textblock(state.schema, top)
	if !applicable {
		applicable = has_markable_textblock(state.schema, root, from, to)
	}
	if !applicable {
		return false
	}

	if from == to {
		current := editor.input_marks(state)
		has_type := false
		for m in current {
			if m.type == name {
				has_type = true
				break
			}
		}
		next_styles: []model.Mark
		if has_type {
			next_styles = current
			for m in current {
				if m.type == name {
					next_styles = model.remove_from_set(next_styles, m)
				}
			}
		} else {
			mark, err := model.create_mark(state.schema, name, attrs)
			if !model.is_ok(err) {
				return false
			}
			next_styles = model.add_to_set(state.schema.mark_rules, current, mark)
		}
		tr.current.stored_marks = editor.stored_marks_for(state.schema, next_styles)
		return true
	}

	mark, err := model.create_mark(state.schema, name, attrs, context.temp_allocator)
	if !model.is_ok(err) {
		return false
	}
	bit := model.mark_bit(state.schema, name)

	ranges := toggle_mark_ranges(state, from, to, options.skip_atoms, context.temp_allocator)
	has_marked, has_unmarked := false, false
	for span in ranges {
		for token in model.token_range(state.doc, span.from, span.to, context.temp_allocator) {
			if token.kind != .Unit && !(model.inline_node(state.schema, token.name) && token.kind != .Close) {
				continue
			}
			if token_has_mark_type(state.schema, token, name, bit) {
				has_marked = true
			} else if !whitespace_unit(token) {
				has_unmarked = true
			}
		}
	}

	add := has_unmarked if options.require_all else !has_marked
	stage := scratch_transaction(state)
	for span in ranges {
		start, end := span.from, span.to
		if add && !options.include_whitespace {
			for start < end && whitespace_unit(model.token_at(state.doc, start)) {
				start += 1
			}
			// Keep a whitespace-only selection intact.
			if start == end {
				start = span.from
			} else {
				for end > start && whitespace_unit(model.token_at(state.doc, end - 1)) {
					end -= 1
				}
			}
		}
		steps := transform.mark_steps(
			state.schema,
			stage.current.doc,
			start,
			end,
			mark,
			add,
			true,
			context.temp_allocator,
		)
		for step in steps {
			if !editor.add_step(&stage, step) {
				return false
			}
		}
	}

	editor.append_transaction(tr, stage)
	return true
}

@(private = "file")
whitespace_unit :: proc(token: model.Token) -> bool {
	if token.kind != .Unit {
		return false
	}
	switch token.unit {
	case 9 ..= 13, 32, 0xa0, 0x1680, 0x2000 ..= 0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000, 0xfeff:
		return true
	}
	return false
}
