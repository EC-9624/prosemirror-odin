package core_tests

import "pm:model"
import "pm:schema_basic"
import "pm:state"
import b "../builders"
import "core:testing"

@(test)
rejected_join_keeps_the_original_break_and_prior_edits :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	base := schema_basic.schema()
	types := make([]model.Content_Type, len(base.types))
	copy(types, base.types)
	for &spec in types {
		if spec.name == "doc" {
			// The break can become a newline, but the document cannot lose a block.
			spec.content = "block{2,}"
		}
		if spec.name == "hard_break" {
			spec.flags += {.Linebreak}
		}
	}
	schema, compiled := model.compile_schema(types, base.marks, base.mark_rules)
	if !testing.expect(t, compiled) {
		return
	}
	input := b.doc(b.pre("a"), b.p("b", b.br(), "<a>c"))
	tr := b.transaction(t, schema, input)
	if !testing.expect(t, state.insert_text_at(&tr, 1, 1, "x")) {
		return
	}
	before := tr.current
	cut := model.after_node(before.doc, 0)

	joined := state.join_depth(&tr, cut, 1)

	testing.expect(t, !joined)
	testing.expect(t, tr.current.doc.root == before.doc.root)
	testing.expect_value(t, tr.current.selection, before.selection)
	testing.expect_value(t, len(tr.steps), 1)
	testing.expect_value(t, len(tr.maps), 1)
	testing.expect_value(t, len(tr.inverses), 1)
}
