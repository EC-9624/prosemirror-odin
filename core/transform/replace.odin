package transform

import "../model"

// Transform.replace may start from any container node. Positions address its
// content (0 is before its first child); its own wrapper is never in the range.
// A valid no-op returns the original node and a nil step.
replace_in_node :: proc(
	schema: model.Schema,
	root: model.Node,
	from, to: int,
	s: model.Slice,
) -> (out_node: model.Node, out_step: Step, ok: bool) {
	rule, known := schema.nodes[root.type]
	if !known || .Leaf in rule.flags || root.type == "text" {
		return {}, nil, false
	}
	tree := model.import_tree(schema, root, false) or_return
	doc := model.Document {
		root = tree,
	}
	step := fit_at(schema, doc, root, from, to, s) or_return
	if step == nil {
		return root, nil, true
	}
	result, err := apply_step_impl(schema, doc, step, root.type)
	if !is_step_ok(err) {
		return {}, nil, false
	}
	next := root
	next.content = model.to_node(schema, result.doc).content
	return next, step, true
}

// Unlike fit_replacement (Transform.replaceRange), fit at the supplied
// positions without first expanding the range to cover parent nodes.
fit_at :: proc(
	schema: model.Schema,
	doc: model.Document,
	root: model.Node,
	from, to: int,
	s: model.Slice,
) -> (step: Step, ok: bool) {
	if !valid_replacement(schema, doc, from, to, s) {
		return nil, false
	}
	left := model.resolve_content(doc, from, root.type, context.temp_allocator) or_return
	right := model.resolve_content(doc, to, root.type, context.temp_allocator) or_return
	return fit_step(schema, doc, root, left, right, s)
}

@(private = "package")
valid_replacement :: proc(
	schema: model.Schema,
	doc: model.Document,
	from, to: int,
	s: model.Slice,
) -> bool {
	if doc.root == nil ||
	   from < 0 ||
	   from > to ||
	   to > model.document_size(doc) ||
	   !model.scalar_boundary(doc, from) ||
	   !model.scalar_boundary(doc, to) {
		return false
	}
	if s.open_start < 0 ||
	   s.open_end < 0 ||
	   s.open_start > spine_depth(schema, s.content, false) ||
	   s.open_end > spine_depth(schema, s.content, true) {
		return false
	}
	// Open nodes need not be complete, but even their discarded wrappers and
	// marks must belong to this schema. Otherwise a bad paste could erase a range.
	return model.known_fragment(schema, s.content)
}
