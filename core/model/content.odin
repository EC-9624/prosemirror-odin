package model

import "base:intrinsics"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:sync"

@(private = "file")
next_schema_id: u64

// A content expression is a finite-state recognizer over node type names.
// Empty edges consume no child. A cursor is the sorted set of reachable
// states; retaining that set allows ambiguous prefixes without backtracking.
Content_Type :: struct {
	name, group, content: string,
	flags: Node_Flags,
	default_attrs: Attrs,
	attributes: []Attribute_Spec,
}

compile_schema :: proc(
	types: []Content_Type,
	marks: []string = nil,
	mark_rules: []Mark_Rule = nil,
	top_node := "doc",
) -> (schema: Schema, ok: bool) {
	schema = Schema {
		id = sync.atomic_add(&next_schema_id, 1) + 1,
		top_node = top_node if top_node != "" else "doc",
		nodes = make(map[string]Rule),
		marks = marks,
		types = types,
		mark_rules = mark_rules,
	}
	if mark_rules == nil {
		schema.mark_rules = make([]Mark_Rule, len(marks))
		for name, i in marks {
			schema.mark_rules[i] = {
				name = name,
				excludes = name,
			}
		}
	}
	for spec in types {
		if .Linebreak in spec.flags {
			schema.linebreak = spec.name
		}
		program := compile_content(spec.content, types) or_return
		children: [dynamic]string
		for edges in program.edges {
			for edge in edges {
				if edge.name != "" && !slice.contains(children[:], edge.name) {
					append(&children, edge.name)
				}
			}
		}
		flags := spec.flags
		if strings.trim_space(spec.content) == "" {
			flags += {.Leaf}
		}
		if spec.name == "text" {
			flags += {.Inline}
		}
		if has_required_attrs(spec) {
			flags += {.Required_Attrs}
		}
		schema.nodes[spec.name] = {
			children = children[:],
			default_attrs = spec.default_attrs,
			attributes = spec.attributes,
			expression = new_clone(program),
			flags = flags,
		}
	}
	return schema, true
}

@(private = "file")
has_required_attrs :: proc(spec: Content_Type) -> bool {
	if .Required_Attrs in spec.flags {
		return true
	}
	for attr in spec.attributes {
		if attr.required {
			return true
		}
	}
	return false
}

@(private = "file")
Content_Edge :: struct {
	name: string,
	dest: int,
}

Content_Program :: struct {
	edges: [dynamic][dynamic]Content_Edge,
	end: int,
}

@(private = "file")
Expr_Name :: struct {
	name: string,
}

@(private = "file")
Expr_Sequence :: struct {
	children: []Expr,
}

@(private = "file")
Expr_Choice :: struct {
	children: []Expr,
}

@(private = "file")
Expr_Repeat :: struct {
	child: ^Expr,
	min, max: int,
}

@(private = "file")
Expr :: union {
	Expr_Name,
	Expr_Sequence,
	Expr_Choice,
	Expr_Repeat,
}

@(private = "file")
Expr_Reader :: struct {
	source: string,
	pos: int,
	failed: bool,
}

@(private = "file")
peek_expr :: proc(p: ^Expr_Reader) -> byte {
	for p.pos < len(p.source) {
		c := p.source[p.pos]
		if c != ' ' && c != '\t' && c != '\n' && c != '\r' {
			return c
		}
		p.pos += 1
	}
	return 0
}

@(private = "file")
eat_expr :: proc(p: ^Expr_Reader, c: byte) -> bool {
	if peek_expr(p) != c {
		return false
	}
	p.pos += 1
	return true
}

@(private = "file")
expr_count :: proc(p: ^Expr_Reader) -> int {
	peek_expr(p)
	start := p.pos
	for p.pos < len(p.source) && p.source[p.pos] >= '0' && p.source[p.pos] <= '9' {
		p.pos += 1
	}
	n, ok := strconv.parse_int(p.source[start:p.pos])
	if !ok || n < 0 {
		p.failed = true
	}
	return n
}

