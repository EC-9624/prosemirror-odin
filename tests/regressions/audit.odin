#+feature dynamic-literals
package core_tests

import "pm:commands"
import pm_history "pm:history"
import "pm:model"
import "pm:schema_basic"
import pm_state "pm:state"
import "pm:transform"
import b "../builders"
import "core:fmt"
import "core:mem/virtual"
import "core:slice"
import "core:testing"

@(test)
tree_splice_guards_nil_doc_custom_top_node_and_surrogates :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()

	// 1. Nil doc guard
	_, ok := model.tree_splice(schema, {}, 0, 0, nil, nil, 0, 0)
	testing.expect(t, !ok)

	// 2. Unvalidated custom schema with no "doc" node (top_node = "root")
	custom, compiled := model.compile_schema(
		{
			{name = "root", content = "para+"},
			{name = "para", content = "text*"},
			{name = "text", flags = {.Inline}},
		},
		nil,
		nil,
		"root",
	)
	if !testing.expect(t, compiled) {
		return
	}
	unvalidated, built := model.from_node(
		custom,
		{type = "root", content = {{type = "para", content = {{type = "text", text = "hi"}}}}},
		false,
	)
	if !testing.expect(t, built && !model.is_validated(unvalidated, custom)) {
		return
	}
	inserted := model.text_tokens("!")
	spliced, splice_ok := model.tree_splice(custom, unvalidated, 3, 3, inserted, nil, 0, 0)
	if !testing.expect(t, splice_ok) {
		return
	}
	testing.expect_value(t, model.to_node(custom, spliced).type, "root")
	testing.expect_value(t, model.to_node(custom, spliced).content[0].content[0].text, "hi!")

	// 3. Surrogate-pair boundary guard (😀 is 2 UTF-16 units at positions 1..3 inside paragraph)
	emoji_doc, emoji_ok := model.from_node(
		schema,
		{type = "doc", content = {{type = "paragraph", content = {{type = "text", text = "😀"}}}}},
	)
	if !testing.expect(t, emoji_ok) {
		return
	}
	// Splitting the surrogate pair at pos 2 must be rejected on from, to, gap_from, and gap_to.
	_, split_from := model.tree_splice(schema, emoji_doc, 2, 2, model.text_tokens("x"), nil, 0, 0)
	testing.expect(t, !split_from)
	_, split_to := model.tree_splice(schema, emoji_doc, 1, 2, nil, nil, 0, 0)
	testing.expect(t, !split_to)
	_, split_gap := model.tree_splice(schema, emoji_doc, 1, 3, nil, nil, 1, 2)
	testing.expect(t, !split_gap)
	// Valid boundary at pos 3 (after 😀) succeeds.
	after_emoji, valid_ok := model.tree_splice(schema, emoji_doc, 3, 3, model.text_tokens("x"), nil, 0, 0)
	testing.expect(t, valid_ok)
	testing.expect_value(t, model.to_node(schema, after_emoji).content[0].content[0].text, "😀x")
}

@(test)
check_node_rejects_unknown_type_even_when_empty :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	err := model.check_node(schema, {type = "totally_unknown"})
	testing.expect(t, !model.is_ok(err))
	testing.expect_value(t, err.kind, model.Model_Error_Kind.Unknown_Node_Type)
	err_empty := model.check_node(schema, {type = ""})
	testing.expect(t, !model.is_ok(err_empty))
	testing.expect_value(t, err_empty.kind, model.Model_Error_Kind.Unknown_Node_Type)
}

@(test)
can_replace_children_rejects_inverted_range :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	parent := b.doc(b.p("one"), b.p("two")).nodes[0]
	testing.expect(t, !model.can_replace_children(schema, parent, 2, 1))
	testing.expect(t, !model.can_replace_children(schema, parent, 1, 0, b.p("x").nodes))
	testing.expect(t, model.can_replace_children(schema, parent, 1, 1, b.p("x").nodes))
}

@(test)
set_block_range_converts_crlf_linebreaks_without_orphaned_lf :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	base := schema_basic.schema()
	types := make([]model.Content_Type, len(base.types))
	copy(types, base.types)
	for &spec in types {
		if spec.name == "hard_break" {
			spec.flags += {.Linebreak}
		}
	}
	schema, compiled := model.compile_schema(types, base.marks, base.mark_rules)
	if !testing.expect(t, compiled) {
		return
	}
	doc, ok := model.from_node(
		schema,
		{type = "doc", content = {{type = "code_block", content = {{type = "text", text = "a\r\nb\r\nc"}}}}},
	)
	if !testing.expect(t, ok) {
		return
	}
	state, ready := pm_state.create_state(schema, doc, {1, 1})
	if !testing.expect(t, ready) {
		return
	}
	tr := pm_state.transaction(state)
	if !testing.expect(t, pm_state.set_block_range(&tr, 0, model.document_size(doc), "paragraph", nil)) {
		return
	}
	result := model.to_node(schema, tr.current.doc)
	want := b.doc(b.p("a", b.br(), "b", b.br(), "c")).nodes[0]
	testing.expect(t, b.equal_nodes({result}, {want}))
}

