#+feature dynamic-literals
package history_tests

import b "../builders"
import pm_history "pm:history"
import "pm:model"
import pm_state "pm:state"
import "pm:transform"
import "core:testing"

// Upstream: history/test/test-history.ts

// Case: history / enables undo
@(test)
history_enables_undo :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "a")
	type_text(&e, "b")
	expect_doc(e, b.doc(b.p("ab")))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p()))
}

// Case: history / enables redo
@(test)
history_enables_redo :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "a")
	type_text(&e, "b")
	history_move(&e, false)
	expect_doc(e, b.doc(b.p()))

	history_move(&e, true)
	expect_doc(e, b.doc(b.p("ab")))
}

// Case: history / tracks multiple levels of history
@(test)
history_tracks_multiple_levels_of_history :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "a")
	type_text(&e, "b")
	type_text(&e, "c", 1)
	expect_doc(e, b.doc(b.p("cab")))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p("ab")))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p()))

	history_move(&e, true)
	expect_doc(e, b.doc(b.p("ab")))

	history_move(&e, true)
	expect_doc(e, b.doc(b.p("cab")))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p("ab")))
}

// Case: history / starts a new event when newGroupDelay elapses
@(test)
history_starts_a_new_event_when_new_group_delay_elapses :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t, history = pm_history.History{group_delay = 1000})
	e.time = 1000
	type_text(&e, "a")
	e.time = 1600
	type_text(&e, "b")
	testing.expect_value(t, pm_history.history_depth(&e.history, false), 1)
	e.time = 2700
	type_text(&e, "c")
	testing.expect_value(t, pm_history.history_depth(&e.history, false), 2)

	history_move(&e, false)
	e.time = 2800
	type_text(&e, "d")
	testing.expect_value(t, pm_history.history_depth(&e.history, false), 2)
}

// Case: history / starts a new event for non-adjacent changes
@(test)
history_starts_a_new_event_for_non_adjacent_changes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t, b.doc(b.p("abc")), pm_history.History{group_delay = 1000})
	type_text(&e, "x", 1)
	type_text(&e, "y", 5)
	testing.expect_value(t, pm_history.history_depth(&e.history, false), 2)
}

// Case: history / doesn't get confused by non-replacement steps when checking adjacency
@(test)
history_doesn_t_get_confused_by_non_replacement_steps_when_checking_adjacency :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t, b.doc(b.p()), pm_history.History{group_delay = 1000})
	edits := []struct {text: string, from, to: int}{{"x", 1, 2}, {"y", 2, 3}}
	for edit in edits {
		tr := pm_state.transaction(e.state)
		if !testing.expect(t, pm_state.insert_text_at(&tr, edit.from, edit.from, edit.text)) { return }
		em, err := model.create_mark(e.state.schema, "em")
		if !testing.expect(t, model.is_ok(err), model.error_message(err)) { return }
		for step in transform.mark_steps(tr.current.schema, tr.current.doc, edit.from, edit.to, em, true, false) {
			if !testing.expect(t, pm_state.add_step(&tr, step)) { return }
		}
		dispatch(&e, tr)
	}
	testing.expect_value(t, pm_history.history_depth(&e.history, false), 1)
}

// Case: history / allows changes that aren't part of the history
@(test)
history_allows_changes_that_aren_t_part_of_the_history :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "hello")
	type_text(&e, "oops", 1, false)
	type_text(&e, "!", 10, false)
	history_move(&e, false)
	expect_doc(e, b.doc(b.p("oops!")))
}

// Case: history / doesn't get confused by an undo not adding any redo item
@(test)
history_doesn_t_get_confused_by_an_undo_not_adding_any_redo_item :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "foo")
	replace_text(&e, 1, 4, "bar", false)
	history_move(&e, false)
	history_move(&e, true)
	expect_doc(e, b.doc(b.p("bar")))
}

// Case: history / can handle complex editing sequences
@(test)
history_can_handle_complex_editing_sequences :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "hello")
	close_group(&e)
	type_text(&e, "!")
	type_text(&e, "....", 1, false)
	split(&e, 3)
	expect_doc(e, b.doc(b.p(".."), b.p("..hello!")))
	split(&e, 2, false)
	history_move(&e, false)
	history_move(&e, false)
	expect_doc(e, b.doc(b.p("."), b.p("...hello")))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p("."), b.p("...")))
}

