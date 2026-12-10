package transform

import "../model"

// Each candidate lifts the same gap through one more ancestor. The first
// acceptable candidate wins; don't build higher wrappers until requested.
Lift_Candidates :: struct {
	doc: model.Document,
	path: []model.Ancestor,
	depth, min_depth: int,
	gap_from, gap_to: int,
	start, end: int,
	before, after: []model.Node,
	open_start, open_end: int,
}

lift_candidates :: proc(doc: model.Document, from, to, min_depth: int) -> Lift_Candidates {
	resolved, ok := model.resolve(doc, from)
	if !ok || to < from {
		return {}
	}
	depth := len(resolved.path) - 1
	if to > resolved.path[depth].end {
		return {}
	}
	return {
		doc = doc,
		path = resolved.path,
		depth = depth,
		min_depth = max(0, min_depth),
		gap_from = from,
		gap_to = to,
		start = from,
		end = to,
	}
}

next_lift_step :: proc(candidates: ^Lift_Candidates) -> (Step, bool) {
	if candidates.depth <= candidates.min_depth {
		return nil, false
	}
	frame := candidates.path[candidates.depth]
	wrapper := model.token_at(candidates.doc, frame.start - 1)
	candidates.depth -= 1

	// A side with siblings keeps its wrapper. An empty side consumes the
	// ancestor's boundary instead. The selected siblings remain the gap.
	if candidates.open_start > 0 || candidates.start != frame.start {
		candidates.before = wrap_fragment(wrapper.name, wrapper.attrs, candidates.before)
		candidates.open_start += 1
	} else {
		candidates.start -= 1
	}
	if candidates.open_end > 0 || candidates.end != frame.end {
		candidates.after = wrap_fragment(wrapper.name, wrapper.attrs, candidates.after)
		candidates.open_end += 1
	} else {
		candidates.end += 1
	}

	content := make([]model.Node, len(candidates.before) + len(candidates.after))
	copy(content, candidates.before)
	copy(content[len(candidates.before):], candidates.after)
	return Replace_Around_Step {
		from = candidates.start,
		to = candidates.end,
		gap_from = candidates.gap_from,
		gap_to = candidates.gap_to,
		insert = model.fragment_size(candidates.before) - candidates.open_start,
		structure = true,
		slice = {content = content, open_start = candidates.open_start, open_end = candidates.open_end},
	}, true
}
