// Package state implements immutable ProseMirror editor state snapshots,
// selections, transactions, metadata, plugin lifecycles, and JSON state
// serialization.
//
// Key types: State, Selection (Text_Selection, Node_Selection, All_Selection),
// Stored_Marks, Transaction, Meta_Value, Plugin, Plugin_Slot, Applied, and
// Wire_State.
//
// Memory contract: committed states, transactions, steps, metadata, and
// retained plugin fields are allocated on context.allocator (typically a
// caller-managed arena); transient scratch buffers during dispatch, JSON
// encoding/decoding, and staged edits use context.temp_allocator.
package state

import "../model"
import "../transform"

Stored_Marks :: struct {
	bits: u64,
	styles: []model.Mark,
}

stored_marks_for :: proc(schema: model.Schema, marks: []model.Mark) -> Stored_Marks {
	bits: u64
	for mark in marks {
		bits |= model.mark_bit(schema, mark.type)
	}
	return {bits = bits, styles = marks}
}

State :: struct {
	schema: model.Schema,
	doc: model.Document,
	selection: Selection,
	stored_marks: Maybe(Stored_Marks),
	plugins: []Plugin_Slot,
}

create_state :: proc(schema: model.Schema, doc: model.Document, selection: Text_Selection) -> (State, bool) {
	if doc.root == nil {
		return {}, false
	}
	state := State {
		schema = schema,
		doc = doc,
		selection = selection,
	}
	if !text_position(state, selection.anchor) || !text_position(state, selection.head) {
		return {}, false
	}
	return state, true
}

@(private = "package")
same_stored_marks :: proc(a, b: Maybe(Stored_Marks)) -> bool {
	sa, has_a := a.?
	sb, has_b := b.?
	if has_a != has_b {
		return false
	}
	if !has_a {
		return true
	}
	return sa.bits == sb.bits && model.same_marks(sa.styles, sb.styles)
}

@(private = "package")
stored_marks_slice :: proc(schema: model.Schema, stored: Stored_Marks) -> []model.Mark {
	if len(stored.styles) > 0 {
		return stored.styles
	}
	return model.run_marks(schema, stored.bits)
}

// Non-inclusive marks (such as links) are inherited at a boundary only if the
// content on both sides carries an identical mark. Inclusive marks inherit
// from the preceding unit (or the following unit at the start of a block).
input_marks :: proc(state: State, allocator := context.allocator) -> []model.Mark {
	if stored, has := state.stored_marks.?; has {
		return stored_marks_slice(state.schema, stored)
	}
	sel, is_text := state.selection.(Text_Selection)
	if !is_text {
		return nil
	}
	from := min(sel.anchor, sel.head)
	to := max(sel.anchor, sel.head)
	main, other := model.token_at(state.doc, from), model.token_at(state.doc, to)
	if from == to {
		if from > 0 && model.token_at(state.doc, from - 1).kind == .Unit {
			main = model.token_at(state.doc, from - 1)
		} else {
			other = {}
		}
	}
	return shared_marks(state.schema, main, other, allocator)
}

@(private = "file")
shared_marks :: proc(
	schema: model.Schema,
	main, other: model.Token,
	allocator := context.allocator,
) -> []model.Mark {
	if main.kind != .Unit {
		return nil
	}
	main_marks := model.token_marks(schema, main)
	if len(main_marks) == 0 {
		return nil
	}
	other_marks: []model.Mark
	if other.kind == .Unit {
		other_marks = model.token_marks(schema, other)
	}
	active := main_marks
	for mark in main_marks {
		rank := model.mark_rank(schema.mark_rules, mark)
		if rank >= 0 && schema.mark_rules[rank].noninclusive && !model.has_mark(other_marks, mark) {
			active = model.remove_from_set(active, mark, allocator)
		}
	}
	return active
}

marks_for_input :: proc(state: State) -> u64 {
	bits: u64
	for mark in input_marks(state, context.temp_allocator) {
		bits |= model.mark_bit(state.schema, mark.type)
	}
	return bits
}

