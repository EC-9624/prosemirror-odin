#+feature dynamic-literals
package state_tests

import b "../builders"
import "pm:model"
import pm_state "pm:state"
import "core:testing"
import "core:encoding/json"
import "core:math/bits"
import "base:runtime"

// Upstream: state/test/test-state.ts

state_marshalers: map[typeid]json.User_Marshaler

@(init)
register_state_marshaler :: proc "contextless" () {
	context = runtime.default_context()
	json.set_user_marshalers(&state_marshalers)
	err := json.register_user_marshaler(pm_state.State, pm_state.marshal_state)
	assert(err == .None)
}

// Case: State / creates a default doc
@(test)
state_creates_a_default_doc :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state, ok := pm_state.initial_state(schema)
	testing.expect(t, ok && b.equal_nodes({model.to_node(schema, state.doc)}, b.doc(b.p()).nodes))
}

// Case: State / creates a default selection
@(test)
state_creates_a_default_selection :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state, ok := pm_state.initial_state(b.schema(t), {doc = b.doc(b.p("foo")).nodes[0]})
	testing.expect(t, ok)
	testing.expect_value(t, state.selection, pm_state.text_selection(1, 1))
}

// Case: State / applies transform transactions
@(test)
state_applies_transform_transactions :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	state, ok := pm_state.initial_state(schema)
	if !testing.expect(t, ok) { return }
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text(&tr, "hi"))
	next := b.applied(t, tr)
	testing.expect(t, b.equal_nodes({model.to_node(schema, state.doc)}, b.doc(b.p()).nodes))
	testing.expect(t, b.equal_nodes({model.to_node(schema, next.doc)}, b.doc(b.p("hi")).nodes))
	testing.expect_value(t, pm_state.selection_from(next.selection), 3)
}

// Case: State / supports plugin fields
@(test)
state_supports_plugin_fields :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	base, created := pm_state.initial_state(b.schema(t))
	if !testing.expect(t, created) { return }
	plugin, _ := counter()
	original, configured := pm_state.configure(base, {plugin})
	if !testing.expect(t, configured) { return }

	intermediate, first_ok := pm_state.apply_transaction(original, pm_state.transaction(original))
	if !testing.expect(t, first_ok) { return }
	final, second_ok := pm_state.apply_transaction(intermediate, pm_state.transaction(original))
	if !testing.expect(t, second_ok) { return }
	expect_count(t, original, plugin.key, 0)
	expect_count(t, final, plugin.key, 2)
}

// Case: State / can be serialized to JSON
@(test)
state_can_be_serialized_to_json :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	plugin, _ := counter()
	base, created := pm_state.initial_state(b.schema(t), {doc = b.doc(b.p("ok")).nodes[0]})
	if !testing.expect(t, created) { return }
	state, configured := pm_state.configure(base, {plugin})
	if !testing.expect(t, configured) { return }
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.set_selection(&tr, {3, 3}))
	state = b.applied(t, tr)
	names := map[string]string{"count" = plugin.key}
	text, encoded := pm_state.state_to_json(state, names)
	if !testing.expect(t, encoded) { return }
	testing.expect_value(t, text, `{"doc":{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"ok"}]}]},"selection":{"type":"text","anchor":3,"head":3},"count":1}`)
	restored, ok := pm_state.state_from_json(state.schema, text, {plugin}, names)
	if !testing.expect(t, ok) { return }
	testing.expect(t, b.equal_nodes({model.to_node(state.schema, restored.doc)}, {model.to_node(state.schema, state.doc)}))
	testing.expect_value(t, pm_state.selection_from(restored.selection), 3)
	expect_count(t, restored, plugin.key, 1)
	limited, saved := pm_state.state_to_json(state)
	if !testing.expect(t, saved) { return }
	value, parse_err := json.parse(limited, .JSON)
	if !testing.expect_value(t, parse_err, .None) { return }
	object, is_object := value.(json.Object)
	if !testing.expect(t, is_object) { return }
	_, has_doc := object["doc"].(json.Object)
	testing.expect(t, has_doc)
	testing.expect(t, "messageCount$" not_in object)
	fresh, valid := pm_state.state_from_json(state.schema, limited, {plugin})
	if !testing.expect(t, valid) { return }
	expect_count(t, fresh, plugin.key, 0)
}

// Case: State / supports specifying and persisting storedMarks
@(test)
state_supports_specifying_and_persisting_stored_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	em, err := model.create_mark(schema, "em")
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) { return }
	state, ok := pm_state.initial_state(schema, {doc = b.doc(b.p("ok")).nodes[0], storedMarks = []model.Mark{em}})
	if !testing.expect(t, ok) { return }
	stored, has_stored := state.stored_marks.?
	testing.expect(t, has_stored)
	testing.expect_value(t, bits.count_ones(stored.bits), 1)
	text, encoded := pm_state.state_to_json(state)
	if !testing.expect(t, encoded) { return }
	restored, valid := pm_state.state_from_json(schema, text)
	if !testing.expect(t, valid) { return }
	restored_stored, restored_has := restored.stored_marks.?
	testing.expect(t, restored_has)
	testing.expect_value(t, bits.count_ones(restored_stored.bits), 1)
}

