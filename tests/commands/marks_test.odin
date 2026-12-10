#+feature dynamic-literals
package commands_tests

import "pm:commands"
import editor "pm:state"
import b "../builders"
import "core:testing"

// Upstream: commands/test/test-commands.ts

// Case: toggleMark / can add a mark
@(test)
toggle_mark_can_add_a_mark :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("one <a>two<b>")))

	handled := commands.toggle_mark(&tr, "em")

	b.expect_command(t, tr, handled, b.doc(b.p("one ", b.em("two"))))
}

// Case: toggleMark / can stack marks
@(test)
toggle_mark_can_stack_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("one <a>tw", b.strong("o<b>"))))

	handled := commands.toggle_mark(&tr, "em")

	b.expect_command(t, tr, handled, b.doc(b.p("one ", b.em("tw", b.strong("o")))))
}

// Case: toggleMark / can remove marks
@(test)
toggle_mark_can_remove_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p(b.em("one <a>two<b>"))))

	handled := commands.toggle_mark(&tr, "em")

	b.expect_command(t, tr, handled, b.doc(b.p(b.em("one "), "two")))
}

// Case: toggleMark / skips whitespace at selection ends when adding marks
@(test)
toggle_mark_skips_whitespace_at_selection_ends_when_adding_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("one<a> two  <b>three")))

	handled := commands.toggle_mark(&tr, "em")

	b.expect_command(t, tr, handled, b.doc(b.p("one ", b.em("two"), "  three")))
}

// Case: toggleMark / doesn't skip whitespace-only selections
@(test)
toggle_mark_doesn_t_skip_whitespace_only_selections :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("one<a> <b>two")))

	handled := commands.toggle_mark(&tr, "em")

	b.expect_command(t, tr, handled, b.doc(b.p("one", b.em(" "), "two")))
}

// Case: toggleMark / includes whitespace when asked
@(test)
toggle_mark_includes_whitespace_when_asked :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("one<a> two  <b>three")))

	handled := commands.toggle_mark(&tr, "em", nil, {include_whitespace = true})

	b.expect_command(t, tr, handled, b.doc(b.p("one", b.em(" two  "), "three")))
}

// Case: toggleMark / can add marks with remove-when-present off
@(test)
toggle_mark_can_add_marks_with_remove_when_present_off :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("<a>", b.em("one"), " two<b>")))

	handled := commands.toggle_mark(&tr, "em", nil, {require_all = true})

	b.expect_command(t, tr, handled, b.doc(b.p(b.em("one two"))))

	tr2 := b.transaction(t, b.schema(t), b.doc(b.p("<a>three<b>")))
	handled2 := commands.toggle_mark(&tr2, "em", nil, {require_all = true})

	b.expect_command(t, tr2, handled2, b.doc(b.p(b.em("three"))))
}

// Case: toggleMark / can remove marks with remove-when-present off
@(test)
toggle_mark_can_remove_marks_with_remove_when_present_off :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p(b.em("o<a>ne two<b>"))))

	handled := commands.toggle_mark(&tr, "em", nil, {require_all = true})

	b.expect_command(t, tr, handled, b.doc(b.p(b.em("o"), "ne two")))
}

// Case: toggleMark / can remove marks with trailing space when remove-when-present is off
@(test)
toggle_mark_can_remove_marks_with_trailing_space_when_remove_when_present_is_off :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p(b.em("o<a>ne two"), "  <b>three")))

	handled := commands.toggle_mark(&tr, "em", nil, {require_all = true})

	b.expect_command(t, tr, handled, b.doc(b.p(b.em("o"), "ne two  three")))
}

// Case: toggleMark / enters inline atoms by default
@(test)
toggle_mark_enters_inline_atoms_by_default :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		footnote_schema(t),
		b.doc(b.node("para", nil, "h<a>ello", b.node("footnote", nil, "okay"), "<b>")),
	)

	handled := commands.toggle_mark(&tr, "em")

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.node("para", nil, "h", b.em("ello", b.node("footnote", nil, b.em("okay"))))),
	)
}

// Case: toggleMark / doesn't enter inline atoms to add a mark when told not to
@(test)
toggle_mark_doesn_t_enter_inline_atoms_to_add_a_mark_when_told_not_to :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		footnote_schema(t),
		b.doc(b.node("para", nil, "h<a>ello", b.node("footnote", nil, "okay"), "<b>")),
	)

	handled := commands.toggle_mark(&tr, "em", nil, {skip_atoms = true})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.node("para", nil, "h", b.em("ello", b.node("footnote", nil, "okay")))),
	)
}

// Case: toggleMark / can apply styles inside inline atoms
@(test)
toggle_mark_can_apply_styles_inside_inline_atoms :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		footnote_schema(t),
		b.doc(b.node("para", nil, "hello", b.node("footnote", nil, "o<a>kay<b>"))),
	)

	handled := commands.toggle_mark(&tr, "em", nil, {skip_atoms = true})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.node("para", nil, "hello", b.node("footnote", nil, "o", b.em("kay")))),
	)
}

// Case: toggleMark / can add a mark even if already active inside an inline atom
@(test)
toggle_mark_can_add_a_mark_even_if_already_active_inside_an_inline_atom :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		footnote_schema(t),
		b.doc(b.node("para", nil, "h<a>ello", b.node("footnote", nil, b.em("okay")), "<b>")),
	)

	handled := commands.toggle_mark(&tr, "em", nil, {skip_atoms = true})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.node("para", nil, "h", b.em("ello", b.node("footnote", nil, b.em("okay"))))),
	)
}

// Case: toggleMark / doesn't enter inline atoms to remove a mark when told not to
@(test)
toggle_mark_doesn_t_enter_inline_atoms_to_remove_a_mark_when_told_not_to :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		footnote_schema(t),
		b.doc(b.node("para", nil, b.em("h<a>ello", b.node("footnote", nil, b.em("okay")), "<b>"))),
	)

	handled := commands.toggle_mark(&tr, "em", nil, {skip_atoms = true})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.node("para", nil, b.em("h"), "ello", b.node("footnote", nil, b.em("okay")))),
	)
}

// Case: toggleMark / can toggle pending marks
@(test)
toggle_mark_can_toggle_pending_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	state := b.state(t, b.schema(t), b.doc(b.p("hell<a>o")))
	tr := editor.transaction(state)
	testing.expect(t, commands.toggle_mark(&tr, "em"))
	state = b.applied(t, tr)
	expect_stored_count(t, state, 1)
	tr = editor.transaction(state)
	testing.expect(t, commands.toggle_mark(&tr, "strong"))
	state = b.applied(t, tr)
	expect_stored_count(t, state, 2)
	tr = editor.transaction(state)
	testing.expect(t, commands.toggle_mark(&tr, "em"))
	state = b.applied(t, tr)
	expect_stored_count(t, state, 1)
}
