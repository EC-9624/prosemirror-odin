package model

import "core:strings"

// Model-level replacement reports depth and join errors directly, whereas
// the transform fitter can try alternative positions.
replace_node :: proc(
	schema: Schema,
	doc: Document,
	from, to: int,
	s: Slice,
) -> (Document, Model_Error) {
	a, ok_a := resolve_path(doc, from, context.temp_allocator)
	b, ok_b := resolve_path(doc, to, context.temp_allocator)
	if !ok_a || !ok_b || from > to {
		return {}, {kind = .Position_Out_Of_Range, message = "Position out of range"}
	}
	if s.open_start < 0 || s.open_end < 0 {
		return {}, {kind = .Invalid_Slice, message = "Invalid content in slice"}
	}
	base := len(a) - s.open_start
	if base < 0 {
		return {}, {
			kind = .Open_Depth_Too_Deep,
			message = "Inserted content deeper than insertion position",
		}
	}
	if base != len(b) - s.open_end {
		return {}, {kind = .Inconsistent_Open_Depth, message = "Inconsistent open depths"}
	}
	payload, ok := replacement_tokens(schema, doc, from, to, s, context.temp_allocator)
	if ok {
		content := payload[s.open_start:len(payload) - s.open_end]
		root_type := doc.root.value.type if doc.root != nil else schema_top_node(schema)
		if result, valid := splice_tokens(schema, doc, from, to, content, root_type); valid {
			return result, {}
		}
	}
	join_error :: proc(schema: Schema, outer, inner: string) -> Model_Error {
		if !compatible(schema, outer, inner) {
			return {
				kind = .Cannot_Join,
				message = strings.concatenate({"Cannot join ", inner, " onto ", outer}),
			}
		}
		return {}
	}
	for i in 0 ..< base {
		if err := join_error(schema, token_at(doc, a[i]).name, token_at(doc, b[i]).name); err.kind != .None {
			return {}, err
		}
	}
	left, right := s.content, s.content
	for i in 0 ..< s.open_start {
		if len(left) == 0 {
			return {}, {kind = .Invalid_Slice, message = "Invalid content in slice"}
		}
		if err := join_error(schema, token_at(doc, a[base + i]).name, left[0].type); err.kind != .None {
			return {}, err
		}
		left = left[0].content
	}
	for i in 0 ..< s.open_end {
		if len(right) == 0 {
			return {}, {kind = .Invalid_Slice, message = "Invalid content in slice"}
		}
		last := right[len(right) - 1]
		if err := join_error(schema, last.type, token_at(doc, b[base + i]).name); err.kind != .None {
			return {}, err
		}
		right = last.content
	}
	return {}, {kind = .Invalid_Content, message = "Invalid content for node"}
}

// Flatten the slice without losing its open wrappers. Both cut edges must
// join compatible ancestors at the destination before the middle can be used.
replacement_tokens :: proc(
	schema: Schema,
	doc: Document,
	from, to: int,
	s: Slice,
	allocator := context.allocator,
) -> (tokens: []Token, ok: bool) {
	if doc.root == nil ||
	   from < 0 ||
	   to < from ||
	   to > document_size(doc) ||
	   !scalar_boundary(doc, from) ||
	   !scalar_boundary(doc, to) {
		return nil, false
	}
	payload := make([dynamic]Token, 0, fragment_size(schema, s.content), allocator)
	if !flatten(schema, s.content, &payload) {
		return nil, false
	}
	left, right := s.open_start, s.open_end
	if left < 0 || right < 0 || left > len(payload) || right > len(payload) - left {
		return nil, false
	}
	before := resolve_path(doc, from, context.temp_allocator) or_return
	after := resolve_path(doc, to, context.temp_allocator) or_return
	if len(before) - left < 0 || len(before) - left != len(after) - right {
		return nil, false
	}
	for token, i in payload[:left] {
		if token.kind != .Open ||
		   !compatible(schema, token.name, token_at(doc, before[len(before) - left + i]).name) {
			return nil, false
		}
	}
	for i in 0 ..< right {
		token := payload[len(payload) - 1 - i]
		if token.kind != .Close ||
		   !compatible(schema, token.name, token_at(doc, after[len(after) - right + i]).name) {
			return nil, false
		}
	}
	return payload[:], true
}

// Splice a validated token interval. A replace-around supplies an unchanged
// gap from the input document between its two inserted fragments.
splice_tokens :: proc(
	schema: Schema,
	doc: Document,
	from, to: int,
	left: []Token,
	root_type := "",
	gap: []Token = nil,
	right: []Token = nil,
	gap_from := 0,
) -> (Document, bool) {
	if doc.root == nil || from < 0 || to < from || to > document_size(doc) {
		return {}, false
	}
	if root_type != "" && root_type != doc.root.value.type {
		return {}, false
	}
	return tree_splice(schema, doc, from, to, left, right, gap_from, gap_from + len(gap))
}
