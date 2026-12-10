package transform

import "../model"

split_step :: proc(
	schema: model.Schema,
	doc: model.Document,
	pos, depth: int,
	after: []model.Node,
) -> (step: Step, ok: bool) {
	path := model.resolve_path(doc, pos, context.temp_allocator) or_return
	if depth < 1 || len(path) < depth {
		return nil, false
	}
	left, right: []model.Node
	// Build both sides from the innermost wrapper outwards. Type overrides
	// are indexed the other way: after[0] describes the outermost wrapper.
	first := len(path) - depth
	for level := depth - 1; level >= 0; level -= 1 {
		wrapper := model.token_at(doc, path[first + level])
		left = wrap_fragment(wrapper.name, wrapper.attrs, left)
		right_name, right_attrs := wrapper.name, wrapper.attrs
		if level < len(after) && after[level].type != "" {
			override := after[level]
			right_name = override.type
			right_attrs = model.effective_attrs(schema.nodes[right_name], override.attrs)
		}
		right = wrap_fragment(right_name, right_attrs, right)
	}
	content := make([]model.Node, 2)
	content[0], content[1] = left[0], right[0]
	s := model.Slice {
		content = content,
		open_start = depth,
		open_end = depth,
	}
	return Replace_Step{from = pos, to = pos, slice = s, structure = true}, true
}