@(test)
toggle_mark_respects_no_marks_blocks_and_scales_to_many_paragraphs :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema, compiled := model.compile_schema(
		{
			{name = "doc", content = "block+", flags = {.No_Marks}},
			{name = "paragraph", group = "block", content = "inline*"},
			{name = "verbatim", group = "block", content = "text*", flags = {.No_Marks}},
			{name = "text", group = "inline", flags = {.Inline}},
		},
		{"em"},
	)
	if !testing.expect(t, compiled) {
		return
	}
	// Purely inside a custom .No_Marks block: toggle_mark must refuse.
	verbatim_doc, v_ok := model.from_node(
		schema,
		{type = "doc", content = {{type = "verbatim", content = {{type = "text", text = "raw"}}}}},
	)
	if !testing.expect(t, v_ok) {
		return
	}
	v_state, v_ready := pm_state.create_state(schema, verbatim_doc, {1, 4})
	if !testing.expect(t, v_ready) {
		return
	}
	v_tr := pm_state.transaction(v_state)
	testing.expect(t, !commands.toggle_mark(&v_tr, "em"))

	// Range spanning paragraph + verbatim: only paragraph gets marked.
	mixed_doc, m_ok := model.from_node(
		schema,
		{
			type = "doc",
			content = {
				{type = "paragraph", content = {{type = "text", text = "hi"}}},
				{type = "verbatim", content = {{type = "text", text = "raw"}}},
			},
		},
	)
	if !testing.expect(t, m_ok) {
		return
	}
	m_state, m_ready := pm_state.create_state(schema, mixed_doc, {1, 8})
	if !testing.expect(t, m_ready) {
		return
	}
	m_tr := pm_state.transaction(m_state)
	if !testing.expect(t, commands.toggle_mark(&m_tr, "em")) {
		return
	}
	mixed_out := model.to_node(schema, m_tr.current.doc)
	testing.expect_value(t, len(mixed_out.content[0].content[0].marks), 1)
	testing.expect_value(t, mixed_out.content[0].content[0].marks[0].type, "em")
	testing.expect_value(t, len(mixed_out.content[1].content[0].marks), 0)

	// Fast multi-paragraph doc: toggling a middle paragraph only marks that paragraph.
	basic := schema_basic.schema()
	count :: 500
	blocks := make([]model.Node, count)
	for &blk in blocks {
		blk = {type = "paragraph", content = {{type = "text", text = "abcd"}}}
	}
	big_doc, big_ok := model.from_node(basic, {type = "doc", content = blocks})
	if !testing.expect(t, big_ok) {
		return
	}
	mid :: 250
	from := mid * 6 + 1
	to := from + 4
	big_state, big_ready := pm_state.create_state(basic, big_doc, {from, to})
	if !testing.expect(t, big_ready) {
		return
	}
	big_tr := pm_state.transaction(big_state)
	if !testing.expect(t, commands.toggle_mark(&big_tr, "em")) {
		return
	}
	big_out := model.to_node(basic, big_tr.current.doc)
	testing.expect_value(t, len(big_out.content[mid].content[0].marks), 1)
	testing.expect_value(t, big_out.content[mid].content[0].marks[0].type, "em")
	testing.expect_value(t, len(big_out.content[mid - 1].content[0].marks), 0)
	testing.expect_value(t, len(big_out.content[mid + 1].content[0].marks), 0)
}

@(test)
history_group_delay_zero_sentinel_and_leading_mark_step :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	doc, ok := model.from_node(schema, {type = "doc", content = {{type = "paragraph", content = {{type = "text", text = "x"}}}}})
	if !testing.expect(t, ok) {
		return
	}
	state, ready := pm_state.create_state(schema, doc, {2, 2})
	if !testing.expect(t, ready) {
		return
	}

	// 1. group_delay = 0 explicitly disables time-based grouping even at identical timestamps.
	no_group := pm_history.History{group_delay = i64(0)}
	tr1 := pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text(&tr1, "a"))
	pm_history.record(&no_group, tr1, 100)
	tr2 := pm_state.transaction(tr1.current)
	testing.expect(t, pm_state.insert_text(&tr2, "b"))
	pm_history.record(&no_group, tr2, 100)
	testing.expect_value(t, pm_history.history_depth(&no_group, false), 2)

	// Contrast with default group_delay = nil (500ms): identical timestamps group into 1.
	default_group: pm_history.History
	pm_history.record(&default_group, tr1, 100)
	pm_history.record(&default_group, tr2, 100)
	testing.expect_value(t, pm_history.history_depth(&default_group, false), 1)

	// 2. record_appended on a fresh/untracked history (last_start == -1 sentinel) does not panic.
	fresh_hist := pm_history.History{last_start = -1, last_end = -1}
	pm_history.record_appended(&fresh_hist, tr2, tr1, 100)
	testing.expect_value(t, pm_history.history_depth(&fresh_hist, false), 1)

	// 3. Leading mark-step (empty map ranges) followed by adjacent text edit groups properly.
	mark_hist: pm_history.History
	first := pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text(&first, "a"))
	pm_history.record(&mark_hist, first, 100)
	second := pm_state.transaction(first.current)
	em, err := model.create_mark(schema, "em")
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) {
		return
	}
	testing.expect(t, pm_state.add_step(&second, transform.Add_Mark_Step{from = 1, to = 3, mark = em}))
	testing.expect(t, pm_state.insert_text(&second, "b"))
	pm_history.record(&mark_hist, second, 150)
	testing.expect_value(t, pm_history.history_depth(&mark_hist, false), 1)
	undo, undone := pm_history.history_transaction(&mark_hist, second.current, false)
	if !testing.expect(t, undone) {
		return
	}
	testing.expect(t, b.equal_nodes({model.to_node(schema, undo.current.doc)}, {model.to_node(schema, doc)}))
}

