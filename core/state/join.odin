package state

import "../transform"

join_boundary :: proc(tr: ^Transaction, cut: int) -> bool {
	return join_depth(tr, cut, 1)
}

join_depth :: proc(tr: ^Transaction, cut, depth: int) -> bool {
	edit, ok := transform.join_edit(tr.current.schema, tr.current.doc, cut, depth)
	if !ok {
		return false
	}
	stage := scratch_transaction(tr.current)
	if pos, prepare := edit.prepare_at.?; prepare {
		if edit.to_text_before && !apply_break_conversions(&stage, pos, true) {
			return false
		}
		if !apply_inline_cleanup(&stage, pos, edit.destination) {
			return false
		}
	}
	if !add_step(&stage, edit.step) {
		return false
	}
	if pos, convert := edit.breaks_after.?; convert && !apply_break_conversions(&stage, pos, false) {
		return false
	}
	append_transaction(tr, stage)
	return true
}
