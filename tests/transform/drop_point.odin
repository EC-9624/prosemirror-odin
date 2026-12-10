package transform_tests

import tx "pm:transform"
import b "../builders"
import "core:testing"

expect_drop_point :: proc(t: ^testing.T, input, source: b.Fragment, want: int) {
	requested, tagged := input.tags["a"]
	if !testing.expect(t, tagged, "drop destination requires <a>") {
		return
	}
	if !testing.expect(t, len(source.nodes) == 1, "drop slice requires a tagged source node") {
		return
	}
	schema := b.schema(t)
	doc := b.document(t, schema, input)
	s := source_slice(t, schema, source, false)
	pos, ok := tx.drop_point(schema, doc, requested, s)
	if !testing.expect(t, ok, "no drop point found") {
		return
	}
	testing.expect_value(t, pos, want)
}
