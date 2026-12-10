package transform

import "../model"

// Inverses run newest first. Adjacent replacements from a typing event can
// therefore be replayed as one step rather than one deletion per character.
merge_replacements :: proc(schema: model.Schema, a, b: Step) -> (Step, bool) {
	#partial switch sa in a {
	case Add_Mark_Step:
		sb, ok := b.(Add_Mark_Step)
		if !ok || !model.same_mark(sa.mark, sb.mark) || sa.from > sb.to || sa.to < sb.from {
			return nil, false
		}
		return Add_Mark_Step {
			from = min(sa.from, sb.from),
			to = max(sa.to, sb.to),
			mark = sa.mark,
		}, true
	case Remove_Mark_Step:
		sb, ok := b.(Remove_Mark_Step)
		if !ok || !model.same_mark(sa.mark, sb.mark) || sa.from > sb.to || sa.to < sb.from {
			return nil, false
		}
		return Remove_Mark_Step {
			from = min(sa.from, sb.from),
			to = max(sa.to, sb.to),
			mark = sa.mark,
		}, true
	case Replace_Step:
		sb, ok := b.(Replace_Step)
		if !ok || sa.structure || sb.structure {
			return nil, false
		}
		tokens_a := make([dynamic]model.Token, context.temp_allocator)
		tokens_b := make([dynamic]model.Token, context.temp_allocator)
		if !model.flatten(schema, sa.slice.content, &tokens_a) ||
		   !model.flatten(schema, sb.slice.content, &tokens_b) {
			return nil, false
		}
		size := len(tokens_a) - sa.slice.open_start - sa.slice.open_end
		first, last := sa, sb
		merged := Replace_Step{}
		if sa.from + size == sb.from && sa.slice.open_end == 0 && sb.slice.open_start == 0 {
			merged.from, merged.to = sa.from, sa.to + sb.to - sb.from
		} else if sb.to == sa.from && sa.slice.open_start == 0 && sb.slice.open_end == 0 {
			first, last = sb, sa
			tokens_a, tokens_b = tokens_b, tokens_a
			merged.from, merged.to = sb.from, sa.to
		} else {
			return nil, false
		}
		append(&tokens_a, ..tokens_b[:])
		index := 0
		merged.slice = {
			content = model.read_children(schema, tokens_a[:], &index),
			open_start = first.slice.open_start,
			open_end = last.slice.open_end,
		}
		return merged, true
	}
	return nil, false
}
