package model_tests

import b "../builders"
import "pm:model"
import "core:testing"

// Upstream: model/test/test-resolve.ts

// Case: Node / resolve / should reflect the document structure
@(test)
resolve_reflects_document_structure :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.schema(t)
	input := b.doc(b.p("ab"), b.blockquote(b.p(b.em("cd"), "ef")))
	doc := b.document(t, schema, input)
	root := input.nodes[0]
	Frame :: struct {node: ^model.Node, start, end: int}
	top := Frame{&root, 0, 12}
	first := Frame{&root.content[0], 1, 3}
	quote := Frame{&root.content[1], 5, 11}
	nested := Frame{&quote.node.content[0], 6, 10}
	// Text neighbors are compared by textContent; other neighbors by identity.
	Neighbor :: union {string, ^model.Node}
	Row :: struct {path: []Frame, offset: int, before, after: Neighbor}
	rows := []Row{
		{{top}, 0, nil, first.node},
		{{top, first}, 0, nil, "ab"},
		{{top, first}, 1, "a", "b"},
		{{top, first}, 2, "ab", nil},
		{{top}, 4, first.node, quote.node},
		{{top, quote}, 0, nil, nested.node},
		{{top, quote, nested}, 0, nil, "cd"},
		{{top, quote, nested}, 1, "c", "d"},
		{{top, quote, nested}, 2, "cd", "ef"},
		{{top, quote, nested}, 3, "e", "f"},
		{{top, quote, nested}, 4, "ef", nil},
		{{top, quote}, 6, nested.node, nil},
		{{top}, 12, quote.node, nil},
	}
	testing.expect_value(t, len(rows), model.document_size(doc)+1)
	for row, pos in rows {
		p, ok := model.resolve(doc, pos)
		if !testing.expect(t, ok && len(p.path) == len(row.path)) { return }
		for frame, depth in row.path {
			got := model.node_at_depth(root, p, depth)
			testing.expect(t, b.equal_nodes({got}, {frame.node^}))
			testing.expect_value(t, p.path[depth].start, frame.start)
			testing.expect_value(t, p.path[depth].end, frame.end)
			if depth > 0 {
				before, after, has_wrapper := model.ancestor_bounds(p, depth)
				testing.expect(t, has_wrapper)
				testing.expect_value(t, before, frame.start-1)
				testing.expect_value(t, after, frame.end+1)
			}
		}
		testing.expect_value(t, p.parent_offset, row.offset)
		neighbors := [2]Neighbor{row.before, row.after}
		for want, i in neighbors {
			partial_text: model.Node
			got := model.node_beside_ref(schema, root, p, i == 0, &partial_text)
			if !testing.expect_value(t, got != nil, want != nil) { return }
			switch value in want {
			case string: testing.expect_value(t, model.text_content(schema, got^), value)
			case ^model.Node: testing.expect_value(t, got, value)
			}
		}
	}
}

// Case: Node / resolve / has a working posAtIndex method
@(test)
position_at_index_counts_from_each_ancestor :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.doc(b.blockquote(b.p("one"), b.blockquote(b.p("two ", b.em("three")), b.p("four"))))
	doc := b.document(t, b.schema(t), input)
	p, ok := model.resolve(doc, 12)
	if !testing.expect(t, ok) { return }
	local_offsets := []int{8, 12, 17}
	for want, index in local_offsets {
		testing.expect_value(t, model.position_at_index(input.nodes[0], p, index), want)
	}
	rows := [][3]int{{2, 0, 7}, {2, 1, 18}, {2, 2, 24},
		{1, 0, 1}, {1, 1, 6}, {1, 2, 25}, {0, 0, 0}, {0, 1, 26}}
	for row in rows { testing.expect_value(t, model.position_at_index(input.nodes[0], p, row[1], row[0]), row[2]) }
}