@(test)
state_and_plugin_audit_guards :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	doc, ok := model.from_node(schema, {type = "doc", content = {{type = "paragraph", content = {{type = "text", text = "hi"}}}}})
	if !testing.expect(t, ok) {
		return
	}

	// 1. create_state returns a zero State on failure.
	bad_state, bad_ok := pm_state.create_state(schema, doc, {999, 999})
	testing.expect(t, !bad_ok)
	testing.expect(t, bad_state.doc.root == nil)
	testing.expect_value(t, bad_state.schema.id, u64(0))
	testing.expect(t, bad_state.stored_marks == nil)

	// 2. Maybe(Stored_Marks) does not leak stale link attrs after clearing.
	state, ready := pm_state.create_state(schema, doc, {2, 2})
	if !testing.expect(t, ready) {
		return
	}
	tr_link := pm_state.transaction(state)
	link_attrs := make(model.Attrs, context.temp_allocator)
	link_attrs["href"] = "https://example.com"
	testing.expect(t, commands.toggle_mark(&tr_link, "link", link_attrs))
	state = b.applied(t, tr_link)
	sm_link, has_link := state.stored_marks.?
	testing.expect(
		t,
		has_link && len(sm_link.styles) == 1 && sm_link.styles[0].attrs["href"] == "https://example.com",
	)

	tr_move := pm_state.transaction(state)
	testing.expect(t, pm_state.set_selection(&tr_move, {1, 1}))
	state = b.applied(t, tr_move)
	testing.expect(t, state.stored_marks == nil)

	tr_em := pm_state.transaction(state)
	testing.expect(t, commands.toggle_mark(&tr_em, "em"))
	state = b.applied(t, tr_em)
	sm_em, has_em := state.stored_marks.?
	testing.expect(t, has_em)
	testing.expect_value(t, len(sm_em.styles), 1)
	marks := pm_state.input_marks(state)
	testing.expect_value(t, len(marks), 1)
	testing.expect_value(t, marks[0].type, "em")

	// 3. apply_transactions iteration cap on infinite append loop (two plugins ping-ponging).
	ping := pm_state.Plugin {
		key = "ping",
		append_transactions = proc(_: ^pm_state.Plugin, _: []pm_state.Transaction, _: pm_state.State, cur: pm_state.State) -> (pm_state.Transaction, bool) {
			extra := pm_state.transaction(cur)
			inserted := pm_state.insert_text(&extra, "x")
			return extra, inserted
		},
	}
	pong := pm_state.Plugin {
		key = "pong",
		append_transactions = proc(_: ^pm_state.Plugin, _: []pm_state.Transaction, _: pm_state.State, cur: pm_state.State) -> (pm_state.Transaction, bool) {
			extra := pm_state.transaction(cur)
			inserted := pm_state.insert_text(&extra, "y")
			return extra, inserted
		},
	}
	loop_state, loop_cfg := pm_state.configure(state, {ping, pong})
	if !testing.expect(t, loop_cfg) {
		return
	}
	trigger := pm_state.transaction(loop_state)
	testing.expect(t, pm_state.insert_text(&trigger, "a"))
	_, loop_ok := pm_state.apply_transactions(loop_state, trigger)
	testing.expect(t, !loop_ok)

	// 4. Plugin.user_data is passed through self: ^Plugin in init, apply, filter, append_transactions.
	Hook_Data :: struct {
		init_calls, apply_calls, filter_calls, append_calls: int,
		suffix: string,
	}
	data := Hook_Data{suffix = "!"}
	ud_plugin := pm_state.Plugin {
		key = "ud",
		user_data = &data,
		init = proc(self: ^pm_state.Plugin, _: pm_state.State) -> rawptr {
			d := (^Hook_Data)(self.user_data)
			d.init_calls += 1
			return new_clone(d.init_calls)
		},
		apply = proc(self: ^pm_state.Plugin, _: pm_state.Transaction, prev: rawptr, _, _: pm_state.State) -> rawptr {
			d := (^Hook_Data)(self.user_data)
			d.apply_calls += 1
			return new_clone((^int)(prev)^ + 1)
		},
		filter = proc(self: ^pm_state.Plugin, _: pm_state.Transaction, _: pm_state.State) -> bool {
			d := (^Hook_Data)(self.user_data)
			d.filter_calls += 1
			return true
		},
		append_transactions = proc(self: ^pm_state.Plugin, unseen: []pm_state.Transaction, _, cur: pm_state.State) -> (pm_state.Transaction, bool) {
			d := (^Hook_Data)(self.user_data)
			d.append_calls += 1
			if _, already := pm_state.get_meta(unseen[len(unseen) - 1], "appended_ud"); already {
				return {}, false
			}
			extra := pm_state.transaction(cur)
			pm_state.set_meta(&extra, "appended_ud", true)
			ok := pm_state.insert_text(&extra, d.suffix)
			return extra, ok
		},
	}
	ud_state, ud_cfg := pm_state.configure(state, {ud_plugin})
	if !testing.expect(t, ud_cfg) {
		return
	}
	ud_tr := pm_state.transaction(ud_state)
	testing.expect(t, pm_state.insert_text(&ud_tr, "z"))
	ud_applied, ud_ok := pm_state.apply_transactions(ud_state, ud_tr)
	testing.expect(t, ud_ok)
	testing.expect_value(t, data.init_calls, 1)
	testing.expect_value(t, data.filter_calls, 1)
	testing.expect_value(t, data.append_calls, 1)
	testing.expect_value(t, data.apply_calls, 2)
	testing.expect_value(t, model.text_content(schema, model.to_node(schema, ud_applied.state.doc)), "z!hi")
}

@(test)
allocator_hygiene_arena_and_temp_scratch_zero_leaks :: proc(t: ^testing.T) {
	// Route committed editor state/doc/history to a dedicated virtual.Arena
	// while keeping context.temp_allocator for scratch (cleared via free_all).
	// core:testing's outer tracking allocator records any stray heap allocation
	// that escapes the arena/temp_allocator contract.
	committed: virtual.Arena
	defer virtual.arena_destroy(&committed)

	context.allocator = virtual.arena_allocator(&committed)

	schema := schema_basic.schema()
	free_all(context.temp_allocator)

	initial_node := model.Node {
		type = "doc",
		content = {
			{type = "paragraph", content = {{type = "text", text = "hello world"}}},
		},
	}
	doc, doc_ok := model.from_node(schema, initial_node)
	free_all(context.temp_allocator)
	if !testing.expect(t, doc_ok) {
		return
	}

	state, state_ok := pm_state.create_state(schema, doc, {6, 6})
	free_all(context.temp_allocator)
	if !testing.expect(t, state_ok) {
		return
	}

	history: pm_history.History

	// 1. Insert text
	tr := pm_state.transaction(state)
	testing.expect(t, pm_state.insert_text(&tr, ", odin"))
	next, ok := pm_state.apply_transaction(state, tr)
	free_all(context.temp_allocator)
	if !testing.expect(t, ok) {
		return
	}
	pm_history.record(&history, tr, 100)
	state = next
	free_all(context.temp_allocator)

	// 2. Split block
	tr = pm_state.transaction(state)
	testing.expect(t, commands.split_block(&tr))
	next, ok = pm_state.apply_transaction(state, tr)
	free_all(context.temp_allocator)
	if !testing.expect(t, ok) {
		return
	}
	pm_history.record(&history, tr, 1000, true)
	state = next
	free_all(context.temp_allocator)

	// 3. Select range in first paragraph and toggle_mark (em + link)
	tr = pm_state.transaction(state)
	testing.expect(t, pm_state.set_selection(&tr, {1, 6}))
	testing.expect(t, commands.toggle_mark(&tr, "em"))
	odin_link := make(model.Attrs, context.temp_allocator)
	odin_link["href"] = "https://odin-lang.org"
	testing.expect(t, commands.toggle_mark(&tr, "link", odin_link))
	next, ok = pm_state.apply_transaction(state, tr)
	free_all(context.temp_allocator)
	if !testing.expect(t, ok) {
		return
	}
	pm_history.record(&history, tr, 2000, true)
	state = next
	free_all(context.temp_allocator)

	// Verify committed tree survived scratch resets.
	mid_node := model.to_node(schema, state.doc)
	testing.expect_value(t, len(mid_node.content), 2)
	testing.expect_value(t, mid_node.content[0].content[0].text, "hello")
	testing.expect_value(t, len(mid_node.content[0].content[0].marks), 2)
	free_all(context.temp_allocator)

	// 4. Undo all 3 events back to original document.
	for i in 0 ..< 3 {
		undo, undone := pm_history.history_transaction(&history, state, false)
		if !testing.expect(t, undone) {
			return
		}
		reverted, applied := pm_state.apply_transaction(state, undo)
		if !testing.expect(t, applied) {
			return
		}
		pm_history.record(&history, undo, 3000 + i * 100)
		state = reverted
		free_all(context.temp_allocator)
	}
	testing.expect_value(t, model.to_node(schema, state.doc).content[0].content[0].text, "hello world")
	free_all(context.temp_allocator)

	// 5. Redo all 3 events back to marked, split document.
	for i in 0 ..< 3 {
		redo, redone := pm_history.history_transaction(&history, state, true)
		if !testing.expect(t, redone) {
			return
		}
		reapplied, applied := pm_state.apply_transaction(state, redo)
		if !testing.expect(t, applied) {
			return
		}
		pm_history.record(&history, redo, 4000 + i * 100)
		state = reapplied
		free_all(context.temp_allocator)
	}
	final_node := model.to_node(schema, state.doc)
	testing.expect_value(t, len(final_node.content), 2)
	testing.expect_value(t, final_node.content[0].content[0].text, "hello")
	testing.expect_value(t, len(final_node.content[0].content[0].marks), 2)
	serialized, encoded := pm_state.state_to_json(state)
	testing.expect(t, encoded && len(serialized) > 0)
	restored, decoded := pm_state.state_from_json(schema, serialized)
	testing.expect(t, decoded)
	testing.expect(t, b.equal_nodes({model.to_node(schema, restored.doc)}, {final_node}))
	free_all(context.temp_allocator)
}

