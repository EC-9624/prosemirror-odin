// Package transform implements pure ProseMirror document transformations:
// atomic editing steps, position mapping across step maps, step inversion and
// merging, slice fitting, structural editing helpers (split, lift, wrap, join,
// replace-range), and JSON wire conversion.
//
// Pure-transform design: every step operates on an immutable model.Document and
// returns a new persistent tree plus a Step_Map without mutating inputs.
//
// Key types: Step (tagged union of all edit operations), Step_Result,
// Step_Error, Step_Map, and Mapping.
//
// Memory contract: returned steps, step maps, and persistent document trees
// allocate on context.allocator (typically a caller-managed arena); transient
// scratch buffers during traversal, fitting, and validation use
// context.temp_allocator.
package transform

import "../model"
import "core:slice"
import "core:strings"

Replace_Step :: struct {
	from, to: int,
	slice: model.Slice,
	structure: bool,
}

Replace_Around_Step :: struct {
	from, to: int,
	gap_from, gap_to, insert: int,
	slice: model.Slice,
	structure: bool,
}

Add_Mark_Step :: struct {
	from, to: int,
	mark: model.Mark,
}

Remove_Mark_Step :: struct {
	from, to: int,
	mark: model.Mark,
}

Mark_Set_Step :: struct {
	steps: []Step,
}

Attr_Step :: struct {
	pos: int,
	attr: string,
	value: model.Attr_Value,
}

Doc_Attr_Step :: struct {
	attr: string,
	value: model.Attr_Value,
}

Add_Node_Mark_Step :: struct {
	pos: int,
	mark: model.Mark,
}

Remove_Node_Mark_Step :: struct {
	pos: int,
	mark: model.Mark,
}

Step :: union {
	Replace_Step,
	Replace_Around_Step,
	Add_Mark_Step,
	Remove_Mark_Step,
	Mark_Set_Step,
	Attr_Step,
	Doc_Attr_Step,
	Add_Node_Mark_Step,
	Remove_Node_Mark_Step,
}

Step_Result :: struct {
	doc: model.Document,
	mapping: Step_Map,
}

Step_Error_Kind :: enum {
	None,
	Nil_Document,
	Nil_Step,
	Out_Of_Range,
	Bad_Scalar_Boundary,
	Invalid_Gap,
	Non_Structural,
	Invalid_Mark,
	Invalid_Node,
	Invalid_Replacement,
	Invalid_Insert_Pos,
	Content_Does_Not_Fit_Gap,
	Invalid_Substep,
	Splice_Failed,
}

Step_Error :: struct {
	kind: Step_Error_Kind,
	message: string,
}

step_error_message :: proc(err: Step_Error) -> string {
	return err.message
}

is_step_ok :: proc(err: Step_Error) -> bool {
	return err.kind == .None
}

@(private = "file")
step_error :: proc(kind: Step_Error_Kind, message: string) -> Step_Error {
	return {kind = kind, message = message}
}

step_range :: proc(step: Step) -> (from, to: int, ok: bool) {
	switch s in step {
	case Replace_Step:
		return s.from, s.to, true
	case Replace_Around_Step:
		return s.from, s.to, true
	case Add_Mark_Step:
		return s.from, s.to, true
	case Remove_Mark_Step:
		return s.from, s.to, true
	case Mark_Set_Step, Attr_Step, Doc_Attr_Step, Add_Node_Mark_Step, Remove_Node_Mark_Step:
		return 0, 0, false
	}
	return 0, 0, false
}

clone_step :: proc(schema: model.Schema, step: Step) -> Step {
	switch s in step {
	case Replace_Step:
		out := s
		out.slice.content = model.clone_nodes(schema, s.slice.content)
		return out
	case Replace_Around_Step:
		out := s
		out.slice.content = model.clone_nodes(schema, s.slice.content)
		return out
	case Add_Mark_Step:
		out := s
		out.mark = model.clone_mark(s.mark)
		return out
	case Remove_Mark_Step:
		out := s
		out.mark = model.clone_mark(s.mark)
		return out
	case Mark_Set_Step:
		if len(s.steps) == 0 {
			return Mark_Set_Step{}
		}
		parts := make([]Step, len(s.steps))
		for child, i in s.steps {
			parts[i] = clone_step(schema, child)
		}
		return Mark_Set_Step{steps = parts}
	case Attr_Step:
		return Attr_Step {
			pos = s.pos,
			attr = strings.clone(s.attr),
			value = model.clone_attr(s.value),
		}
	case Doc_Attr_Step:
		return Doc_Attr_Step {
			attr = strings.clone(s.attr),
			value = model.clone_attr(s.value),
		}
	case Add_Node_Mark_Step:
		return Add_Node_Mark_Step {
			pos = s.pos,
			mark = model.clone_mark(s.mark),
		}
	case Remove_Node_Mark_Step:
		return Remove_Node_Mark_Step {
			pos = s.pos,
			mark = model.clone_mark(s.mark),
		}
	}
	return nil
}

