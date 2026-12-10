package transform

import "../model"

wrap_step :: proc(schema: model.Schema, start, end: int, wrappers: []model.Node) -> (Step, bool) {
	content: []model.Node
	for i := len(wrappers) - 1; i >= 0; i -= 1 {
		w := wrappers[i]
		if len(content) > 0 && !model.content_fits(schema, w.type, content) {
			return nil, false
		}
		content = wrap_fragment(w.type, model.effective_attrs(schema.nodes[w.type], w.attrs), content)
	}
	return Replace_Around_Step {
		from = start,
		to = end,
		gap_from = start,
		gap_to = end,
		slice = {content = content},
		insert = len(wrappers),
		structure = true,
	}, true
}