@(test)
model_error_kinds_and_exact_messages :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()

	// Unknown_Node_Type
	_, unknown_create := model.create_node(schema, "bogus")
	testing.expect(t, !model.is_ok(unknown_create))
	testing.expect_value(t, unknown_create.kind, model.Model_Error_Kind.Unknown_Node_Type)
	testing.expect_value(t, model.error_message(unknown_create), "unknown node type")

	unknown_check := model.check_node(schema, {type = "bogus"})
	testing.expect_value(t, unknown_check.kind, model.Model_Error_Kind.Unknown_Node_Type)
	testing.expect_value(t, model.error_message(unknown_check), "Unknown node type bogus")

	// Missing_Required_Attr
	_, missing_attr := model.create_mark(schema, "link")
	testing.expect_value(t, missing_attr.kind, model.Model_Error_Kind.Missing_Required_Attr)
	testing.expect_value(t, model.error_message(missing_attr), "No value supplied for attribute href")

	// Invalid_Attr_Type
	_, bad_attr := model.create_node(schema, "heading", {"level" = "bad"})
	testing.expect_value(t, bad_attr.kind, model.Model_Error_Kind.Invalid_Attr_Type)
	testing.expect_value(
		t,
		model.error_message(bad_attr),
		"Expected value of type number for attribute level on type heading, got string",
	)

	// Invalid_Content
	_, bad_content := model.create_node_checked(schema, "doc", nil, {b.text("loose").nodes[0]})
	testing.expect_value(t, bad_content.kind, model.Model_Error_Kind.Invalid_Content)
	testing.expect_value(t, model.error_message(bad_content), "Invalid content for node doc")

	// Position_Out_Of_Range (out of bounds & inverted range)
	doc, doc_ok := model.from_node(schema, b.doc(b.p("hi")).nodes[0])
	if !testing.expect(t, doc_ok) {
		return
	}
	_, oob := model.replace_node(schema, doc, 99, 99, {})
	testing.expect_value(t, oob.kind, model.Model_Error_Kind.Position_Out_Of_Range)
	testing.expect_value(t, model.error_message(oob), "Position out of range")

	_, inverted := model.replace_node(schema, doc, 3, 1, {})
	testing.expect_value(t, inverted.kind, model.Model_Error_Kind.Position_Out_Of_Range)
	testing.expect_value(t, model.error_message(inverted), "Position out of range")

	// Cannot_Join (deleting from inside blockquote into paragraph fails content compatibility)
	unjoinable := b.doc(b.blockquote(b.p("a"), "<a>"), b.p("<b>b"))
	two_blocks, two_ok := model.from_node(schema, unjoinable.nodes[0])
	if !testing.expect(t, two_ok) {
		return
	}
	_, cannot_join := model.replace_node(schema, two_blocks, unjoinable.tags["a"], unjoinable.tags["b"], {})
	testing.expect_value(t, cannot_join.kind, model.Model_Error_Kind.Cannot_Join)
	testing.expect_value(t, model.error_message(cannot_join), "Cannot join paragraph onto blockquote")
}

@(test)
step_error_kinds_and_exact_messages :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()

	// Nil_Document
	_, nil_err := transform.apply_step_with_reason(schema, {}, transform.Replace_Step{})
	testing.expect(t, !transform.is_step_ok(nil_err))
	testing.expect_value(t, nil_err.kind, transform.Step_Error_Kind.Nil_Document)
	testing.expect_value(t, transform.step_error_message(nil_err), "Document has no root node")

	doc, doc_ok := model.from_node(schema, b.doc(b.p("a😀b")).nodes[0])
	if !testing.expect(t, doc_ok) {
		return
	}

	// Out_Of_Range
	_, oob_err := transform.apply_step_with_reason(schema, doc, transform.Replace_Step{from = 0, to = 99})
	testing.expect_value(t, oob_err.kind, transform.Step_Error_Kind.Out_Of_Range)
	testing.expect_value(t, transform.step_error_message(oob_err), "Step position out of range")

	// Bad_Scalar_Boundary (😀 spans UTF-16 positions 2..4; pos 3 splits the surrogate pair)
	_, surrogate_err := transform.apply_step_with_reason(schema, doc, transform.Replace_Step{from = 3, to = 3})
	testing.expect_value(t, surrogate_err.kind, transform.Step_Error_Kind.Bad_Scalar_Boundary)
	testing.expect_value(t, transform.step_error_message(surrogate_err), "Position splits a UTF-16 surrogate pair")

	// Non_Structural
	_, non_struct := transform.apply_step_with_reason(
		schema,
		doc,
		transform.Replace_Step{from = 1, to = 2, structure = true},
	)
	testing.expect_value(t, non_struct.kind, transform.Step_Error_Kind.Non_Structural)
	testing.expect_value(t, transform.step_error_message(non_struct), "Structural step spans non-structural content")

	// Content_Does_Not_Fit_Gap
	gap_step := transform.Replace_Around_Step {
		from = 1,
		to = 2,
		gap_from = 1,
		gap_to = 2,
		slice = {content = b.blockquote().nodes},
		insert = 1,
		structure = true,
	}
	_, gap_err := transform.apply_step_with_reason(schema, doc, gap_step)
	testing.expect_value(t, gap_err.kind, transform.Step_Error_Kind.Content_Does_Not_Fit_Gap)
	testing.expect_value(t, transform.step_error_message(gap_err), "Content does not fit in gap")

	// Invalid_Mark
	_, mark_err := transform.apply_step_with_reason(
		schema,
		doc,
		transform.Add_Mark_Step{from = 1, to = 2, mark = {type = "not_a_mark"}},
	)
	testing.expect_value(t, mark_err.kind, transform.Step_Error_Kind.Invalid_Mark)
	testing.expect_value(t, transform.step_error_message(mark_err), "Invalid mark for schema")

	// Valid step succeeds with .None
	_, ok_err := transform.apply_step_with_reason(
		schema,
		doc,
		transform.Add_Mark_Step{from = 1, to = 2, mark = {type = "em"}},
	)
	testing.expect(t, transform.is_step_ok(ok_err))
	testing.expect_value(t, ok_err.kind, transform.Step_Error_Kind.None)
	testing.expect_value(t, transform.step_error_message(ok_err), "")
}