@(private = "package")
is_markable_inline :: proc(
	schema: model.Schema,
	token: model.Token,
	include_open_inline := false,
) -> bool {
	if token.kind == .Unit {
		return true
	}
	if !model.inline_node(schema, token.name) {
		return false
	}
	if token.kind == .Leaf {
		return true
	}
	return token.kind == .Open && (include_open_inline || .Atom in schema.nodes[token.name].flags)
}

@(private = "file")
valid_step_mark :: proc(schema: model.Schema, mark: model.Mark) -> (normalized: model.Mark, ok: bool) {
	rank := model.mark_rank(schema.mark_rules, mark)
	if rank < 0 {
		return {}, false
	}
	mrule := schema.mark_rules[rank]
	for key in mark.attrs {
		found := false
		for spec in mrule.attributes {
			if spec.name == key {
				found = true
				break
			}
		}
		if !found {
			return {}, false
		}
	}
	if !model.is_ok(model.validate_attrs(mark.type, mark.attrs, mrule.attributes, context.temp_allocator)) {
		return {}, false
	}
	if len(mrule.attributes) > 0 {
		attrs := make(model.Attrs)
		for spec in mrule.attributes {
			attrs[strings.clone(spec.name)] = model.clone_attr(mark.attrs[spec.name])
		}
		return {type = strings.clone(mark.type), attrs = attrs}, true
	}
	return model.clone_mark(mark), true
}

@(private = "file")
structural_only :: proc(tokens: []model.Token) -> bool {
	opening := false
	for token in tokens {
		if token.kind == .Open {
			opening = true
		}
		if token.kind == .Unit || token.kind == .Leaf || (opening && token.kind == .Close) {
			return false
		}
	}
	return true
}

@(private = "file")
flat_gap :: proc(doc: model.Document, from, to: int) -> bool {
	left := model.resolve_path(doc, from, context.temp_allocator) or_return
	right := model.resolve_path(doc, to, context.temp_allocator) or_return
	if len(left) != len(right) {
		return false
	}
	for pos, i in left {
		if pos != right[i] {
			return false
		}
	}
	return true
}

// A gap is inserted into the slice before the slice replaces the target
// range. Closed parents must already accept the gap; parents on an open edge
// acquire their missing context from the destination.
@(private = "file")
gap_fits_slice :: proc(
	schema: model.Schema,
	s: model.Slice,
	payload, gap: []model.Token,
	insert: int,
) -> bool {
	doc, built := model.tree_from_tokens(schema, payload)
	if !built {
		return false
	}
	position := model.resolve(doc, s.open_start + insert, context.temp_allocator) or_return
	depth := len(position.path) - 1
	if depth == 0 {
		return true
	}
	parent := position.path[depth]
	open_left := depth <= s.open_start && parent.start == depth
	open_right := depth <= s.open_end && len(payload) - parent.end == depth
	if open_left || open_right {
		return true
	}
	root := model.Node {
		content = s.content,
	}
	node := model.node_at_depth(root, position, depth)
	index := 0
	children := model.read_children(schema, gap, &index)
	return model.can_replace_children(schema, node, parent.index, parent.index, children)
}

apply_step :: proc(schema: model.Schema, doc: model.Document, step: Step) -> (Step_Result, bool) {
	result, err := apply_step_impl(schema, doc, step)
	return result, is_step_ok(err)
}

apply_step_with_reason :: proc(
	schema: model.Schema,
	doc: model.Document,
	step: Step,
) -> (Step_Result, Step_Error) {
	return apply_step_impl(schema, doc, step)
}

@(private = "file")
update_token_marks :: proc(
	schema: model.Schema,
	token: model.Token,
	normalized: model.Mark,
	is_add: bool,
) -> (updated: model.Token, changed: bool) {
	current := model.token_marks(schema, token)
	next_styles: []model.Mark
	if is_add {
		next_styles = model.add_to_set(schema.mark_rules, current, normalized)
	} else {
		next_styles = model.remove_from_set(current, normalized)
	}
	if model.same_marks(current, next_styles) {
		return token, false
	}
	updated = token
	updated.styles = next_styles
	updated.marks = 0
	for style in updated.styles {
		updated.marks |= model.mark_bit(schema, style.type)
	}
	return updated, true
}

