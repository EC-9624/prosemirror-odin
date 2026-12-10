package transform_tests

import b "../builders"
import "pm:model"
import "pm:state"
import tx "pm:transform"
import "core:strings"
import "core:testing"

// Upstream: transform/test/test-replace_step.ts

// Case: ReplaceAroundStep / verifies that the inserted content fits
@(test)
replace_around_requires_content_to_fit_in_gap :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("a")))
	step := tx.Replace_Around_Step{from = 1, to = 2, gap_from = 1, gap_to = 2,
		slice = {content = b.blockquote().nodes}, insert = 1, structure = true}
	_, err := tx.apply_step_with_reason(edit.current.schema, edit.current.doc, step)
	message := tx.step_error_message(err)
	testing.expect(t, strings.contains(message, "Content does not fit in gap"), message)
	testing.expect(t, !state.add_step(&edit.tr, step))
}

// Case: ReplaceAroundStep / considers slice openness when verifying content fit
@(test)
replace_around_accepts_an_open_slice :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.p("x"))))
	step := tx.Replace_Around_Step{from = 0, to = 1, gap_from = 1, gap_to = 1,
		slice = {content = b.blockquote().nodes, open_end = 1}, insert = 1, structure = true}
	testing.expect(t, state.add_step(&edit.tr, step))
	testing.expect(t, b.equal_nodes({model.to_node(edit.current.schema, edit.current.doc)}, edit.input.nodes))
}

expect_collapsed_step_dropped :: proc(t: ^testing.T, pos: int) {
	edit := transform(t, b.doc(b.p("abcd")))
	step := tx.Replace_Around_Step{from = pos, to = pos, gap_from = pos, gap_to = pos, structure = true}
	schema, doc := edit.current.schema, edit.current.doc
	applied, ok := tx.apply_step(schema, doc, step)
	if !testing.expect(t, ok) { return }
	testing.expect(t, b.equal_nodes({model.to_node(schema, applied.doc)}, edit.input.nodes))
	back, inverted := tx.apply_step(schema, applied.doc, tx.invert_step(schema, doc, step, applied.mapping))
	testing.expect(t, inverted && b.equal_nodes({model.to_node(schema, back.doc)}, edit.input.nodes))
	_, survives := tx.map_step(step, mapping({{pos, 0, 10}}))
	testing.expect(t, !survives)
}

// Case: ReplaceAroundStep / map / drops a collapsed range mapped over an insertion at 0
@(test)
collapsed_range_at_zero :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_collapsed_step_dropped(t, 0)
}

// Case: ReplaceAroundStep / map / drops a collapsed range mapped over an insertion at 5
@(test)
collapsed_range_at_five :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	expect_collapsed_step_dropped(t, 5)
}

expect_rebased_step :: proc(t: ^testing.T, change, other: state.Transaction, expected: b.Fragment) {
	if !testing.expect(t, len(change.steps) > 0) { return }
	mapped, ok := tx.map_step(change.steps[0], {maps = other.maps[:], to = len(other.maps)})
	tr := state.transaction(other.current)
	testing.expect(t, ok && state.add_step(&tr, mapped))
	testing.expect(t, b.equal_nodes({model.to_node(tr.current.schema, tr.current.doc)}, expected.nodes))
}

// Case: ReplaceAroundStep / map / doesn't break wrap steps on insertions
@(test)
wrap_survives_an_insertion :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("a")))
	from, to, ok := range_at(edit.current, 1, 1)
	testing.expect(t, ok && state.wrap_range(&edit.tr, from, to, {{type = "blockquote"}}))
	other := state.transaction(edit.before)
	replace(t, &other, 0, 0, {content = b.p("b").nodes})
	expect_rebased_step(t, edit.tr, other, b.doc(b.p("b"), b.blockquote(b.p("a"))))
}

// Case: ReplaceAroundStep / map / doesn't overwrite content inserted at start of unwrap step
@(test)
unwrap_preserves_text_at_the_start :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.p("a"))))
	from, to, ok := range_at(edit.current, 2, 2)
	testing.expect(t, ok && state.lift_range(&edit.tr, from, to, 0))
	other := state.transaction(edit.before)
	replace(t, &other, 2, 2, {content = b.text("x").nodes})
	expect_rebased_step(t, edit.tr, other, b.doc(b.p("xa")))
}
