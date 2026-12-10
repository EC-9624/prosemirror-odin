package commands

import "../model"
import editor "../state"
import "../transform"

lift_blocks :: proc(tr: ^editor.Transaction) -> bool {
	from, to, ok := editor.block_range(tr.current)
	return ok && editor.lift_range(tr, from, to)
}

lift_empty_block :: proc(tr: ^editor.Transaction) -> bool {
	state := tr.current
	sel, is_text := state.selection.(editor.Text_Selection)
	if !is_text || sel.anchor != sel.head {
		return false
	}
	p := model.resolve(state.doc, sel.head, context.temp_allocator) or_return
	d := len(p.path) - 1
	if d <= 0 || p.path[d].start != p.path[d].end {
		return false
	}
	start := p.path[d].start - 1
	if d > 1 &&
	   p.path[d].end + 1 != p.path[d - 1].end &&
	   transform.can_split(state.schema, state.doc, start, 1, nil) {
		return editor.split_at(tr, start, 1)
	}
	return editor.lift_range(tr, start, p.path[d].end + 1)
}