// Case: history / can handle complex editing sequences with compression
@(test)
history_can_handle_complex_editing_sequences_with_compression :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "hello")
	close_group(&e)
	type_text(&e, "!")
	type_text(&e, "....", 1, false)
	split(&e, 3)
	expect_doc(e, b.doc(b.p(".."), b.p("..hello!")))
	split(&e, 2, false)
	pm_history.compress_history(e.history.done[:], e.state.schema)
	history_move(&e, false)
	history_move(&e, false)
	expect_doc(e, b.doc(b.p("."), b.p("...hello")))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p("."), b.p("...")))
}

// Case: history / supports overlapping edits
@(test)
history_supports_overlapping_edits :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "hello")
	close_group(&e)
	replace_text(&e, 1, 6, "")
	expect_doc(e, b.doc(b.p()))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p("hello")))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p()))
}

// Case: history / supports overlapping edits that aren't collapsed
@(test)
history_supports_overlapping_edits_that_aren_t_collapsed :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "h", 1, false)
	type_text(&e, "ello")
	close_group(&e)
	replace_text(&e, 1, 6, "")
	expect_doc(e, b.doc(b.p()))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p("hello")))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p("h")))
}

// Case: history / supports overlapping unsynced deletes
@(test)
history_supports_overlapping_unsynced_deletes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "hi")
	close_group(&e)
	type_text(&e, "hello")
	replace_text(&e, 1, 8, "", false)
	expect_doc(e, b.doc(b.p()))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p()))
}

// Case: history / can go back and forth through history multiple times
@(test)
history_can_go_back_and_forth_through_history_multiple_times :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "one")
	type_text(&e, " two")
	close_group(&e)
	type_text(&e, " three")
	type_text(&e, "zero ", 1)
	close_group(&e)
	split(&e, 1)
	select_text(&e, 1, 1)
	type_text(&e, "top")
	for i in 0..<6 {
		redo := i % 2 != 0
		for _ in 0..<4 { history_move(&e, redo) }
		if redo { expect_doc(e, b.doc(b.p("top"), b.p("zero one two three"))) } else { expect_doc(e, b.doc(b.p())) }
	}
}

// Case: history / supports non-tracked changes next to tracked changes
@(test)
history_supports_non_tracked_changes_next_to_tracked_changes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "o")
	split(&e, 1)
	type_text(&e, "zzz", 4, false)
	history_move(&e, false)
	expect_doc(e, b.doc(b.p("zzz")))
}

// Case: history / can go back and forth through history when preserving items
@(test)
history_can_go_back_and_forth_through_history_when_preserving_items :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "one")
	type_text(&e, " two")
	close_group(&e)
	type_text(&e, "xxx", pm_state.selection_head(e.state.selection), false)
	type_text(&e, " three")
	type_text(&e, "zero ", 1)
	close_group(&e)
	split(&e, 1)
	select_text(&e, 1, 1)
	type_text(&e, "top")
	type_text(&e, "yyy", 1, false)
	for i in 0..<3 {
		if i == 2 { pm_history.compress_history(e.history.done[:], e.state.schema) }
		for _ in 0..<4 { history_move(&e, false) }
		expect_doc(e, b.doc(b.p("yyyxxx")))
		for _ in 0..<4 { history_move(&e, true) }
		expect_doc(e, b.doc(b.p("yyytop"), b.p("zero one twoxxx three")))
	}
}

// Case: history / restores selection on undo
@(test)
history_restores_selection_on_undo :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "hi")
	close_group(&e)
	select_text(&e, 1, 3)
	selection := e.state.selection
	replace_text(&e, pm_state.selection_from(selection), pm_state.selection_to(selection), "hello")
	history_move(&e, false)
	testing.expect_value(t, e.state.selection, selection)
}

// Case: history / rebases selection on undo
@(test)
history_rebases_selection_on_undo :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "hi")
	close_group(&e)
	select_text(&e, 1, 3)
	replace_text(&e, 1, 1, "hello")
	replace_text(&e, 1, 1, "---", false)
	history_move(&e, false)
	testing.expect_value(t, pm_state.selection_head(e.state.selection), 6)
}

