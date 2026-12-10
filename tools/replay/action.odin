package replay

import "pm:commands"
import "pm:history"
import "pm:model"
import "pm:schema_list"
import "pm:state"
import "pm:transform"

Action :: struct {
	kind, text, name: string,
	anchor, head: int,
	step: transform.Wire_Step,
	slice: model.Slice,
	group: bool,
	attrs: model.Attrs,
	item_types: []string `json:"itemTypes"`,
	join_types: []string `json:"joinTypes"`,
	options: commands.Toggle_Options,
}

run :: proc(current: state.State, hist: ^history.History, action: Action) -> (state.Transaction, bool) {
	tr := state.transaction(current)
	handled := false
	switch action.kind {
	case "insert":
		handled = state.insert_text(&tr, action.text)
	case "insertAt":
		handled = state.insert_text_at(&tr, action.anchor, action.head, action.text)
	case "replaceWith":
		if len(action.slice.content) == 1 {
			handled = state.replace_selection_with(&tr, action.slice.content[0])
		}
	case "paste":
		handled = state.replace_selection(&tr, action.slice)

	case "select":
		handled = state.set_selection(&tr, {action.anchor, action.head})
	case "selectNode":
		handled = state.select_node(&tr, action.anchor)
	case "selectAll":
		handled = state.select_all(&tr)
	case "selectParentNode":
		handled = commands.select_parent(&tr)
	case "selectNodeBackward":
		handled = commands.select_adjacent(&tr, -1)
	case "selectNodeForward":
		handled = commands.select_adjacent(&tr, 1)
	case "selectTextblockStart":
		handled = commands.select_textblock_edge(&tr, -1)
	case "selectTextblockEnd":
		handled = commands.select_textblock_edge(&tr, 1)

	case "heading2":
		attrs := make(model.Attrs)
		attrs["level"] = 2
		handled = commands.set_block_type(&tr, "heading", attrs)
	case "paragraph":
		handled = commands.set_block_type(&tr, "paragraph")
	case "setBlockType":
		handled = commands.set_block_type(&tr, action.name, action.attrs)
	case "split":
		handled = commands.split_block(&tr)
	case "splitBlockAs", "splitBlockKeepMarks":
		next_block := model.Node {
			type = action.name,
			attrs = action.attrs,
		}
		keep_marks := action.kind == "splitBlockKeepMarks"
		handled = commands.split_block(&tr, next_block, keep_marks)
	case "liftEmptyBlock":
		handled = commands.lift_empty_block(&tr)
	case "createParagraphNear":
		handled = commands.create_paragraph_near(&tr)
	case "lift":
		handled = commands.lift_blocks(&tr)

	case "join":
		handled = commands.join_backward(&tr)
	case "joinForward":
		handled = commands.join_at_edge(&tr, 1)
	case "joinTextblockBackward":
		handled = commands.join_textblocks(&tr, -1)
	case "joinTextblockForward":
		handled = commands.join_textblocks(&tr, 1)
	case "joinUp":
		handled = commands.join_sibling(&tr, -1)
	case "joinDown":
		handled = commands.join_sibling(&tr, 1)

	case "sinkListItem":
		handled = schema_list.sink_list_item(&tr, action.item_types)
	case "liftListItem":
		handled = schema_list.lift_list_item(&tr, action.item_types)
	case "splitItem":
		handled = schema_list.split_list_item(&tr, action.item_types, action.attrs)
	case "list":
		handled = schema_list.wrap_blocks(&tr, "bullet_list")
	case "orderedList":
		handled = schema_list.wrap_blocks(&tr, "ordered_list")
	case "quote":
		handled = schema_list.wrap_blocks(&tr, "blockquote")
	case "wrap":
		handled = commands.wrap_in(&tr, action.name, action.attrs)

	case "mark":
		attrs := action.attrs
		if attrs == nil && action.name == "link" {
			attrs = make(model.Attrs, context.temp_allocator)
			attrs["href"] = action.text
		}
		handled = commands.toggle_mark(&tr, action.name, attrs, action.options)
	case "replay":
		if step, ok := transform.step_from_wire(action.step); ok {
			handled = state.add_step(&tr, step)
		}
	case "undo", "redo":
		return history.history_transaction(hist, current, action.kind == "redo")
	}
	if handled && len(action.join_types) > 0 {
		commands.auto_join(&tr, action.join_types)
	}
	return tr, handled
}
