package transform

import "../model"

// Ranges use pre-step coordinates, including on inverse maps. A mirror
// restores the original offset inside a range that was deleted and reinserted.
Mapping :: struct {
	maps: []Step_Map,
	mirrors: [][2]int,
	from, to: int,
}

changed_range :: proc(maps: []Step_Map) -> (from, to: int, found: bool) {
	for m in maps {
		if found {
			from, to = map_pos(m, from, 1), map_pos(m, to, -1)
		}
		offset := 0
		for r in m.ranges {
			start := r.start + offset
			end := start + r.new_size
			if found {
				from, to = min(from, start), max(to, end)
			} else {
				from, to, found = start, end, true
			}
			offset += r.new_size - r.old_size
		}
	}
	return
}

step_map :: proc(step: Step) -> Step_Map {
	#partial switch s in step {
	case Replace_Step:
		size := model.fragment_size(s.slice.content) - s.slice.open_start - s.slice.open_end
		ranges := make([]Map_Range, 1)
		ranges[0] = {s.from, s.to - s.from, size}
		return {ranges}
	case Replace_Around_Step:
		size := model.fragment_size(s.slice.content) - s.slice.open_start - s.slice.open_end
		ranges := make([]Map_Range, 2)
		ranges[0] = {s.from, s.gap_from - s.from, s.insert}
		ranges[1] = {s.gap_to, s.to - s.gap_to, size - s.insert}
		return {ranges}
	}
	return {}
}

mirror_of :: proc(m: Mapping, index: int) -> (int, bool) {
	for pair in m.mirrors {
		if pair[0] == index {
			return pair[1], true
		}
		if pair[1] == index {
			return pair[0], true
		}
	}
	return 0, false
}

inverse_map :: proc(m: Step_Map) -> Step_Map {
	ranges := make([]Map_Range, len(m.ranges))
	delta := 0
	for r, i in m.ranges {
		ranges[i] = {r.start + delta, r.new_size, r.old_size}
		delta += r.new_size - r.old_size
	}
	return {ranges}
}

append_mapping :: proc(dest, src: Mapping, invert := false) -> Mapping {
	maps := make([]Step_Map, len(dest.maps) + src.to - src.from)
	copy(maps, dest.maps)
	for i in src.from ..< src.to {
		offset := src.to - i - 1 if invert else i - src.from
		maps[len(dest.maps) + offset] = inverse_map(src.maps[i]) if invert else src.maps[i]
	}
	pairs: [dynamic][2]int
	append(&pairs, ..dest.mirrors)
	for pair in src.mirrors {
		a, b := min(pair[0], pair[1]), max(pair[0], pair[1])
		if a < src.from || b >= src.to {
			continue
		}
		if invert {
			a, b = src.to - 1 - b, src.to - 1 - a
		} else {
			a, b = a - src.from, b - src.from
		}
		append(&pairs, [2]int{len(dest.maps) + b, len(dest.maps) + a})
	}
	return {maps, pairs[:], dest.from, len(maps)}
}

map_pipeline :: proc(m: Mapping, pos: int, assoc := 1) -> Mapped {
	result := Mapped {
		pos = pos,
	}
	for i := m.from; i < m.to; i += 1 {
		part, recovery := map_with_recovery(m.maps[i], result.pos, assoc)
		if r, ok := recovery.(Recovery); ok {
			if next, has_mirror := mirror_of(m, i);
			   has_mirror && next > i && next < m.to && r.index < len(m.maps[next].ranges) {
				ranges := m.maps[next].ranges
				result.pos = ranges[r.index].start + r.offset
				for prev in ranges[:r.index] {
					result.pos += prev.new_size - prev.old_size
				}
				i = next
				continue
			}
		}
		result.pos = part.pos
		result.deleted ||= part.deleted
		result.deleted_before ||= part.deleted_before
		result.deleted_after ||= part.deleted_after
		result.deleted_across ||= part.deleted_across
	}
	return result
}

map_step :: proc(step: Step, m: Mapping) -> (Step, bool) {
	switch s in step {
	case Doc_Attr_Step:
		return s, true
	case Attr_Step:
		pos := map_pipeline(m, s.pos, 1)
		out := s
		out.pos = pos.pos
		return out, !pos.deleted_after
	case Add_Node_Mark_Step:
		pos := map_pipeline(m, s.pos, 1)
		out := s
		out.pos = pos.pos
		return out, !pos.deleted_after
	case Remove_Node_Mark_Step:
		pos := map_pipeline(m, s.pos, 1)
		out := s
		out.pos = pos.pos
		return out, !pos.deleted_after
	case Add_Mark_Step:
		a := map_pipeline(m, s.from, 1)
		b := map_pipeline(m, s.to, -1)
		out := s
		out.from, out.to = a.pos, b.pos
		return out, a.pos < b.pos
	case Remove_Mark_Step:
		a := map_pipeline(m, s.from, 1)
		b := map_pipeline(m, s.to, -1)
		out := s
		out.from, out.to = a.pos, b.pos
		return out, a.pos < b.pos
	case Replace_Step:
		a := map_pipeline(m, s.from, 1)
		b := map_pipeline(m, s.to, -1)
		out := s
		out.from, out.to = a.pos, max(a.pos, b.pos)
		return out, !(a.deleted_across && b.deleted_across)
	case Replace_Around_Step:
		a := map_pipeline(m, s.from, 1)
		b := map_pipeline(m, s.to, -1)
		out := s
		out.from, out.to = a.pos, b.pos
		out.gap_from = a.pos if s.from == s.gap_from else map_pipeline(m, s.gap_from, -1).pos
		out.gap_to = b.pos if s.to == s.gap_to else map_pipeline(m, s.gap_to, 1).pos
		ok :=
			!(a.deleted_across && b.deleted_across) &&
			out.gap_from >= a.pos &&
			out.gap_to <= b.pos &&
			out.gap_from <= out.gap_to
		return out, ok
	case Mark_Set_Step:
		parts: [dynamic]Step
		for child in s.steps {
			if part, ok := map_step(child, m); ok {
				append(&parts, part)
			}
		}
		return Mark_Set_Step{steps = parts[:]}, len(parts) != 0
	}
	return nil, false
}