@(private = "file")
append_mark_child :: proc(
	schema: model.Schema,
	out: ^[dynamic]^model.Tree_Node,
	child: ^model.Tree_Node,
) {
	if child.markup.kind == .Unit && len(out^) > 0 {
		last := out^[len(out^) - 1]
		if model.same_run(last.markup, child.markup) {
			last_units := model.tree_text_units(last)
			child_units := model.tree_text_units(child)
			units := make([]u16, len(last_units) + len(child_units))
			copy(units, last_units)
			copy(units[len(last_units):], child_units)
			out^[len(out^) - 1] = model.tree_text(schema, last.markup, units)
			return
		}
	}
	append(out, child)
}

@(private = "file")
apply_mark_tree :: proc(
	schema: model.Schema,
	parent: ^model.Tree_Node,
	content_start, from, to: int,
	normalized: model.Mark,
	is_add: bool,
) -> (^model.Tree_Node, bool) {
	children := model.tree_children(parent)
	if len(children) == 0 {
		return parent, false
	}
	first := model.tree_child_index(parent, max(0, from - content_start))
	if first >= len(children) {
		return parent, false
	}

	skip_marks := is_add && .No_Marks in schema.nodes[parent.value.type].flags
	out: [dynamic]^model.Tree_Node
	changed := false
	after := first

	ensure_out :: proc(
		out: ^[dynamic]^model.Tree_Node,
		children: []^model.Tree_Node,
		up_to: int,
		changed: ^bool,
	) {
		if changed^ {
			return
		}
		changed^ = true
		out^ = make([dynamic]^model.Tree_Node, 0, len(children) + 2, context.temp_allocator)
		append(out, ..children[:up_to])
	}

	for i := first; i < len(children); i += 1 {
		child_start := content_start + model.tree_child_start(parent, i)
		if child_start >= to {
			break
		}
		after = i + 1
		child := children[i]
		child_end := child_start + child.size

		switch child.markup.kind {
		case .Unit:
			if skip_marks {
				if changed {
					append_mark_child(schema, &out, child)
				}
				continue
			}
			new_markup, mark_changed := update_token_marks(schema, child.markup, normalized, is_add)
			if !mark_changed {
				if changed {
					append_mark_child(schema, &out, child)
				}
				continue
			}
			ensure_out(&out, children, i, &changed)
			a := max(0, from - child_start)
			z := min(child.size, to - child_start)
			units := model.tree_text_units(child)
			if a > 0 {
				append_mark_child(schema, &out, model.tree_text(schema, child.markup, units[:a]))
			}
			if a == 0 && z == child.size {
				updated := new_clone(child^)
				updated.markup = new_markup
				updated.value.marks = model.token_marks(schema, new_markup)
				append_mark_child(schema, &out, updated)
			} else {
				append_mark_child(schema, &out, model.tree_text(schema, new_markup, units[a:z]))
			}
			if z < child.size {
				append_mark_child(schema, &out, model.tree_text(schema, child.markup, units[z:]))
			}

		case .Leaf:
			if !skip_marks && is_markable_inline(schema, child.markup) {
				if new_markup, mark_changed := update_token_marks(
					schema,
					child.markup,
					normalized,
					is_add,
				); mark_changed {
					ensure_out(&out, children, i, &changed)
					updated := new_clone(child^)
					updated.markup = new_markup
					updated.value.marks = model.token_marks(schema, new_markup)
					append_mark_child(schema, &out, updated)
					continue
				}
			}
			if changed {
				append_mark_child(schema, &out, child)
			}

		case .Open:
			new_markup := child.markup
			markup_changed := false
			if child_start >= from && !skip_marks && is_markable_inline(schema, child.markup) {
				new_markup, markup_changed = update_token_marks(schema, child.markup, normalized, is_add)
			}
			next_child := child
			children_changed := false
			if len(model.tree_children(child)) > 0 && child_start + 1 < to && child_end - 1 > from {
				next_child, children_changed = apply_mark_tree(
					schema,
					child,
					child_start + 1,
					from,
					to,
					normalized,
					is_add,
				)
			}
			if markup_changed || children_changed {
				ensure_out(&out, children, i, &changed)
				if markup_changed {
					updated := new_clone(next_child^)
					updated.markup = new_markup
					updated.value.marks = model.token_marks(schema, new_markup)
					next_child = updated
				}
				append_mark_child(schema, &out, next_child)
			} else if changed {
				append_mark_child(schema, &out, child)
			}

		case .Close:
			if changed {
				append_mark_child(schema, &out, child)
			}
		}
	}

	if !changed {
		return parent, false
	}
	if after < len(children) {
		append_mark_child(schema, &out, children[after])
		if after + 1 < len(children) {
			append(&out, ..children[after + 1:])
		}
	}
	return model.tree_container(schema, parent.markup, slice.clone(out[:])), true
}