// A term starts with a type/group name or a parenthesized choice.
@(private = "file")
expr_atom :: proc(reader: ^Expr_Reader) -> Expr {
	if eat_expr(reader, '(') {
		group := expr_choice(reader)
		if !eat_expr(reader, ')') {
			reader.failed = true
		}
		return group
	}

	start := reader.pos
	for reader.pos < len(reader.source) {
		ch := reader.source[reader.pos]
		letter := ('a' <= ch && ch <= 'z') || ('A' <= ch && ch <= 'Z')
		digit := '0' <= ch && ch <= '9'
		if !letter && !digit && ch != '_' {
			break
		}
		reader.pos += 1
	}
	if start == reader.pos {
		reader.failed = true
	}
	return Expr_Name{name = reader.source[start:reader.pos]}
}

@(private = "file")
expr_term :: proc(reader: ^Expr_Reader) -> Expr {
	term := expr_atom(reader)
	for !reader.failed {
		// A maximum of -1 represents an unbounded repetition.
		minimum, maximum := 0, -1
		switch peek_expr(reader) {
		case '*':
			reader.pos += 1
		case '+':
			reader.pos += 1
			minimum = 1
		case '?':
			reader.pos += 1
			maximum = 1
		case '{':
			reader.pos += 1
			minimum = expr_count(reader)
			maximum = minimum
			if eat_expr(reader, ',') {
				maximum = -1
				if peek_expr(reader) != '}' {
					maximum = expr_count(reader)
				}
			}
			if !eat_expr(reader, '}') || (maximum != -1 && maximum < minimum) {
				reader.failed = true
			}
		case:
			return term
		}
		term = Expr_Repeat {
			child = new_clone(term, context.temp_allocator),
			min = minimum,
			max = maximum,
		}
	}
	return term
}

// Adjacent terms form a sequence; '|' separates alternative sequences.
@(private = "file")
expr_choice :: proc(reader: ^Expr_Reader) -> Expr {
	choices := make([dynamic]Expr, context.temp_allocator)
	for {
		terms := make([dynamic]Expr, context.temp_allocator)
		for !reader.failed {
			ch := peek_expr(reader)
			if ch == 0 || ch == ')' || ch == '|' {
				break
			}
			append(&terms, expr_term(reader))
		}
		if len(terms) == 0 {
			reader.failed = true
			return nil
		}
		append(&choices, Expr_Sequence{children = terms[:]})
		if !eat_expr(reader, '|') {
			break
		}
	}
	return Expr_Choice{children = choices[:]}
}

@(private = "file")
new_content_state :: proc(g: ^Content_Program) -> int {
	append(&g.edges, [dynamic]Content_Edge{})
	return len(g.edges) - 1
}

@(private = "file")
compile_term :: proc(
	g: ^Content_Program,
	e: Expr,
	types: []Content_Type,
	start, end: int,
	inline: ^Maybe(bool),
) -> bool {
	switch v in e {
	case Expr_Name:
		exact := false
		for t in types {
			if t.name == v.name {
				exact = true
				break
			}
		}
		found := false
		for t in types {
			if t.name != v.name && (exact || !has_word(t.group, v.name)) {
				continue
			}
			is_inline := t.name == "text" || .Inline in t.flags
			if prev, ok := inline^.(bool); ok && prev != is_inline {
				return false
			}
			inline^ = is_inline
			append(&g.edges[start], Content_Edge{t.name, end})
			found = true
		}
		return found

	case Expr_Sequence:
		cur := start
		for child, i in v.children {
			next := end
			if i + 1 < len(v.children) {
				next = new_content_state(g)
			}
			if !compile_term(g, child, types, cur, next, inline) {
				return false
			}
			cur = next
		}

	case Expr_Choice:
		for child in v.children {
			if !compile_term(g, child, types, start, end, inline) {
				return false
			}
		}

	case Expr_Repeat:
		cur := start
		for _ in 0 ..< v.min {
			next := new_content_state(g)
			if !compile_term(g, v.child^, types, cur, next, inline) {
				return false
			}
			cur = next
		}

		if v.max < 0 {
			// Keep the loop private. Reusing the caller's start state would
			// allow switching to another branch after consuming part of this one.
			loop := new_content_state(g)
			append(&g.edges[cur], Content_Edge{"", loop})
			if !compile_term(g, v.child^, types, loop, loop, inline) {
				return false
			}
			cur = loop
		} else {
			for _ in v.min ..< v.max {
				next := new_content_state(g)
				append(&g.edges[cur], Content_Edge{"", next})
				if !compile_term(g, v.child^, types, cur, next, inline) {
					return false
				}
				cur = next
			}
		}
		append(&g.edges[cur], Content_Edge{"", end})
	}
	return true
}

