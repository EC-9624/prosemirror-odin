package model

import "core:slice"
import "core:strings"

Mark :: struct {
	type: string,
	attrs: Attrs `json:",omitempty"`,
}

same_mark :: proc(a, b: Mark) -> bool {
	return a.type == b.type && same_attrs(a.attrs, b.attrs)
}

clone_mark :: proc(mark: Mark, allocator := context.allocator) -> Mark {
	return {type = strings.clone(mark.type, allocator), attrs = clone_attrs(mark.attrs, allocator)}
}

Mark_Rule :: struct {
	name, group, excludes: string,
	noninclusive: bool,
	attributes: []Attribute_Spec,
}

create_mark :: proc(
	schema: Schema,
	name: string,
	attrs: Attrs = nil,
	allocator := context.allocator,
) -> (Mark, Model_Error) {
	rank := mark_rank(schema.mark_rules, {type = name})
	if rank < 0 {
		return {}, {kind = .Unknown_Mark_Type, message = "unknown mark type"}
	}
	specs := schema.mark_rules[rank].attributes
	if err := validate_attrs(name, attrs, specs, allocator); err.kind != .None {
		return {}, err
	}
	result := Mark {
		type = schema.mark_rules[rank].name,
	}
	if len(specs) > 0 {
		result.attrs = make(Attrs, allocator = allocator)
		for spec in specs {
			// Optional attributes in the native mark schema default to null.
			result.attrs[spec.name] = clone_attr(attrs[spec.name], allocator)
		}
	}
	return result, {}
}

marks_at :: proc(schema: Schema, doc: Document, pos: int) -> []Mark {
	p, ok := resolve(doc, pos, context.temp_allocator)
	if !ok {
		return nil
	}
	d := len(p.path) - 1
	parent := node_at_depth(to_node(schema, doc), p, d)
	if len(parent.content) == 0 {
		return nil
	}
	i := p.path[d].index
	if p.text_offset > 0 {
		return parent.content[i].marks
	}
	main := max(0, i - 1)
	other: []Mark
	if i > 0 && i < len(parent.content) {
		other = parent.content[i].marks
	}
	active := parent.content[main].marks
	for mark in parent.content[main].marks {
		rank := mark_rank(schema.mark_rules, mark)
		exclude := rank >= 0 && schema.mark_rules[rank].noninclusive
		if exclude && !has_mark(other, mark) {
			active = remove_from_set(active, mark)
		}
	}
	return active
}

same_marks :: proc(a, b: []Mark) -> bool {
	if len(a) != len(b) {
		return false
	}
	for mark, i in a {
		if !same_mark(mark, b[i]) {
			return false
		}
	}
	return true
}

has_mark :: proc(marks: []Mark, mark: Mark) -> bool {
	for m in marks {
		if same_mark(m, mark) {
			return true
		}
	}
	return false
}

@(private)
has_word :: proc(list, target: string) -> bool {
	s := list
	for word in strings.fields_iterator(&s) {
		if word == target {
			return true
		}
	}
	return false
}

excludes_mark :: proc(rule, other: Mark_Rule) -> bool {
	excludes := rule.excludes
	for term in strings.fields_iterator(&excludes) {
		if term == "_" || term == other.name || has_word(other.group, term) {
			return true
		}
	}
	return false
}

mark_rank :: proc(rules: []Mark_Rule, mark: Mark) -> int {
	for rule, i in rules {
		if rule.name == mark.type {
			return i
		}
	}
	return -1
}

add_to_set :: proc(
	rules: []Mark_Rule,
	set: []Mark,
	mark: Mark,
	allocator := context.allocator,
) -> []Mark {
	rank := mark_rank(rules, mark)
	if rank < 0 {
		return set
	}
	out := make([dynamic]Mark, 0, len(set) + 1, context.temp_allocator)
	placed := false
	for old in set {
		i := mark_rank(rules, old)
		if i < 0 || same_mark(old, mark) {
			return set
		}
		if excludes_mark(rules[rank], rules[i]) {
			continue
		}
		if excludes_mark(rules[i], rules[rank]) {
			return set
		}
		if !placed && i > rank {
			append(&out, mark)
			placed = true
		}
		append(&out, old)
	}
	if !placed {
		append(&out, mark)
	}
	return slice.clone(out[:], allocator)
}

remove_from_set :: proc(set: []Mark, mark: Mark, allocator := context.allocator) -> []Mark {
	for old, i in set {
		if !same_mark(old, mark) {
			continue
		}
		out := make([]Mark, len(set) - 1, allocator)
		copy(out[:i], set[:i])
		copy(out[i:], set[i + 1:])
		return out
	}
	return set
}