// Case: history / handles change overwriting in item-preserving mode
@(test)
history_handles_change_overwriting_in_item_preserving_mode :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t, history = pm_history.History{preserve_items = true})
	type_text(&e, "a")
	type_text(&e, "b")
	close_group(&e)
	select_text(&e, 1, 3)
	type_text(&e, "c")
	history_move(&e, false)
	history_move(&e, false)
	expect_doc(e, b.doc(b.p()))
}

// Case: history / supports querying for the undo and redo depth
@(test)
history_supports_querying_for_the_undo_and_redo_depth :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "a")
	testing.expect_value(t, pm_history.history_depth(&e.history, false), 1)
	testing.expect_value(t, pm_history.history_depth(&e.history, true), 0)

	type_text(&e, "b", 1, false)
	testing.expect_value(t, pm_history.history_depth(&e.history, false), 1)
	testing.expect_value(t, pm_history.history_depth(&e.history, true), 0)

	history_move(&e, false)
	testing.expect_value(t, pm_history.history_depth(&e.history, false), 0)
	testing.expect_value(t, pm_history.history_depth(&e.history, true), 1)

	history_move(&e, true)
	testing.expect_value(t, pm_history.history_depth(&e.history, false), 1)
	testing.expect_value(t, pm_history.history_depth(&e.history, true), 0)
}

// Case: history / all functions gracefully handle EditorStates without history
@(test)
history_all_functions_gracefully_handle_editor_states_without_history :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state, ok := pm_state.initial_state(b.schema(t))
	if !testing.expect(t, ok) { return }
	testing.expect_value(t, pm_history.history_depth(nil, false), 0)
	testing.expect_value(t, pm_history.history_depth(nil, true), 0)
	_, undo := pm_history.history_transaction(nil, state, false)
	_, redo := pm_history.history_transaction(nil, state, true)
	testing.expect(t, !undo)
	testing.expect(t, !redo)
}

// Case: history / truncates history
@(test)
history_truncates_history :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t, history = pm_history.History{depth = 2})
	for i in 1..<40 {
		type_text(&e, "a")
		close_group(&e)
		testing.expect_value(t, pm_history.history_depth(&e.history, false), (i - 2) % 21 + 2)
	}
}

// Case: history / supports transactions with multiple steps
@(test)
history_supports_transactions_with_multiple_steps :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	tr := pm_state.transaction(e.state)
	testing.expect(t, pm_state.insert_text(&tr, "a"))
	testing.expect(t, pm_state.insert_text(&tr, "b"))
	dispatch(&e, tr)
	type_text(&e, "c", 1)
	expect_doc(e, b.doc(b.p("cab")))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p("ab")))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p()))

	history_move(&e, true)
	expect_doc(e, b.doc(b.p("ab")))

	history_move(&e, true)
	expect_doc(e, b.doc(b.p("cab")))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p("ab")))
}

// Case: history / combines appended transactions in the event started by the base transaction
@(test)
history_combines_appended_transactions_in_the_event_started_by_the_base_transaction :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t, b.doc(b.p("x")))
	with_append_plugin(&e, true)
	replace_text(&e, 2, 2, "I")
	expect_doc(e, b.doc(b.p("AxI")))
	testing.expect_value(t, pm_history.history_depth(&e.history, false), 1)

	history_move(&e, false)
	expect_doc(e, b.doc(b.p("x")))
}

// Case: history / includes transactions appended to undo in the redo history
@(test)
history_includes_transactions_appended_to_undo_in_the_redo_history :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t, b.doc(b.p("x")))
	with_append_plugin(&e, false)
	tr := pm_state.transaction(e.state)
	testing.expect(t, pm_state.replace_at(&tr, 2, 2, {content = b.text("I").nodes}))
	pm_state.set_meta(&tr, "add", "A")
	dispatch(&e, tr)
	expect_doc(e, b.doc(b.p("AxI")))

	history_move(&e, false, "B")
	expect_doc(e, b.doc(b.p("Bx")))

	history_move(&e, true, "C")
	expect_doc(e, b.doc(b.p("CAxI")))

	history_move(&e, false)
	expect_doc(e, b.doc(b.p("Bx")))
}