compile_content :: proc(source: string, types: []Content_Type) -> (Content_Program, bool) {
	g: Content_Program
	start := new_content_state(&g)
	if strings.trim_space(source) == "" {
		return g, true
	}
	p := Expr_Reader {
		source = source,
	}
	tree := expr_choice(&p)
	if p.failed || p.pos != len(source) {
		return {}, false
	}
	g.end = new_content_state(&g)
	inline: Maybe(bool)
	ok := compile_term(&g, tree, types, start, g.end, &inline)
	return g, ok
}

@(private)
states_to_mask :: proc(states: []int) -> u64 {
	mask: u64
	for s in states {
		if s >= 0 && s < 64 {
			mask |= u64(1) << uint(s)
		}
	}
	return mask
}

@(private)
mask_to_states :: proc(mask: u64, allocator := context.allocator) -> []int {
	count := int(intrinsics.count_ones(mask))
	if count == 0 {
		return nil
	}
	out := make([]int, count, allocator)
	rem := mask
	i := 0
	for rem != 0 {
		out[i] = int(intrinsics.count_trailing_zeros(rem))
		rem &= rem - 1
		i += 1
	}
	return out
}

@(private)
content_closure_mask :: proc(g: Content_Program, seeds: u64) -> u64 {
	if len(g.edges) == 0 || seeds == 0 {
		return 0
	}
	visited := seeds
	frontier := seeds
	for frontier != 0 {
		s := int(intrinsics.count_trailing_zeros(frontier))
		frontier &= frontier - 1
		for edge in g.edges[s] {
			if edge.name == "" {
				bit := u64(1) << uint(edge.dest)
				if visited & bit == 0 {
					visited |= bit
					frontier |= bit
				}
			}
		}
	}
	active: u64
	rem := visited
	for rem != 0 {
		s := int(intrinsics.count_trailing_zeros(rem))
		rem &= rem - 1
		if s == g.end {
			active |= u64(1) << uint(s)
			continue
		}
		for edge in g.edges[s] {
			if edge.name != "" {
				active |= u64(1) << uint(s)
				break
			}
		}
	}
	return active
}

@(private)
match_child_mask :: proc(g: Content_Program, mask: u64, name: string) -> u64 {
	if len(g.edges) == 0 || mask == 0 {
		return 0
	}
	seeds: u64
	rem := mask
	for rem != 0 {
		s := int(intrinsics.count_trailing_zeros(rem))
		rem &= rem - 1
		for edge in g.edges[s] {
			if edge.name == name {
				seeds |= u64(1) << uint(edge.dest)
			}
		}
	}
	if seeds == 0 {
		return 0
	}
	return content_closure_mask(g, seeds)
}

@(private)
match_children_mask :: proc(g: Content_Program, mask: u64, names: []string) -> u64 {
	cur := mask
	for name in names {
		cur = match_child_mask(g, cur, name)
		if cur == 0 {
			break
		}
	}
	return cur
}

@(private)
fill_content_mask :: proc(
	g: Content_Program,
	states: u64,
	after: []string,
	to_end: bool,
	types: []Content_Type,
	allocator := context.allocator,
) -> ([]string, bool) {
	seen := make([dynamic]u64, context.temp_allocator)
	path := make([dynamic]string, context.temp_allocator)
	end_bit := u64(1) << uint(g.end) if g.end >= 0 && g.end < len(g.edges) else 0
	search :: proc(
		g: Content_Program,
		cur: u64,
		after: []string,
		to_end: bool,
		end_bit: u64,
		types: []Content_Type,
		seen: ^[dynamic]u64,
		path: ^[dynamic]string,
	) -> bool {
		if slice.contains(seen^[:], cur) {
			return false
		}
		append(seen, cur)
		tail := match_children_mask(g, cur, after)
		if tail != 0 && (!to_end || (tail & end_bit) != 0) {
			return true
		}
		rem := cur
		for rem != 0 {
			s := 63 - int(intrinsics.count_leading_zeros(rem))
			rem &~= u64(1) << uint(s)
			for edge in g.edges[s] {
				if edge.name == "" || edge.name == "text" {
					continue
				}
				for t in types {
					if t.name != edge.name || has_required_attrs(t) {
						continue
					}
					append(path, t.name)
					next := match_child_mask(g, cur, t.name)
					if search(g, next, after, to_end, end_bit, types, seen, path) {
						return true
					}
					pop(path)
				}
			}
		}
		return false
	}
	ok := search(g, states, after, to_end, end_bit, types, &seen, &path)
	if !ok {
		return nil, false
	}
	return slice.clone(path[:], allocator), true
}

