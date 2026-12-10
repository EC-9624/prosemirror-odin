package history_tests

import pm_history "pm:history"
import "pm:model"
import pm_state "pm:state"
import b "../builders"
import "core:fmt"
import "core:testing"

Editor :: struct {
	t: ^testing.T,
	state: pm_state.State,
	history: pm_history.History,
	time: int,
}

editor :: proc(t: ^testing.T, input := b.Fragment{}, history := pm_history.History{}) -> Editor {
	options: pm_state.Wire_State
	if len(input.nodes) != 0 {
		options.doc = input.nodes[0]
	}
	state, ok := pm_state.initial_state(b.schema(t), options)
	testing.expect(t, ok)
	return {t = t, state = state, history = history}
}

dispatch :: proc(e: ^Editor, tr: pm_state.Transaction, tracked := true, mirrors: [][2]int = nil, boundary := false) {
	applied, ok := pm_state.apply_transactions(e.state, tr)
	if !testing.expect(e.t, ok) || len(applied.transactions) == 0 {
		return
	}
	if tracked {
		pm_history.record(&e.history, tr, e.time, boundary)
	} else {
		pm_history.record_untracked(&e.history, tr, mirrors)
	}
	for appended in applied.transactions[1:] {
		pm_history.record_appended(&e.history, appended, tr, e.time)
	}
	e.state = applied.state
}

close_group :: proc(e: ^Editor) {
	dispatch(e, pm_state.transaction(e.state), boundary = true)
}

type_text :: proc(e: ^Editor, value: string, pos := -1, tracked := true) {
	tr := pm_state.transaction(e.state)
	ok := pm_state.insert_text(&tr, value) if pos == -1 else pm_state.insert_text_at(&tr, pos, pos, value)
	if testing.expect(e.t, ok) {
		dispatch(e, tr, tracked)
	}
}

replace_text :: proc(e: ^Editor, from, to: int, text: string, tracked := true) {
	tr := pm_state.transaction(e.state)
	if testing.expect(e.t, pm_state.replace_at(&tr, from, to, {content = b.text(text).nodes})) {
		dispatch(e, tr, tracked)
	}
}

split :: proc(e: ^Editor, pos: int, tracked := true) {
	tr := pm_state.transaction(e.state)
	if testing.expect(e.t, pm_state.split_at(&tr, pos, 1)) {
		dispatch(e, tr, tracked)
	}
}

select_text :: proc(e: ^Editor, anchor, head: int) {
	tr := pm_state.transaction(e.state)
	if testing.expect(e.t, pm_state.set_selection(&tr, {anchor, head})) {
		dispatch(e, tr)
	}
}

history_move :: proc(e: ^Editor, redo: bool, append_text := "") -> bool {
	tr, handled := pm_history.history_transaction(&e.history, e.state, redo)
	if handled {
		if append_text != "" {
			pm_state.set_meta(&tr, "add", append_text)
		}
		dispatch(e, tr)
	}
	return handled
}

expect_doc :: proc(e: Editor, want: b.Fragment) {
	actual := model.to_node(e.state.schema, e.state.doc)
	if !b.equal_nodes({actual}, want.nodes) {
		testing.expect(
			e.t,
			false,
			fmt.tprintf("expected %s, got %s", model.node_debug(want.nodes[0]), model.node_debug(actual)),
		)
	}
}

with_append_plugin :: proc(e: ^Editor, by_size: bool) {
	hook: pm_state.Plugin
	hook.key = "append"
	if by_size {
		hook.append_transactions = proc(
			_: ^pm_state.Plugin,
			_: []pm_state.Transaction,
			_: pm_state.State,
			state: pm_state.State,
		) -> (
			pm_state.Transaction,
			bool,
		) {
			tr := pm_state.transaction(state)
			ok := model.document_size(state.doc) == 4 && pm_state.replace_at(&tr, 1, 1, {content = b.text("A").nodes})
			return tr, ok
		}
	} else {
		hook.append_transactions = proc(
			_: ^pm_state.Plugin,
			trs: []pm_state.Transaction,
			_: pm_state.State,
			state: pm_state.State,
		) -> (
			pm_state.Transaction,
			bool,
		) {
			tr := pm_state.transaction(state)
			meta, has_meta := pm_state.get_meta(trs[0], "add")
			text, is_str := meta.(string)
			ok := has_meta && is_str && pm_state.replace_at(&tr, 1, 1, {content = b.text(text).nodes})
			return tr, ok
		}
	}
	state, ok := pm_state.configure(e.state, {hook})
	if testing.expect(e.t, ok) {
		e.state = state
	}
}