@(test)
state_history_decoupling_via_history_meta_and_appended :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := schema_basic.schema()
	doc, doc_ok := model.from_node(schema, b.doc(b.p("hi")).nodes[0])
	if !testing.expect(t, doc_ok) {
		return
	}
	base, ready := pm_state.create_state(schema, doc, {3, 3})
	if !testing.expect(t, ready) {
		return
	}

	// Plugin that appends "!" whenever a transaction carries metadata "echo".
	echo_plugin := pm_state.Plugin {
		key = "echo",
		append_transactions = proc(
			_: ^pm_state.Plugin,
			trs: []pm_state.Transaction,
			_: pm_state.State,
			cur: pm_state.State,
		) -> (
			pm_state.Transaction,
			bool,
		) {
			if _, tagged := pm_state.get_meta(trs[0], "echo"); !tagged {
				return {}, false
			}
			extra := pm_state.transaction(cur)
			ok := pm_state.insert_text(&extra, "!")
			return extra, ok
		},
	}
	st, cfg_ok := pm_state.configure(base, {echo_plugin})
	if !testing.expect(t, cfg_ok) {
		return
	}

	hist := pm_history.History{group_delay = i64(0)}

	// 1. User edit + appended plugin transaction recorded via record + record_appended.
	tr1 := pm_state.transaction(st)
	testing.expect(t, pm_state.insert_text(&tr1, "A"))
	pm_state.set_meta(&tr1, "echo", true)
	applied1, ok1 := pm_state.apply_transactions(st, tr1)
	if !testing.expect(t, ok1 && len(applied1.transactions) == 2) {
		return
	}
	pm_history.record(&hist, tr1, 100)
	pm_history.record_appended(&hist, applied1.transactions[1], tr1, 100)
	st = applied1.state
	testing.expect_value(t, model.text_content(schema, model.to_node(schema, st.doc)), "hiA!")
	testing.expect_value(t, pm_history.history_depth(&hist, false), 1)
	testing.expect_value(t, pm_history.history_depth(&hist, true), 0)

	// 2. Undo transaction carries ^pm_history.History_Move in "history$" metadata (no Transaction field).
	undo_tr, has_undo := pm_history.history_transaction(&hist, st, false)
	if !testing.expect(t, has_undo) {
		return
	}
	meta_val, has_meta := pm_state.get_meta(undo_tr, "history$")
	if !testing.expect(t, has_meta) {
		return
	}
	move_ptr, is_ptr := meta_val.(rawptr)
	if !testing.expect(t, is_ptr && move_ptr != nil) {
		return
	}
	undo_move := (^pm_history.History_Move)(move_ptr)
	testing.expect_value(t, undo_move.redo, false)
	testing.expect(t, len(undo_move.reverse.inverses) > 0)

	// Apply undo with an appended transaction triggered during undo (also handled by record_appended).
	pm_state.set_meta(&undo_tr, "echo", true)
	applied_undo, undo_ok := pm_state.apply_transactions(st, undo_tr)
	if !testing.expect(t, undo_ok && len(applied_undo.transactions) == 2) {
		return
	}
	pm_history.record(&hist, undo_tr, 200)
	pm_history.record_appended(&hist, applied_undo.transactions[1], undo_tr, 200)
	st = applied_undo.state
	testing.expect_value(t, model.text_content(schema, model.to_node(schema, st.doc)), "hi!")
	testing.expect_value(t, pm_history.history_depth(&hist, false), 0)
	testing.expect_value(t, pm_history.history_depth(&hist, true), 1)

	// 3. Redo transaction carries ^pm_history.History_Move with redo == true in "history$".
	redo_tr, has_redo := pm_history.history_transaction(&hist, st, true)
	if !testing.expect(t, has_redo) {
		return
	}
	redo_meta, has_redo_meta := pm_state.get_meta(redo_tr, "history$")
	if !testing.expect(t, has_redo_meta) {
		return
	}
	redo_ptr, redo_is_ptr := redo_meta.(rawptr)
	if !testing.expect(t, redo_is_ptr && redo_ptr != nil) {
		return
	}
	redo_move := (^pm_history.History_Move)(redo_ptr)
	testing.expect_value(t, redo_move.redo, true)
	testing.expect(t, len(redo_move.reverse.inverses) > 0)

	applied_redo, redo_ok := pm_state.apply_transactions(st, redo_tr)
	if !testing.expect(t, redo_ok) {
		return
	}
	pm_history.record(&hist, redo_tr, 300)
	st = applied_redo.state
	testing.expect_value(t, model.text_content(schema, model.to_node(schema, st.doc)), "hiA!")
	testing.expect_value(t, pm_history.history_depth(&hist, false), 1)
	testing.expect_value(t, pm_history.history_depth(&hist, true), 0)
}

