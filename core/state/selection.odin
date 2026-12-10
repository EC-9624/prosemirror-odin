package state

import "../model"
import "../transform"

Text_Selection :: struct {
	anchor, head: int,
}

Node_Selection :: struct {
	pos, end: int,
}

All_Selection :: struct {
	end: int,
}

Selection :: union #no_nil {
	Text_Selection,
	Node_Selection,
	All_Selection,
}

text_selection :: proc(anchor, head: int) -> Selection {
	return Text_Selection{anchor, head}
}

node_selection :: proc(pos: int, end := 0) -> Selection {
	return Node_Selection{pos, end}
}

all_selection :: proc(end := 0) -> Selection {
	return All_Selection{end}
}

selection_anchor :: proc(sel: Selection) -> int {
	switch s in sel {
	case Text_Selection:
		return s.anchor
	case Node_Selection:
		return s.pos
	case All_Selection:
		return 0
	}
	return 0
}

selection_head :: proc(sel: Selection) -> int {
	switch s in sel {
	case Text_Selection:
		return s.head
	case Node_Selection:
		return s.end
	case All_Selection:
		return s.end
	}
	return 0
}

selection_from :: proc(sel: Selection) -> int {
	switch s in sel {
	case Text_Selection:
		return min(s.anchor, s.head)
	case Node_Selection:
		return s.pos
	case All_Selection:
		return 0
	}
	return 0
}

selection_to :: proc(sel: Selection) -> int {
	switch s in sel {
	case Text_Selection:
		return max(s.anchor, s.head)
	case Node_Selection:
		return s.end
	case All_Selection:
		return s.end
	}
	return 0
}

selection_empty :: proc(sel: Selection) -> bool {
	switch s in sel {
	case Text_Selection:
		return s.anchor == s.head
	case Node_Selection:
		return s.pos == s.end
	case All_Selection:
		return s.end == 0
	}
	return true
}

block_range :: proc(state: State) -> (from, to: int, ok: bool) {
	switch s in state.selection {
	case All_Selection:
		return 0, model.document_size(state.doc), true
	case Node_Selection:
		return s.pos, s.end, true
	case Text_Selection:
		blocks, found := model.block_range_between(state.schema, state.doc, s.anchor, s.head)
		return blocks.start, blocks.end, found
	}
	return 0, 0, false
}

text_position :: proc(state: State, pos: int) -> bool {
	if !model.scalar_boundary(state.doc, pos) {
		return false
	}
	path := model.resolve_path(state.doc, pos, context.temp_allocator) or_return
	if len(path) == 0 {
		return false
	}
	return model.is_textblock(state.schema, model.token_at(state.doc, path[len(path) - 1]).name)
}

set_selection :: proc(tr: ^Transaction, selection: Text_Selection) -> bool {
	if !text_position(tr.current, selection.anchor) || !text_position(tr.current, selection.head) {
		return false
	}
	tr.current.selection = selection
	tr.current.stored_marks = nil
	return true
}

select_node :: proc(tr: ^Transaction, pos: int) -> bool {
	doc := tr.current.doc
	if pos < 0 || pos >= model.document_size(doc) {
		return false
	}
	kind := model.token_at(doc, pos).kind
	if kind != .Open && kind != .Leaf {
		return false
	}
	tr.current.selection = Node_Selection {
		pos = pos,
		end = model.after_node(doc, pos),
	}
	tr.current.stored_marks = nil
	return true
}

select_all :: proc(tr: ^Transaction) -> bool {
	tr.current.selection = All_Selection {
		end = model.document_size(tr.current.doc),
	}
	tr.current.stored_marks = nil
	return true
}

near_text :: proc(state: State, pos: int, bias := 1) -> (int, bool) {
	if text_position(state, pos) {
		return pos, true
	}
	if bias < 0 {
		for i := pos - 1; i >= 0; i -= 1 {
			if text_position(state, i) {
				return i, true
			}
		}
	}
	size := model.document_size(state.doc)
	for i := pos + 1; i <= size; i += 1 {
		if text_position(state, i) {
			return i, true
		}
	}
	for i := pos - 1; i >= 0; i -= 1 {
		if text_position(state, i) {
			return i, true
		}
	}
	return 0, false
}

// Search in document order so an adjacent selectable leaf is not skipped
// for a farther textblock. Inline hard breaks are never node selections.
select_near :: proc(tr: ^Transaction, pos: int, bias := 1) -> bool {
	doc := tr.current.doc
	size := model.document_size(doc)
	directions := [2]int{bias, -bias}
	for dir in directions {
		for at := pos; at >= 0 && at <= size; at += dir {
			if text_position(tr.current, at) {
				return set_selection(tr, {at, at})
			}
			i := at if dir > 0 else at - 1
			if i >= 0 && i < size {
				tok := model.token_at(doc, i)
				flags := tr.current.schema.nodes[tok.name].flags
				if tok.kind == .Leaf && flags & {.Linebreak, .Non_Selectable} == {} {
					return select_node(tr, i)
				}
			}
		}
	}
	return select_all(tr)
}

select_between :: proc(tr: ^Transaction, anchor, head: int, bias := 0) -> bool {
	dir := bias
	if dir == 0 || anchor != head {
		dir = 1 if anchor >= head else -1
	}
	h, found_h := near_text(tr.current, head, dir)
	if !found_h {
		return select_near(tr, head, dir)
	}
	a := anchor
	if !text_position(tr.current, a) {
		if anchor == head {
			a = h
		} else {
			near_a, found_a := near_text(tr.current, anchor, -dir)
			a = near_a if found_a && (near_a < h) == (anchor < head) else h
		}
	}
	return set_selection(tr, {a, h})
}

@(private = "package")
map_selection_after_step :: proc(next: ^Transaction, before: State, mapping: transform.Step_Map) -> bool {
	switch sel in before.selection {
	case All_Selection:
		return select_all(next)
	case Node_Selection:
		anchor := transform.map_result(mapping, sel.pos)
		if !anchor.deleted && select_node(next, anchor.pos) {
			return true
		}
		// The selected node is gone. Prefer a selection at its former boundary.
		return select_near(next, anchor.pos)
	case Text_Selection:
		head := transform.map_pos(mapping, sel.head)
		if !text_position(next.current, head) {
			return select_near(next, head)
		}
		anchor, found := near_text(next.current, transform.map_pos(mapping, sel.anchor))
		if !found {
			return select_near(next, head)
		}
		return set_selection(next, {anchor, head})
	}
	return false
}