content_closure :: proc(
	g: Content_Program,
	seeds: []int,
	allocator := context.allocator,
) -> []int {
	if len(g.edges) <= 64 {
		return mask_to_states(content_closure_mask(g, states_to_mask(seeds)), allocator)
	}
	work := make([dynamic]int, 0, len(seeds), context.temp_allocator)
	for s in seeds {
		if !slice.contains(work[:], s) {
			append(&work, s)
		}
	}
	for i := 0; i < len(work); i += 1 {
		for edge in g.edges[work[i]] {
			if edge.name == "" && !slice.contains(work[:], edge.dest) {
				append(&work, edge.dest)
			}
		}
	}
	active := make([dynamic]int, 0, len(work), allocator)
	for s in work {
		if s == g.end {
			append(&active, s)
			continue
		}
		for edge in g.edges[s] {
			if edge.name != "" {
				append(&active, s)
				break
			}
		}
	}
	slice.sort(active[:])
	return active[:]
}

match_child :: proc(
	g: Content_Program,
	states: []int,
	name: string,
	allocator := context.allocator,
) -> []int {
	if len(g.edges) <= 64 {
		return mask_to_states(match_child_mask(g, states_to_mask(states), name), allocator)
	}
	seeds := make([dynamic]int, context.temp_allocator)
	for s in states {
		for edge in g.edges[s] {
			if edge.name == name {
				append(&seeds, edge.dest)
			}
		}
	}
	return content_closure(g, seeds[:], allocator)
}

match_children :: proc(
	g: Content_Program,
	states: []int,
	names: []string,
	allocator := context.allocator,
) -> []int {
	if len(names) == 0 {
		return states
	}
	if len(g.edges) <= 64 {
		return mask_to_states(match_children_mask(g, states_to_mask(states), names), allocator)
	}
	cur := states
	for name, i in names {
		alloc := allocator if i + 1 == len(names) else context.temp_allocator
		cur = match_child(g, cur, name, alloc)
		if len(cur) == 0 {
			break
		}
	}
	return cur
}

fill_content :: proc(
	g: Content_Program,
	states: []int,
	after: []string,
	to_end: bool,
	types: []Content_Type,
	allocator := context.allocator,
) -> ([]string, bool) {
	if len(g.edges) <= 64 {
		return fill_content_mask(g, states_to_mask(states), after, to_end, types, allocator)
	}
	seen := make([dynamic][]int, context.temp_allocator)
	path := make([dynamic]string, context.temp_allocator)
	search :: proc(
		g: Content_Program,
		cur: []int,
		after: []string,
		to_end: bool,
		types: []Content_Type,
		seen: ^[dynamic][]int,
		path: ^[dynamic]string,
	) -> bool {
		for prior in seen^ {
			if slice.equal(prior, cur) {
				return false
			}
		}
		append(seen, cur)
		tail := match_children(g, cur, after, context.temp_allocator)
		if len(tail) != 0 && (!to_end || slice.contains(tail, g.end)) {
			return true
		}
		for i := len(cur) - 1; i >= 0; i -= 1 {
			for edge in g.edges[cur[i]] {
				if edge.name == "" || edge.name == "text" {
					continue
				}
				for t in types {
					if t.name != edge.name || has_required_attrs(t) {
						continue
					}
					append(path, t.name)
					next := match_child(g, cur, t.name, context.temp_allocator)
					if search(g, next, after, to_end, types, seen, path) {
						return true
					}
					pop(path)
				}
			}
		}
		return false
	}
	ok := search(g, states, after, to_end, types, &seen, &path)
	if !ok {
		return nil, false
	}
	return slice.clone(path[:], allocator), true
}