replace_selection :: proc(tr: ^Transaction, s: model.Slice) -> bool {
	before := tr.current
	from := selection_from(before.selection)
	to := selection_to(before.selection)
	empty := len(s.content) == 0
	if empty && selection_empty(before.selection) {
		preserve_deleted_marks(tr, before, from)
		return true
	}
	step, ok := transform.fit_replacement(tr.current.schema, tr.current.doc, from, to, s)
	if !ok {
		return false
	}
	if step == nil {
		return true
	}
	if !add_step(tr, step) {
		return false
	}
	last := s.content
	bias := 1
	for _ in 0 ..< s.open_end {
		if len(last) == 0 {
			break
		}
		parent := last[len(last) - 1]
		last = parent.content
		if len(last) == 0 && model.is_textblock(tr.current.schema, parent.type) {
			bias = -1
		}
	}
	if len(last) > 0 && model.inline_node(tr.current.schema, last[len(last) - 1].type) {
		bias = -1
	}
	if len(tr.maps) > 0 && len(tr.maps[len(tr.maps) - 1].ranges) > 0 {
		r := tr.maps[len(tr.maps) - 1].ranges[0]
		if !select_near(tr, r.start + r.new_size, bias) {
			return false
		}
	}
	if empty {
		preserve_deleted_marks(tr, before, from)
	}
	return true
}

replace_selection_with :: proc(tr: ^Transaction, node: model.Node, inherit := true) -> bool {
	n := node
	state := tr.current
	if inherit && model.inline_node(state.schema, n.type) {
		n.marks = input_marks(state)
	}
	step, ok := transform.replace_range_with(
		state.schema,
		state.doc,
		selection_from(state.selection),
		selection_to(state.selection),
		n,
	)
	if !ok || step == nil {
		return ok
	}
	if !add_step(tr, step) {
		return false
	}
	if len(tr.maps) == 0 || len(tr.maps[len(tr.maps) - 1].ranges) == 0 {
		return true
	}
	r := tr.maps[len(tr.maps) - 1].ranges[0]
	return select_near(tr, r.start + r.new_size, -1 if model.inline_node(state.schema, n.type) else 1)
}

insert_text_at :: proc(tr: ^Transaction, from, to: int, text: string) -> bool {
	state := tr.current
	size := model.document_size(state.doc)
	if from < 0 || to < from || to > size {
		return false
	}
	s: model.Slice
	if text != "" {
		style := state
		style.selection = Text_Selection{from, to}
		marks: []model.Mark
		if from < size && to < size {
			marks = input_marks(style)
		}
		s.content = {{type = "text", text = text, marks = marks}}
	}
	step, ok := transform.fit_replacement(state.schema, state.doc, from, to, s)
	if !ok || step == nil {
		return ok
	}
	if !add_step(tr, step) {
		return false
	}
	end := selection_to(tr.current.selection)
	if text != "" && !selection_empty(tr.current.selection) && end == from + model.fragment_size(s.content) {
		return select_near(tr, end)
	}
	return true
}

@(private = "file")
preserve_deleted_marks :: proc(tr: ^Transaction, before: State, from: int) {
	sel, is_text := before.selection.(Text_Selection)
	if !is_text || model.token_at(before.doc, from).kind != .Unit {
		return
	}
	to := max(sel.anchor, sel.head)
	marks := shared_marks(before.schema, model.token_at(before.doc, from), model.token_at(before.doc, to))
	current := input_marks(tr.current, context.temp_allocator)
	if !model.same_marks(marks, current) {
		tr.current.stored_marks = stored_marks_for(before.schema, marks)
	}
}

insert_text :: proc(tr: ^Transaction, text: string) -> bool {
	s: model.Slice
	if text != "" {
		s.content = {
			model.Node{type = "text", text = text, marks = input_marks(tr.current)},
		}
	}
	return replace_selection(tr, s)
}
