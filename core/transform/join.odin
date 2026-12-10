package transform

import "../model"

// prepare_at opens the right-hand block before the cut. breaks_after opens
// the surviving block after it. A structural join may need neither phase.
Join_Edit :: struct {
	step: Step,
	destination: string,
	prepare_at, breaks_after: Maybe(int),
	to_text_before: bool,
}

join_edit :: proc(schema: model.Schema, doc: model.Document, cut, depth: int) -> (Join_Edit, bool) {
	if depth <= 0 || cut < depth || cut > model.document_size(doc) - depth {
		return {}, false
	}
	from, to := cut - depth, cut + depth
	destination := model.token_at(doc, from).name
	edit := Join_Edit {
		step = Replace_Step{from = from, to = to, structure = true},
		destination = destination,
	}
	if !model.is_textblock(schema, destination) {
		return edit, true
	}
	conversion := block_break_conversion(schema, destination)
	if model.token_at(doc, to - 1).kind == .Open {
		edit.prepare_at = to - 1
		// A code block accepts text, so convert break nodes before removing
		// the boundary that separates them from their new parent.
		edit.to_text_before = conversion == .To_Text_Before
	}
	if conversion == .To_Nodes_After {
		// In the other direction, convert newlines in the *joined* block.
		// Its opening token is to the left of the cut and has not moved.
		if path, ok := model.resolve_path(doc, from, context.temp_allocator); ok && len(path) > 0 {
			edit.breaks_after = path[len(path) - 1]
		}
	}
	return edit, true
}