@(private = "file")
apply_mark_range :: proc(
	schema: model.Schema,
	doc: model.Document,
	from, to: int,
	mark: model.Mark,
	is_add: bool,
) -> (Step_Result, Step_Error) {
	root := model.tree_root(doc)
	if root == nil {
		return {}, step_error(.Nil_Document, "Document has no root node")
	}
	if from < 0 || to < from || to > model.document_size(doc) {
		return {}, step_error(.Out_Of_Range, "Step position out of range")
	}
	if !model.scalar_boundary(doc, from) || !model.scalar_boundary(doc, to) {
		return {}, step_error(.Bad_Scalar_Boundary, "Position splits a UTF-16 surrogate pair")
	}
	normalized, valid := valid_step_mark(schema, mark)
	if !valid {
		return {}, step_error(.Invalid_Mark, "Invalid mark for schema")
	}
	if from == to {
		return {doc, {}}, {}
	}

	next_root, _ := apply_mark_tree(schema, root, 0, from, to, normalized, is_add)
	validated := doc.validated_schema if doc.validated_schema == schema.id else 0
	return {{root = next_root, validated_schema = validated}, {}}, {}
}

@(private = "file")
apply_node_meta :: proc(
	schema: model.Schema,
	doc: model.Document,
	pos: int,
	step: Step,
) -> (Step_Result, Step_Error) {
	if doc.root == nil {
		return {}, step_error(.Nil_Document, "Document has no root node")
	}
	if pos < 0 || pos >= model.document_size(doc) {
		return {}, step_error(.Out_Of_Range, "Step position out of range")
	}
	old := model.token_at(doc, pos)
	if old.kind != .Leaf && old.kind != .Open {
		return {}, step_error(.Invalid_Node, "No node at target position")
	}
	n := model.Node {
		type = old.name,
		attrs = model.clone_attrs(old.attrs),
		marks = model.token_marks(schema, old),
	}
	#partial switch s in step {
	case Attr_Step:
		if s.attr in n.attrs {
			n.attrs[s.attr] = model.clone_attr(s.value)
		}
	case Add_Node_Mark_Step:
		normalized, valid := valid_step_mark(schema, s.mark)
		if !valid {
			return {}, step_error(.Invalid_Mark, "Invalid mark for schema")
		}
		n.marks = model.add_to_set(schema.mark_rules, n.marks, normalized)
	case Remove_Node_Mark_Step:
		n.marks = model.remove_from_set(n.marks, s.mark)
	}
	content := model.fragment_from_node(n)
	result, err := apply_step_impl(
		schema,
		doc,
		Replace_Step {
			from = pos,
			to = pos + 1,
			slice = {content = content, open_end = int(old.kind == .Open)},
		},
	)
	if !is_step_ok(err) {
		return {}, err
	}
	result.mapping = {}
	return result, {}
}