// Case: history / doesn't close the history on appended transactions
@(test)
history_doesn_t_close_the_history_on_appended_transactions :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t, b.doc(b.p("x")))
	with_append_plugin(&e, false)
	tr := pm_state.transaction(e.state)
	testing.expect(t, pm_state.replace_at(&tr, 2, 2, {content = b.text("R").nodes}))
	pm_state.set_meta(&tr, "add", "A")
	dispatch(&e, tr)
	replace_text(&e, 3, 3, "M")
	history_move(&e, false)
	expect_doc(e, b.doc(b.p("x")))
}

// Case: history / supports rebasing
@(test)
history_supports_rebasing :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t)
	type_text(&e, "base")
	close_group(&e)
	base := e.state.doc
	right: transform.Step = transform.Replace_Step{from = 5, to = 5, slice = {content = b.text(" right").nodes}}
	tr := pm_state.transaction(e.state)
	testing.expect(t, pm_state.add_step(&tr, right))
	dispatch(&e, tr)
	expect_doc(e, b.doc(b.p("base right")))
	testing.expect_value(t, pm_history.history_depth(&e.history, false), 2)
	left: transform.Step = transform.Replace_Step{from = 1, to = 1, slice = {content = b.text("left ").nodes}}
	tr = pm_state.transaction(e.state)
	testing.expect(t, pm_state.add_step(&tr, transform.invert_step(e.state.schema, base, right, transform.step_map(right))))
	testing.expect(t, pm_state.add_step(&tr, left))
	mapped, ok := transform.map_step(right, {maps = tr.maps[:], from = 1, to = len(tr.maps)})
	testing.expect(t, ok && pm_state.add_step(&tr, mapped))
	pm_state.set_meta(&tr, "rebased", 1)
	dispatch(&e, tr, false, {{0, len(tr.steps)-1}})
	expect_doc(e, b.doc(b.p("left base right")))
	testing.expect_value(t, pm_history.history_depth(&e.history, false), 2)

	history_move(&e, false)
	expect_doc(e, b.doc(b.p("left base")))

	history_move(&e, true)
	expect_doc(e, b.doc(b.p("left base right")))
}

// Case: history / properly maps selection when rebasing
@(test)
history_properly_maps_selection_when_rebasing :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t, b.doc(b.p("123456789ABCD")))
	select_text(&e, 6, 13)
	replace_text(&e, 6, 13, "")
	tr := pm_state.transaction(e.state)
	testing.expect(t, pm_state.replace_at(&tr, 6, 6, {content = b.text("6789ABC").nodes}))
	testing.expect(t, pm_state.replace_at(&tr, 14, 14, {content = b.text("E").nodes}))
	testing.expect(t, pm_state.replace_at(&tr, 6, 13, {}))
	pm_state.set_meta(&tr, "rebased", 1)
	dispatch(&e, tr, false, {{0, 2}})
	history_move(&e, false)
}

// Case: history / can undo mark replacement
@(test)
history_can_undo_mark_replacement :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t, b.doc(b.p(b.link("/a", "abc"))))
	tr := pm_state.transaction(e.state)
	mark, err := model.create_mark(e.state.schema, "link", {"href" = "/b"})
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) { return }
	for step in transform.mark_steps(e.state.schema, e.state.doc, 1, 4, mark, true, false) { testing.expect(t, pm_state.add_step(&tr, step)) }
	dispatch(&e, tr)
	testing.expect_value(t, model.to_node(e.state.schema, e.state.doc).content[0].content[0].marks[0].attrs["href"].(string), "/b")

	history_move(&e, false)
	testing.expect_value(t, model.to_node(e.state.schema, e.state.doc).content[0].content[0].marks[0].attrs["href"].(string), "/a")
}

// Case: history / sets the selection near the change when redoing
@(test)
history_sets_the_selection_near_the_change_when_redoing :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	e := editor(t, b.doc(b.p("abcd")))
	type_text(&e, "[")
	select_text(&e, 6, 6)
	type_text(&e, "]")
	expect_doc(e, b.doc(b.p("[abcd]")))

	history_move(&e, false)
	history_move(&e, false)
	expect_doc(e, b.doc(b.p("abcd")))

	history_move(&e, true)
	expect_doc(e, b.doc(b.p("[abcd")))
	testing.expect_value(t, pm_state.selection_head(e.state.selection), 2)
}
