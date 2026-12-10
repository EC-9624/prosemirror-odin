#+feature dynamic-literals
package state_tests

import "pm:model"
import pm_state "pm:state"
import b "../builders"
import "base:runtime"
import "core:testing"

// State is returned by value. Upstream's identity check means retaining the
// same immutable storage as well as the same selection and input style.
expect_original_state :: proc(t: ^testing.T, got, original: pm_state.State) {
	same_slice :: proc(a, b: []$T) -> bool {
		return raw_data(a) == raw_data(b) && len(a) == len(b)
	}
	same_map :: proc(a, b: $M/map[$K]$V) -> bool {
		return transmute(runtime.Raw_Map)a == transmute(runtime.Raw_Map)b
	}

	testing.expect(t, same_map(got.schema.nodes, original.schema.nodes))
	testing.expect(t, same_slice(got.schema.marks, original.schema.marks))
	testing.expect(t, same_slice(got.schema.types, original.schema.types))
	testing.expect(t, same_slice(got.schema.mark_rules, original.schema.mark_rules))
	testing.expect_value(t, got.schema.linebreak, original.schema.linebreak)
	testing.expect(t, got.doc.root == original.doc.root)
	testing.expect(t, same_map(model.document_attrs(got.doc), model.document_attrs(original.doc)))
	testing.expect_value(t, got.selection, original.selection)
	got_sm, got_has := got.stored_marks.?
	orig_sm, orig_has := original.stored_marks.?
	testing.expect_value(t, got_has, orig_has)
	if got_has && orig_has {
		testing.expect_value(t, got_sm.bits, orig_sm.bits)
		testing.expect(t, same_slice(got_sm.styles, orig_sm.styles))
	}
	testing.expect(t, same_slice(got.plugins, original.plugins))
}

counter :: proc() -> (pm_state.Plugin, string) {
	keys := make(pm_state.Plugin_Keys)
	key := pm_state.plugin_key(&keys, "messageCount")
	return pm_state.Plugin {
			key = key,
			init = proc(_: ^pm_state.Plugin, _: pm_state.State) -> rawptr { return new_clone(0) },
			apply = proc(
				_: ^pm_state.Plugin,
				_: pm_state.Transaction,
				old: rawptr,
				_: pm_state.State,
				_: pm_state.State,
			) -> rawptr { return new_clone((^int)(old)^ + 1) },
			to_value = proc(_: ^pm_state.Plugin, field: rawptr) -> model.Attr_Value { return (^int)(field)^ },
			from_value = proc(_: ^pm_state.Plugin, value: model.Attr_Value, _: pm_state.State) -> rawptr { return new_clone(value.(int)) },
			props = {"testProp" = proc(self: ^pm_state.Plugin, _: rawptr) -> rawptr { return self }},
		},
		key
}

expect_count :: proc(t: ^testing.T, state: pm_state.State, key: string, expected: int) {
	slot := pm_state.plugin_slot(state, key)
	if !testing.expect(t, slot != nil && slot.field != nil, "missing message count") {
		return
	}
	testing.expect_value(t, (^int)(slot.field)^, expected)
}

filtered_state :: proc(t: ^testing.T) -> pm_state.State {
	keys := make(pm_state.Plugin_Keys)
	spec := pm_state.create_plugin(&keys, {
		filter = proc(_: ^pm_state.Plugin, tr: pm_state.Transaction, _: pm_state.State) -> bool {
			meta, ok := pm_state.get_meta(tr, "filtered")
			if !ok {
				return true
			}
			filtered, is_bool := meta.(bool)
			return !is_bool || !filtered
		},
		append_transactions = proc(
			_: ^pm_state.Plugin,
			trs: []pm_state.Transaction,
			_: pm_state.State,
			state: pm_state.State,
		) -> (
			pm_state.Transaction,
			bool,
		) {
			meta, ok := pm_state.get_meta(trs[len(trs) - 1], "append")
			if !ok {
				return {}, false
			}
			append_requested, is_bool := meta.(bool)
			if !is_bool || !append_requested {
				return {}, false
			}
			tr := pm_state.transaction(state)
			inserted := pm_state.insert_text(&tr, "A")
			return tr, inserted
		},
	})
	base, created := pm_state.initial_state(b.schema(t))
	if !testing.expect(t, created) {
		return {}
	}
	state, ok := pm_state.configure(base, {spec})
	testing.expect(t, ok)
	return state
}
