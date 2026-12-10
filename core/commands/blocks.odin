// Package commands implements standard ProseMirror editing commands: block
// type changes and wrapping, block splitting, lifting, sibling/edge joining,
// selection navigation, and mark toggling.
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
package commands

import "../model"
import editor "../state"
import "../transform"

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

set_block_type :: proc(tr: ^editor.Transaction, name: string, attrs: model.Attrs = nil) -> bool {
	sel := tr.current.selection
	return editor.set_block_range(tr, editor.selection_from(sel), editor.selection_to(sel), name, attrs)
}

// Wrap the selected block range in a single wrapper node (plus any intermediate
// wrappers required by the schema), keeping all selected blocks together inside
// one wrapper instance.
//
// For list containers (`bullet_list`, `ordered_list`, etc.), use
// `schema_list.wrap_blocks` (or `schema_list.wrap_in_list`), which inserts list
// items, splits each selected block into its own item, and handles nesting
// inside an existing list.
wrap_in :: proc(tr: ^editor.Transaction, name: string, attrs: model.Attrs = nil) -> bool {
	from, to, ok := editor.block_range(tr.current)
	if !ok {
		return false
	}
	wrappers, fits := transform.wrapping_for_range(
		tr.current.schema,
		tr.current.doc,
		from,
		to,
		name,
		attrs,
		context.temp_allocator,
	)
	return fits && editor.wrap_range(tr, from, to, wrappers)
}