// Case: State / supports reconfiguration
@(test)
state_supports_reconfiguration :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	base, created := pm_state.initial_state(b.schema(t))
	if !testing.expect(t, created) { return }
	plugin, _ := counter()
	state, configured := pm_state.configure(base, {plugin})
	if !testing.expect(t, configured) { return }
	expect_count(t, state, plugin.key, 0)

	without, ok := pm_state.configure(state, nil)
	if !testing.expect(t, ok) { return }
	testing.expect(t, pm_state.plugin_slot(without, plugin.key) == nil)
	testing.expect_value(t, len(without.plugins), 0)
	testing.expect(t, b.equal_nodes({model.to_node(without.schema, without.doc)}, b.doc(b.p()).nodes))

	restored, valid := pm_state.configure(without, {plugin})
	if !testing.expect(t, valid) { return }
	expect_count(t, restored, plugin.key, 0)
	testing.expect_value(t, len(restored.plugins), 1)
}

// Case: State / allows plugins to filter transactions
@(test)
state_allows_plugins_to_filter_transactions :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := filtered_state(t)
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text(&tr, "X"))
	applied, ok := pm_state.apply_transactions(state, tr)
	testing.expect(t, ok && b.equal_nodes({model.to_node(state.schema, applied.state.doc)}, b.doc(b.p("X")).nodes))
	testing.expect_value(t, len(applied.transactions), 1)

	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text(&tr, "Y"))
	pm_state.set_meta(&tr, "filtered", true)
	applied, ok = pm_state.apply_transactions(state, tr)
	if !testing.expect(t, ok) { return }
	expect_original_state(t, applied.state, state)
	testing.expect_value(t, len(applied.transactions), 0)
}

// Case: State / allows plugins to append transactions
@(test)
state_allows_plugins_to_append_transactions :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := filtered_state(t)
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text(&tr, "X"))
	pm_state.set_meta(&tr, "append", true)
	applied, ok := pm_state.apply_transactions(state, tr)
	testing.expect(t, ok && b.equal_nodes({model.to_node(state.schema, applied.state.doc)}, b.doc(b.p("XA")).nodes))
	testing.expect_value(t, len(applied.transactions), 2)
}

// Case: State / stores a reference to a root transaction for appended transactions
@(test)
state_stores_a_reference_to_a_root_transaction_for_appended_transactions :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	keys := make(pm_state.Plugin_Keys)
	spec := pm_state.create_plugin(&keys, {append_transactions = proc(_: ^pm_state.Plugin, _: []pm_state.Transaction, _: pm_state.State, state: pm_state.State) -> (pm_state.Transaction, bool) {
		tr := pm_state.transaction(state)
		ok := pm_state.insert_text(&tr, "Y")
		return tr, ok
	}})
	base, created := pm_state.initial_state(b.schema(t))
	if !testing.expect(t, created) { return }
	state, ok := pm_state.configure(base, {spec})
	if !testing.expect(t, ok) { return }
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text(&tr, "X"))
	applied, valid := pm_state.apply_transactions(state, tr)
	if !testing.expect(t, valid && len(applied.transactions) == 2) { return }
	root_meta, has_root := pm_state.get_meta(applied.transactions[1], "appendedTransaction")
	testing.expect(t, has_root && root_meta == &applied.transactions[0])
}

// Case: State / supports JSON.stringify toJSON arguments
@(test)
state_supports_json_stringify_to_json_arguments :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state, ok := pm_state.initial_state(b.schema(t))
	if !testing.expect(t, ok) { return }
	object := struct {someKey: pm_state.State}{state}
	bytes, err := json.marshal(object)
	testing.expect(t, err == nil && len(bytes) > 0)
}

// Case: Plugin / calls prop functions bound to the plugin
@(test)
plugin_calls_prop_functions_bound_to_the_plugin :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	plugin, _ := counter()
	testing.expect(t, pm_state.call_prop(&plugin, "testProp") == rawptr(&plugin))
}

// Case: Plugin / can be found by key
@(test)
plugin_can_be_found_by_key :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	supplied, key := counter()
	base, created := pm_state.initial_state(b.schema(t))
	if !testing.expect(t, created) { return }
	state, ok := pm_state.configure(base, {supplied})
	if !testing.expect(t, ok) { return }
	slot := pm_state.plugin_slot(state, key)
	if !testing.expect(t, slot != nil) { return }
	// Plugin specs are values; the stored testProp entry belongs to this instance.
	testing.expect(t, &slot.spec.props["testProp"] == &supplied.props["testProp"], "lookup must preserve the supplied plugin's props storage")
	expect_count(t, state, key, 0)
}

// Case: Plugin / generates new keys
@(test)
plugin_generates_new_keys :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	registry := make(pm_state.Plugin_Keys)
	p1 := pm_state.create_plugin(&registry, {})
	p2 := pm_state.create_plugin(&registry, {})
	testing.expect(t, p1.key != p2.key)
	a := pm_state.plugin_key(&registry, "foo")
	b_key := pm_state.plugin_key(&registry, "foo")
	testing.expect(t, a != b_key)
}