@(test)
nfa_u64_bitset_matches_over_64_state_fallback :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	small_types := []model.Content_Type {
		{name = "doc", content = "a{1,2} b*"},
		{name = "a", content = "text*"},
		{name = "b", content = "text*"},
		{name = "c", content = "text*"},
		{name = "text", flags = {.Inline}},
	}
	large_types := []model.Content_Type {
		{name = "doc", content = "(a{1,2} b*) | c{70}"},
		{name = "a", content = "text*"},
		{name = "b", content = "text*"},
		{name = "c", content = "text*"},
		{name = "text", flags = {.Inline}},
	}
	small, small_ok := model.compile_schema(small_types)
	large, large_ok := model.compile_schema(large_types)
	if !testing.expect(t, small_ok && large_ok) {
		return
	}

	// Verify small takes the <=64-state u64 bitset path and large takes the >64-state slice fallback.
	testing.expect(t, len(small.nodes["doc"].expression.edges) <= 64)
	testing.expect(t, len(large.nodes["doc"].expression.edges) > 64)

	na := model.Node{type = "a"}
	nb := model.Node{type = "b"}
	Case :: struct {
		nodes: []model.Node,
		want: bool,
	}
	cases := []Case {
		{nodes = {}, want = false},
		{nodes = {na}, want = true},
		{nodes = {na, na}, want = true},
		{nodes = {na, na, na}, want = false},
		{nodes = {na, nb, nb}, want = true},
		{nodes = {nb}, want = false},
		{nodes = {na, na, nb}, want = true},
		{nodes = {na, nb, na}, want = false},
	}
	for item in cases {
		got_small := model.content_fits(small, "doc", item.nodes)
		got_large := model.content_fits(large, "doc", item.nodes)
		testing.expect_value(t, got_small, item.want)
		testing.expect_value(t, got_large, item.want)
		testing.expect_value(t, got_small, got_large)
	}

	// Verify can_replace_children, default_node, compatible, and from_node agree across both paths.
	base_doc := model.Node{type = "doc", content = {na, nb}}
	testing.expect_value(
		t,
		model.can_replace_children(small, base_doc, 1, 1, {na}),
		model.can_replace_children(large, base_doc, 1, 1, {na}),
	)
	testing.expect_value(
		t,
		model.can_replace_children(small, base_doc, 0, 1, nil),
		model.can_replace_children(large, base_doc, 0, 1, nil),
	)
	testing.expect(t, model.can_replace_children(large, base_doc, 1, 1, {na}))
	testing.expect(t, !model.can_replace_children(large, base_doc, 0, 1, nil))

	def_small, def_small_ok := model.default_node(small, "doc")
	def_large, def_large_ok := model.default_node(large, "doc")
	testing.expect(t, def_small_ok && def_large_ok)
	testing.expect(t, b.equal_nodes({def_small}, {def_large}))

	testing.expect_value(t, model.compatible(small, "a", "b"), model.compatible(large, "a", "b"))

	// Exercise deep >64-state exact repetition directly: c{65}.
	exact65_schema, exact65_ok := model.compile_schema(
		{
			{name = "doc", content = "c{65}"},
			{name = "c", content = "text*"},
			{name = "text", flags = {.Inline}},
		},
	)
	if !testing.expect(t, exact65_ok) {
		return
	}
	testing.expect(t, len(exact65_schema.nodes["doc"].expression.edges) > 64)

	nodes66 := make([]model.Node, 66)
	for &n in nodes66 {
		n = {type = "c"}
	}
	testing.expect(t, !model.content_fits(exact65_schema, "doc", nodes66[:64]))
	testing.expect(t, model.content_fits(exact65_schema, "doc", nodes66[:65]))
	testing.expect(t, !model.content_fits(exact65_schema, "doc", nodes66[:66]))

	filled, filled_ok := model.default_node(exact65_schema, "doc")
	testing.expect(t, filled_ok)
	testing.expect_value(t, len(filled.content), 65)
	_, validated := model.from_node(exact65_schema, filled)
	testing.expect(t, validated)
}

@(test)
tree_mark_range_and_set_block_range_tree_walk :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	base := schema_basic.schema()
	types := make([]model.Content_Type, len(base.types))
	copy(types, base.types)
	for &spec in types {
		if spec.name == "hard_break" {
			spec.flags += {.Linebreak}
		}
	}
	schema, compiled := model.compile_schema(types, base.marks, base.mark_rules)
	if !testing.expect(t, compiled) {
		return
	}

	em, em_err := model.create_mark(schema, "em")
	if !testing.expect(t, model.is_ok(em_err)) {
		return
	}

	// 1. Direct Tree_Node mark range: from == to empty interval is a valid no-op with valid inverse.
	doc, doc_ok := model.from_node(schema, b.doc(b.p("abc", b.img(), "def"), b.pre("raw")).nodes[0])
	if !testing.expect(t, doc_ok) {
		return
	}
	empty_add := transform.Add_Mark_Step{from = 2, to = 2, mark = em}
	empty_res, empty_err := transform.apply_step_with_reason(schema, doc, empty_add)
	testing.expect(t, transform.is_step_ok(empty_err))
	testing.expect(t, b.equal_nodes({model.to_node(schema, empty_res.doc)}, {model.to_node(schema, doc)}))
	empty_inv := transform.invert_step(schema, doc, empty_add, empty_res.mapping)
	empty_back, empty_back_ok := transform.apply_step(schema, empty_res.doc, empty_inv)
	testing.expect(t, empty_back_ok)
	testing.expect(t, b.equal_nodes({model.to_node(schema, empty_back.doc)}, {model.to_node(schema, doc)}))

	// 2. Adjacent run coalescing and .No_Marks skipping + exact inversion:
	// Mark middle "b" (pos 2..3) -> 3 runs ("a", em("b"), "c"), then remove mark -> coalesces back to 1 run ("abc").
	plain_doc, plain_ok := model.from_node(schema, b.doc(b.p("abc"), b.pre("raw")).nodes[0])
	if !testing.expect(t, plain_ok) {
		return
	}
	mid_steps := transform.mark_steps(schema, plain_doc, 2, 3, em, true, false)
	testing.expect_value(t, len(mid_steps), 1)
	marked_res, marked_ok := transform.apply_step(schema, plain_doc, mid_steps[0])
	if !testing.expect(t, marked_ok) {
		return
	}
	marked_node := model.to_node(schema, marked_res.doc)
	testing.expect_value(t, len(marked_node.content[0].content), 3)

	// Extend mark across entire paragraph + code_block (.No_Marks):
	// paragraph coalesces into 1 marked run "abc", code_block stays unmarked.
	full_to := model.document_size(marked_res.doc)
	ext_step := transform.Add_Mark_Step{from = 1, to = full_to, mark = em}
	ext_res, ext_ok := transform.apply_step(schema, marked_res.doc, ext_step)
	if !testing.expect(t, ext_ok) {
		return
	}
	ext_node := model.to_node(schema, ext_res.doc)
	testing.expect_value(t, len(ext_node.content[0].content), 1)
	testing.expect_value(t, ext_node.content[0].content[0].text, "abc")
	testing.expect_value(t, len(ext_node.content[0].content[0].marks), 1)
	testing.expect_value(t, ext_node.content[0].content[0].marks[0].type, "em")
	testing.expect_value(t, len(ext_node.content[1].content[0].marks), 0)

	// Invert ext_step -> restores 3-run split ("a", em("b"), "c") and unmarked code_block!
	ext_inv := transform.invert_step(schema, marked_res.doc, ext_step, ext_res.mapping)
	inv_res, inv_ok := transform.apply_step(schema, ext_res.doc, ext_inv)
	testing.expect(t, inv_ok)
	testing.expect(t, b.equal_nodes({model.to_node(schema, inv_res.doc)}, {marked_node}))

	// Remove mark across full paragraph -> coalesces back to 1 unmarked run "abc".
	rem_step := transform.Remove_Mark_Step{from = 1, to = 4, mark = em}
	rem_res, rem_ok := transform.apply_step(schema, ext_res.doc, rem_step)
	testing.expect(t, rem_ok)
	rem_node := model.to_node(schema, rem_res.doc)
	testing.expect_value(t, len(rem_node.content[0].content), 1)
	testing.expect_value(t, rem_node.content[0].content[0].text, "abc")
	testing.expect_value(t, len(rem_node.content[0].content[0].marks), 0)

	// 3. set_block_range multi-block tree walk across nested blocks, untouched siblings, and .Linebreak conversion.
	multi_input := b.doc(
		b.p("untouched-head"),
		b.blockquote(b.p("<a>inside-1"), b.p("inside-2")),
		b.pre("line1\nline2<b>"),
		b.p("untouched-tail"),
	)
	multi_doc, multi_ok := model.from_node(schema, multi_input.nodes[0])
	if !testing.expect(t, multi_ok) {
		return
	}
	from := multi_input.tags["a"]
	to := multi_input.tags["b"]
	st, st_ok := pm_state.create_state(schema, multi_doc, {from, to})
	if !testing.expect(t, st_ok) {
		return
	}
	tr := pm_state.transaction(st)
	level_cb :: proc(_: model.Node, _: int, user_data: rawptr) -> model.Attrs {
		counter := (^int)(user_data)
		counter^ += 1
		return {"level" = counter^}
	}
	visited := 0
	if !testing.expect(t, pm_state.set_block_range(&tr, from, to, "heading", nil, level_cb, &visited)) {
		return
	}
	testing.expect_value(t, visited, 3)
	out := model.to_node(schema, tr.current.doc)
	want := b.doc(
		b.p("untouched-head"),
		b.blockquote(b.h1("inside-1"), b.h2("inside-2")),
		b.node("heading", {"level" = 3}, "line1", b.br(), "line2"),
		b.p("untouched-tail"),
	).nodes[0]
	testing.expect(t, b.equal_nodes({out}, {want}))
}