@(private = "package")
apply_step_impl :: proc(
	schema: model.Schema,
	doc: model.Document,
	step: Step,
	root_type := "",
) -> (Step_Result, Step_Error) {
	switch s in step {
	case Doc_Attr_Step:
		if doc.root == nil {
			return {}, step_error(.Nil_Document, "Document has no root node")
		}
		top := root_type if root_type != "" else doc.root.value.type
		attrs := model.effective_attrs(schema.nodes[top], model.document_attrs(doc))
		if s.attr in attrs {
			attrs[s.attr] = model.clone_attr(s.value)
		}
		return {model.with_root_attrs(doc, attrs), {}}, {}

	case Attr_Step:
		return apply_node_meta(schema, doc, s.pos, step)
	case Add_Node_Mark_Step:
		return apply_node_meta(schema, doc, s.pos, step)
	case Remove_Node_Mark_Step:
		return apply_node_meta(schema, doc, s.pos, step)

	case Mark_Set_Step:
		current := doc
		for part in s.steps {
			#partial switch _ in part {
			case Add_Mark_Step, Remove_Mark_Step, Mark_Set_Step:
			case:
				return {}, step_error(.Invalid_Substep, "Mark set step contains non-mark substep")
			}
			result, err := apply_step_impl(schema, current, part, root_type)
			if !is_step_ok(err) {
				return {}, err
			}
			current = result.doc
		}
		return {current, {}}, {}

	case Add_Mark_Step:
		return apply_mark_range(schema, doc, s.from, s.to, s.mark, true)
	case Remove_Mark_Step:
		return apply_mark_range(schema, doc, s.from, s.to, s.mark, false)

	case Replace_Step:
		if doc.root == nil {
			return {}, step_error(.Nil_Document, "Document has no root node")
		}
		if s.from < 0 || s.to < s.from || s.to > model.document_size(doc) {
			return {}, step_error(.Out_Of_Range, "Step position out of range")
		}
		if !model.scalar_boundary(doc, s.from) || !model.scalar_boundary(doc, s.to) {
			return {}, step_error(.Bad_Scalar_Boundary, "Position splits a UTF-16 surrogate pair")
		}
		if s.structure && !structural_only(model.token_range(doc, s.from, s.to, context.temp_allocator)) {
			return {}, step_error(.Non_Structural, "Structural step spans non-structural content")
		}

		payload, payload_ok := model.replacement_tokens(
			schema,
			doc,
			s.from,
			s.to,
			s.slice,
			context.temp_allocator,
		)
		if !payload_ok {
			return {}, step_error(.Invalid_Replacement, "Replacement slice does not match range")
		}
		middle := payload[s.slice.open_start:len(payload) - s.slice.open_end]
		result, spliced := model.splice_tokens(schema, doc, s.from, s.to, middle, root_type)
		if !spliced {
			return {}, step_error(.Splice_Failed, "Replacement violates document schema")
		}
		ranges := make([]Map_Range, 1)
		ranges[0] = {s.from, s.to - s.from, len(middle)}
		return {result, {ranges}}, {}

	case Replace_Around_Step:
		if doc.root == nil {
			return {}, step_error(.Nil_Document, "Document has no root node")
		}
		if s.from < 0 || s.to < s.from || s.to > model.document_size(doc) {
			return {}, step_error(.Out_Of_Range, "Step position out of range")
		}
		if s.gap_from < s.from || s.gap_to < s.gap_from || s.gap_to > s.to {
			return {}, step_error(.Invalid_Gap, "Invalid replace-around gap")
		}
		if !model.scalar_boundary(doc, s.from) ||
		   !model.scalar_boundary(doc, s.to) ||
		   !model.scalar_boundary(doc, s.gap_from) ||
		   !model.scalar_boundary(doc, s.gap_to) {
			return {}, step_error(.Bad_Scalar_Boundary, "Position splits a UTF-16 surrogate pair")
		}
		if !flat_gap(doc, s.gap_from, s.gap_to) {
			return {}, step_error(.Invalid_Gap, "Invalid replace-around gap")
		}
		if s.structure &&
		   (!structural_only(model.token_range(doc, s.from, s.gap_from, context.temp_allocator)) ||
				   !structural_only(model.token_range(doc, s.gap_to, s.to, context.temp_allocator))) {
			return {}, step_error(.Non_Structural, "Structural step spans non-structural content")
		}

		payload, payload_ok := model.replacement_tokens(
			schema,
			doc,
			s.from,
			s.to,
			s.slice,
			context.temp_allocator,
		)
		if !payload_ok {
			return {}, step_error(.Invalid_Replacement, "Replacement slice does not match range")
		}
		middle := payload[s.slice.open_start:len(payload) - s.slice.open_end]
		if s.insert < 0 || s.insert > len(middle) {
			return {}, step_error(.Invalid_Insert_Pos, "Invalid insert position in slice")
		}
		if !model.scalar_boundary(middle, s.insert) {
			return {}, step_error(.Bad_Scalar_Boundary, "Position splits a UTF-16 surrogate pair")
		}

		gap := model.token_range(doc, s.gap_from, s.gap_to, context.temp_allocator)
		if !gap_fits_slice(schema, s.slice, payload, gap, s.insert) {
			return {}, step_error(.Content_Does_Not_Fit_Gap, "Content does not fit in gap")
		}

		left, right := middle[:s.insert], middle[s.insert:]
		result, spliced := model.splice_tokens(
			schema,
			doc,
			s.from,
			s.to,
			left,
			root_type,
			gap,
			right,
			s.gap_from,
		)
		if !spliced {
			return {}, step_error(.Splice_Failed, "Replacement violates document schema")
		}
		ranges := make([]Map_Range, 2)
		ranges[0] = {s.from, s.gap_from - s.from, s.insert}
		ranges[1] = {s.gap_to, s.to - s.gap_to, len(middle) - s.insert}
		return {result, {ranges}}, {}
	}
	return {}, step_error(.Nil_Step, "Step is nil")
}
