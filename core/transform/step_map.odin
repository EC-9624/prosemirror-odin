package transform

Map_Range :: struct {
	start, old_size, new_size: int,
}

Step_Map :: struct {
	ranges: []Map_Range,
}

Mapped :: struct {
	pos: int,
	deleted, deleted_before, deleted_after, deleted_across: bool,
}

Recovery :: struct {
	index, offset: int,
}

map_with_recovery :: proc(m: Step_Map, pos: int, assoc := 1) -> (Mapped, Maybe(Recovery)) {
	delta := 0
	for r, i in m.ranges {
		if pos < r.start {
			break
		}
		end := r.start + r.old_size
		if pos <= end {
			side := assoc
			if r.old_size > 0 {
				if pos == r.start {
					side = -1
				}
				if pos == end {
					side = 1
				}
			}
			result := Mapped {
				pos = r.start + delta,
			}
			if side >= 0 {
				result.pos += r.new_size
			}
			if r.old_size != 0 {
				result.deleted_before = pos != r.start
				result.deleted_after = pos != end
				result.deleted_across = result.deleted_before && result.deleted_after
				result.deleted = result.deleted_before if assoc < 0 else result.deleted_after
			}
			if result.deleted {
				return result, Recovery{i, pos - r.start}
			}
			return result, nil
		}
		delta += r.new_size - r.old_size
	}
	return {pos = pos + delta}, nil
}

map_result :: proc(m: Step_Map, pos: int, assoc := 1) -> Mapped {
	result, _ := map_with_recovery(m, pos, assoc)
	return result
}

map_pos :: proc(m: Step_Map, pos: int, assoc := 1) -> int {
	return map_result(m, pos, assoc).pos
}

map_through :: proc(maps: []Step_Map, pos: int, assoc := 1) -> int {
	mapped := pos
	for m in maps {
		mapped = map_pos(m, mapped, assoc)
	}
	return mapped
}
