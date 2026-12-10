package commands

import "../model"
import editor "../state"

select_adjacent :: proc(tr: ^editor.Transaction, dir: int) -> bool {
	cut, ok := edge_cut(tr.current, dir)
	if !ok || cut < 0 {
		return false
	}
	if dir > 0 {
		return editor.select_node(tr, cut)
	}
	if cut == 0 {
		return false
	}
	if model.token_at(tr.current.doc, cut - 1).kind == .Leaf {
		return editor.select_node(tr, cut - 1)
	}
	path := model.resolve_path(tr.current.doc, cut - 1, context.temp_allocator) or_return
	return len(path) > 0 && editor.select_node(tr, path[len(path) - 1])
}

select_parent :: proc(tr: ^editor.Transaction) -> bool {
	sel := tr.current.selection
	from, to := editor.selection_from(sel), editor.selection_to(sel)
	p := model.resolve(tr.current.doc, from, context.temp_allocator) or_return
	for d := len(p.path) - 1; d > 0; d -= 1 {
		if to <= p.path[d].end {
			return editor.select_node(tr, p.path[d].start - 1)
		}
	}
	return false
}

select_textblock_edge :: proc(tr: ^editor.Transaction, dir: int) -> bool {
	sel := tr.current.selection
	pos := editor.selection_from(sel) if dir < 0 else editor.selection_to(sel)
	p := model.resolve(tr.current.doc, pos, context.temp_allocator) or_return
	if len(p.path) == 0 {
		return false
	}
	block := p.path[len(p.path) - 1]
	if !model.is_textblock(tr.current.schema, block.type) {
		return false
	}
	pos = block.start if dir < 0 else block.end
	return editor.set_selection(tr, {pos, pos})
}