@(test)
custom_schema_attributed_noninclusive_marks_and_node_flags :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()

	types := slice.clone(
		[]model.Content_Type {
			{name = "doc", content = "block+", flags = {.No_Marks}},
			{name = "paragraph", group = "block", content = "inline*"},
			{name = "fence", group = "block", content = "text*", flags = {.Defining, .No_Marks, .Code}},
			{name = "text", group = "inline", flags = {.Inline, .Leaf}},
			{name = "soft_br", group = "inline", flags = {.Inline, .Leaf, .Linebreak, .Non_Selectable}},
			{name = "badge", group = "inline", flags = {.Inline, .Leaf}},
		},
	)
	highlight_attrs := slice.clone(
		[]model.Attribute_Spec{{name = "color", types = {.String}, required = true}},
	)
	mention_attrs := slice.clone(
		[]model.Attribute_Spec{{name = "id", types = {.String}, required = true}},
	)
	mark_names := slice.clone([]string{"highlight", "mention", "bold"})
	mark_rules := slice.clone(
		[]model.Mark_Rule {
			{name = "highlight", excludes = "highlight", attributes = highlight_attrs},
			{name = "mention", excludes = "mention", noninclusive = true, attributes = mention_attrs},
			{name = "bold", excludes = "bold"},
		},
	)
	schema, compiled := model.compile_schema(types, mark_names, mark_rules)
	if !testing.expect(t, compiled) {
		return
	}

	// 1. Custom attributed inclusive mark: toggle_mark, typing, cursor toggle, delete, split_block(keep_marks).
	doc, valid := model.from_node(schema, b.doc(b.p("hello world")).nodes[0])
	if !testing.expect(t, valid) {
		return
	}
	st, ready := pm_state.create_state(schema, doc, {1, 6})
	if !testing.expect(t, ready) {
		return
	}
	tr := pm_state.transaction(st)
	testing.expect(t, commands.toggle_mark(&tr, "highlight", model.Attrs{"color" = "yellow"}))
	st = b.applied(t, tr)

	// Cursor at end of "hello" (pos 6) inherits inclusive highlight{color="yellow"} when typing.
	tr = pm_state.transaction(st)
	testing.expect(t, pm_state.set_selection(&tr, {6, 6}))
	testing.expect(t, pm_state.insert_text(&tr, "!"))
	st = b.applied(t, tr)
	p := model.to_node(schema, st.doc).content[0]
	testing.expect_value(t, p.content[0].text, "hello!")
	testing.expect_value(t, len(p.content[0].marks), 1)
	testing.expect_value(t, p.content[0].marks[0].type, "highlight")
	testing.expect_value(t, p.content[0].marks[0].attrs["color"], model.Attr_Value("yellow"))

	// Toggling bold at cursor inside highlight preserves highlight's color attribute.
	tr = pm_state.transaction(st)
	testing.expect(t, commands.toggle_mark(&tr, "bold"))
	testing.expect(t, pm_state.insert_text(&tr, "B"))
	st = b.applied(t, tr)
	p = model.to_node(schema, st.doc).content[0]
	testing.expect_value(t, p.content[1].text, "B")
	testing.expect_value(t, len(p.content[1].marks), 2)
	testing.expect_value(t, p.content[1].marks[0].attrs["color"], model.Attr_Value("yellow"))
	testing.expect_value(t, p.content[1].marks[1].type, "bold")

	// split_block with keep_marks preserves custom attributed marks into the new block.
	tr = pm_state.transaction(st)
	testing.expect(t, commands.split_block(&tr, {}, true))
	testing.expect(t, pm_state.insert_text(&tr, "Z"))
	st = b.applied(t, tr)
	second_p := model.to_node(schema, st.doc).content[1]
	testing.expect_value(t, second_p.content[0].text, "Z")
	testing.expect_value(t, len(second_p.content[0].marks), 2)
	testing.expect_value(t, second_p.content[0].marks[0].attrs["color"], model.Attr_Value("yellow"))

	// 2. Custom non-inclusive mark ("mention"): dropped at trailing edge, kept inside identical run,
	//    dropped across distinct attr values.
	m1 := model.Mark{type = "mention", attrs = {"id" = "u1"}}
	m2 := model.Mark{type = "mention", attrs = {"id" = "u2"}}
	mdoc, mvalid := model.from_node(
		schema,
		model.Node {
			type = "doc",
			content = {
				{
					type = "paragraph",
					content = {
						{type = "text", text = "ab", marks = {m1}},
						{type = "text", text = "cd", marks = {m2}},
						{type = "text", text = "ef"},
					},
				},
			},
		},
	)
	if !testing.expect(t, mvalid) {
		return
	}
	// Inside "ab" (pos 2): both sides carry m1 -> inherits m1.
	st_in, ok_in := pm_state.create_state(schema, mdoc, {2, 2})
	testing.expect(t, ok_in)
	in_marks := pm_state.input_marks(st_in)
	testing.expect_value(t, len(in_marks), 1)
	testing.expect_value(t, in_marks[0].attrs["id"], model.Attr_Value("u1"))

	// Boundary between m1 and m2 (pos 3): differing attrs -> drops non-inclusive mention.
	st_diff, ok_diff := pm_state.create_state(schema, mdoc, {3, 3})
	testing.expect(t, ok_diff)
	testing.expect_value(t, len(pm_state.input_marks(st_diff)), 0)

	// Boundary between m2 and plain text (pos 5): trailing edge -> drops non-inclusive mention.
	st_edge, ok_edge := pm_state.create_state(schema, mdoc, {5, 5})
	testing.expect(t, ok_edge)
	testing.expect_value(t, len(pm_state.input_marks(st_edge)), 0)

	// 3. Custom .Code block ("fence") converts .Linebreak ("soft_br") <-> "\n" and "\r\n".
	br_doc, br_ok := model.from_node(
		schema,
		model.Node {
			type = "doc",
			content = {
				{
					type = "paragraph",
					content = {
						{type = "text", text = "one"},
						{type = "soft_br", leaf = true},
						{type = "text", text = "two"},
					},
				},
			},
		},
	)
	if !testing.expect(t, br_ok) {
		return
	}
	st_br, br_ready := pm_state.create_state(schema, br_doc, {1, 1})
	testing.expect(t, br_ready)
	tr_code := pm_state.transaction(st_br)
	testing.expect(t, pm_state.set_block_range(&tr_code, 1, 1, "fence", nil))
	st_code := b.applied(t, tr_code)
	fence_node := model.to_node(schema, st_code.doc).content[0]
	testing.expect_value(t, fence_node.type, "fence")
	testing.expect_value(t, fence_node.content[0].text, "one\ntwo")

	// Back to paragraph converts \n to soft_br.
	tr_para := pm_state.transaction(st_code)
	testing.expect(t, pm_state.set_block_range(&tr_para, 1, 1, "paragraph", nil))
	st_para := b.applied(t, tr_para)
	para_node := model.to_node(schema, st_para.doc).content[0]
	testing.expect_value(t, para_node.type, "paragraph")
	testing.expect_value(t, len(para_node.content), 3)
	testing.expect_value(t, para_node.content[1].type, "soft_br")

	// Without .Linebreak, converting "fence" with \r\n to paragraph replaces with space.
	no_br_types := slice.clone(types)
	no_br_types[4].flags -= {.Linebreak}
	no_br_schema, no_br_ok := model.compile_schema(no_br_types, mark_names, mark_rules)
	testing.expect(t, no_br_ok)
	crlf_doc, crlf_ok := model.from_node(
		no_br_schema,
		model.Node{type = "doc", content = {{type = "fence", content = {{type = "text", text = "a\r\nb\nc"}}}}},
	)
	testing.expect(t, crlf_ok)
	st_crlf, crlf_ready := pm_state.create_state(no_br_schema, crlf_doc, {1, 1})
	testing.expect(t, crlf_ready)
	tr_crlf := pm_state.transaction(st_crlf)
	testing.expect(t, pm_state.set_block_range(&tr_crlf, 1, 1, "paragraph", nil))
	st_crlf = b.applied(t, tr_crlf)
	testing.expect_value(t, model.to_node(no_br_schema, st_crlf.doc).content[0].content[0].text, "a b c")

	// 4. .Non_Selectable leaf ("soft_br") is skipped by select_near, whereas selectable "badge" is selected.
	leaf_schema, leaf_ok := model.compile_schema(
		slice.clone(
			[]model.Content_Type {
				{name = "doc", content = "leaf_item+", flags = {.No_Marks}},
				{name = "soft_br", group = "leaf_item", flags = {.Leaf, .Non_Selectable}},
				{name = "badge", group = "leaf_item", flags = {.Leaf}},
			},
		),
	)
	testing.expect(t, leaf_ok)
	leaf_doc, leaf_valid := model.from_node(
		leaf_schema,
		model.Node {
			type = "doc",
			content = {{type = "soft_br", leaf = true}, {type = "badge", leaf = true}},
		},
	)
	testing.expect(t, leaf_valid)
	tr_sel := pm_state.transaction(pm_state.State{schema = leaf_schema, doc = leaf_doc})
	testing.expect(t, pm_state.select_near(&tr_sel, 0, 1))
	node_sel, is_node := tr_sel.current.selection.(pm_state.Node_Selection)
	testing.expect(t, is_node)
	testing.expect_value(t, node_sel.pos, 1)

	// 5. Schema with >64 marks: mark at rank 65 works in toggle_mark, insert_text, and JSON round-trip.
	many_names := make([]string, 66)
	many_rules := make([]model.Mark_Rule, 66)
	for i in 0 ..< 66 {
		name := fmt.aprintf("m%d", i)
		many_names[i] = name
		many_rules[i] = {name = name, excludes = name}
	}
	many_schema, many_ok := model.compile_schema(types, many_names, many_rules)
	testing.expect(t, many_ok)
	many_doc, many_valid := model.from_node(many_schema, b.doc(b.p("hi")).nodes[0])
	testing.expect(t, many_valid)
	st65, ok65 := pm_state.create_state(many_schema, many_doc, {1, 3})
	testing.expect(t, ok65)
	tr65 := pm_state.transaction(st65)
	testing.expect(t, commands.toggle_mark(&tr65, "m65"))
	st65 = b.applied(t, tr65)
	testing.expect_value(t, model.to_node(many_schema, st65.doc).content[0].content[0].marks[0].type, "m65")

	// Cursor toggle + JSON round-trip for mark #65.
	tr65 = pm_state.transaction(st65)
	testing.expect(t, pm_state.set_selection(&tr65, {3, 3}))
	testing.expect(t, commands.toggle_mark(&tr65, "m65"))
	st65 = b.applied(t, tr65)
	testing.expect_value(t, len(pm_state.input_marks(st65)), 0)
	tr65 = pm_state.transaction(st65)
	testing.expect(t, commands.toggle_mark(&tr65, "m65"))
	st65 = b.applied(t, tr65)
	encoded, enc_ok := pm_state.state_to_json(st65)
	testing.expect(t, enc_ok)
	restored, res_ok := pm_state.state_from_json(many_schema, encoded)
	testing.expect(t, res_ok)
	testing.expect_value(t, len(pm_state.input_marks(restored)), 1)
	testing.expect_value(t, pm_state.input_marks(restored)[0].type, "m65")
}
