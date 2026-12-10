package model

import "core:unicode/utf16"

// Compare corresponding siblings before descending. A flattened token scan
// misses attribute changes when comparing from the closing edge of a node.
Diff_Pos :: struct {
	a, b: int,
}

@(private = "file")
fragment_diff_walk :: proc(
	a, b: []Node,
	pos_a, pos_b: int,
	backward: bool,
) -> (diff: Maybe(Diff_Pos), end_a, end_b: int) {
	left, right := pos_a, pos_b
	dir := -1 if backward else 1
	for i in 0 ..< min(len(a), len(b)) {
		x := a[len(a) - 1 - i] if backward else a[i]
		y := b[len(b) - 1 - i] if backward else b[i]
		if x.type != y.type || !same_attrs(x.attrs, y.attrs) || len(x.marks) != len(y.marks) {
			return Diff_Pos{left, right}, left, right
		}
		for mark, j in x.marks {
			if !same_mark(mark, y.marks[j]) {
				return Diff_Pos{left, right}, left, right
			}
		}
		if x.type == "text" {
			if x.text != y.text {
				u_buf := make([]u16, utf16_length(x.text), context.temp_allocator)
				v_buf := make([]u16, utf16_length(y.text), context.temp_allocator)
				u := u_buf[:utf16.encode_string(u_buf, x.text)]
				v := v_buf[:utf16.encode_string(v_buf, y.text)]
				n := 0
				for n < min(len(u), len(v)) {
					ix := len(u) - 1 - n if backward else n
					iy := len(v) - 1 - n if backward else n
					if u[ix] != v[iy] {
						break
					}
					n += 1
				}
				boundary := len(u) - n if backward else n
				if !utf16_scalar_boundary(u, boundary) {
					n -= 1
				}
				return Diff_Pos{left + dir * n, right + dir * n}, left, right
			}
			size := utf16_length(x.text)
			left += dir * size
			right += dir * size
			continue
		}
		if len(x.content) + len(y.content) > 0 {
			inner, next_a, next_b := fragment_diff_walk(
				x.content,
				y.content,
				left + dir,
				right + dir,
				backward,
			)
			if inner != nil {
				return inner, next_a, next_b
			}
			left = next_a + dir
			right = next_b + dir
			continue
		}
		size := 1 if x.leaf else 2
		left += dir * size
		right += dir * size
	}
	if len(a) != len(b) {
		return Diff_Pos{left, right}, left, right
	}
	return nil, left, right
}

fragment_diff :: proc(a, b: []Node, pos_a, pos_b: int, backward: bool) -> Maybe(Diff_Pos) {
	diff, _, _ := fragment_diff_walk(a, b, pos_a, pos_b, backward)
	return diff
}
