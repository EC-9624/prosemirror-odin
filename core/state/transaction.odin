package state

import "../transform"

Meta_Value :: union {
	int,
	bool,
	string,
	^Transaction,
	rawptr,
}

Transaction :: struct {
	before, current: State,
	steps, inverses: [dynamic]transform.Step,
	maps: [dynamic]transform.Step_Map,
	metadata: map[string]Meta_Value,
}

transaction :: proc(state: State) -> Transaction {
	return {before = state, current = state}
}

@(private = "package")
scratch_transaction :: proc(state: State) -> Transaction {
	return {
		before = state,
		current = state,
		steps = make([dynamic]transform.Step, context.temp_allocator),
		inverses = make([dynamic]transform.Step, context.temp_allocator),
		maps = make([dynamic]transform.Step_Map, context.temp_allocator),
	}
}

set_meta :: proc(tr: ^Transaction, key: string, value: Meta_Value) {
	if tr.metadata == nil {
		tr.metadata = make(map[string]Meta_Value)
	}
	tr.metadata[key] = value
}

get_meta :: proc(tr: Transaction, key: string) -> (Meta_Value, bool) {
	value, ok := tr.metadata[key]
	return value, ok
}

// On failure the transaction is unchanged. On success it owns its copy of
// the step and records the inverse against the document *before* this edit.
add_step :: proc(tr: ^Transaction, step: transform.Step) -> bool {
	before := tr.current
	result, ok := transform.apply_step(before.schema, before.doc, step)
	if !ok {
		return false
	}

	// Publish the document, selection and undo information together.
	next := transaction(before)
	next.current.doc = result.doc
	if !map_selection_after_step(&next, before, result.mapping) {
		return false
	}
	owned := transform.clone_step(before.schema, step)
	inverse := transform.invert_step(before.schema, before.doc, owned, result.mapping)
	append(&tr.steps, owned)
	append(&tr.inverses, inverse)
	append(&tr.maps, result.mapping)
	tr.current = next.current
	return true
}

append_transaction :: proc(tr: ^Transaction, stage: Transaction) {
	append(&tr.steps, ..stage.steps[:])
	append(&tr.inverses, ..stage.inverses[:])
	append(&tr.maps, ..stage.maps[:])
	tr.current = stage.current
}

// A state snapshot is identified by its immutable document and selection.
// Callers replace their state only after the entire transaction succeeds.
@(private = "package")
matches_before :: proc(state: State, tr: Transaction) -> bool {
	before := tr.before
	same_document := state.doc.root == before.doc.root
	same_selection := state.selection == before.selection
	same_input_style := same_stored_marks(state.stored_marks, before.stored_marks)
	same_plugins := raw_data(state.plugins) == raw_data(before.plugins)
	// Empty transactions may be dispatched repeatedly. Each plugin reduces
	// the current field value; no document steps need to be rebased.
	if !same_plugins && len(tr.steps) == 0 && len(state.plugins) == len(before.plugins) {
		same_plugins = true
		for slot, i in state.plugins {
			if slot.spec.key != before.plugins[i].spec.key {
				same_plugins = false
				break
			}
		}
	}
	return same_document && same_selection && same_input_style && same_plugins
}

apply_transaction :: proc(state: State, tr: Transaction) -> (State, bool) {
	result, ok := apply_transactions(state, tr)
	return result.state, ok
}
