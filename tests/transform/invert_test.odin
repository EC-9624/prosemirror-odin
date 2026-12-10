#+feature dynamic-literals
package transform_tests

import b "../builders"
import "pm:model"
import "pm:state"
import tx "pm:transform"
import "core:fmt"
import "core:math"
import "core:mem/virtual"
import "core:testing"

// Upstream: transform/test/test-invert.ts
// Same generator and per-case seeds as conformance/coverage.mjs. Generate the inputs
// here so a randomized case doesn't depend on a recording of upstream steps.
random_int :: proc(seed: ^u32, n: int) -> int {
	seed^ = seed^ * 1664525 + 1013904223
	return int(math.floor(f64(seed^) * f64(n) / 4294967296.0))
}

random_text :: proc(seed: ^u32, length: int) -> string {
	bytes := make([]u8, length)
	for &ch in bytes { ch = 'a' + u8(random_int(seed, 26)) }
	return string(bytes)
}

random_transform :: proc(t: ^testing.T, seed: ^u32) -> Transform {
	blocks: [dynamic]b.Child
	size := 0
	for size < 40 {
		text := random_text(seed, min(40-size, random_int(seed, 6)+2))
		block: b.Fragment
		switch random_int(seed, 5) {
		case 0: block = b.h2(text)
		case 1: block = b.blockquote(b.p(text))
		case 2: block = b.ul(b.li(b.p(text)), b.li(b.p(random_text(seed, 5))))
		case:   block = b.p(text)
		}
		append(&blocks, block)
		size += model.fragment_size(block.nodes)
	}
	return transform(t, b.doc(..blocks[:]))
}

random_step :: proc(t: ^testing.T, seed: ^u32, tr: ^state.Transaction) {
	op := random_int(seed, 5)
	length := model.document_size(tr.current.doc)
	if op <= 1 {
		mark: model.Mark
		switch random_int(seed, 3) {
		case 0: mark = schema_mark(t, tr.current.schema, "strong")
		case 1: mark = schema_mark(t, tr.current.schema, "em")
		case 2: mark = schema_mark(t, tr.current.schema, "link", {"href" = fmt.aprintf("/%d", random_int(seed, 5))})
		}
		from := random_int(seed, length)-1
		to := min(length, from + random_int(seed, 10))
		mark_range(t, tr, from, to, mark, op == 1)
	} else if op == 2 {
		pos := random_int(seed, length-2)+1
		text := random_text(seed, random_int(seed, 2)+1)
		replace(t, tr, pos, pos, {content = b.text(text).nodes})
	} else if op == 3 && length > 2 {
		from := random_int(seed, length-3)+1
		to := min(length-1, from+1+random_int(seed, 8))
		replace(t, tr, from, to, {})
	} else {
		block := b.p() if random_int(seed, 2) != 0 else b.h1()
		pos := random_int(seed, length-2)+1
		replace(t, tr, pos, pos, {content = {block.nodes[0], block.nodes[0]}, open_start = 1, open_end = 1})
	}
}

// Case: Step.invert / reverts to the previous document
@(test)
invert_reverts_to_the_previous_document :: proc(t: ^testing.T) {
	seed := u32(7)
	for trial in 0..<200 {
		arena: virtual.Arena
		defer virtual.arena_destroy(&arena)
		context.allocator = virtual.arena_allocator(&arena)
		defer free_all(context.temp_allocator)
		edit := random_transform(t, &seed)
		for action in 0..<10 {
			before := edit.current.doc
			first := len(edit.steps)
			random_step(t, &seed, &edit.tr)
			doc := edit.current.doc
			for i := len(edit.steps)-1; i >= first; i -= 1 {
				back, ok := tx.apply_step(edit.current.schema, doc, edit.inverses[i])
				if !testing.expectf(t, ok, "seed 7, trial %d, action %d: inverse for step %d rejected", trial, action, i) { return }
				doc = back.doc
			}
			schema := edit.current.schema
			restored := b.equal_nodes({model.to_node(schema, doc)}, {model.to_node(schema, before)})
			if !testing.expectf(t, restored, "seed 7, trial %d, action %d: previous document not restored", trial, action) { return }
		}
	}
}

// Case: Step.invert / reverts accurately when mapped
@(test)
invert_reverts_accurately_when_mapped :: proc(t: ^testing.T) {
	seed := u32(8)
	for trial in 0..<1000 {
		arena: virtual.Arena
		defer virtual.arena_destroy(&arena)
		context.allocator = virtual.arena_allocator(&arena)
		defer free_all(context.temp_allocator)
		edit := random_transform(t, &seed)
		random_step(t, &seed, &edit.tr)
		if len(edit.steps) == 0 { continue }
		other := state.transaction(edit.before)
		random_step(t, &seed, &other)
		step, mapped := tx.map_step(edit.steps[0], {maps = other.maps[:], to = len(other.maps)})
		if !mapped { continue }
		schema, doc := other.current.schema, other.current.doc
		forward, accepted := tx.apply_step(schema, doc, step)
		if !accepted { continue }
		inverse := tx.invert_step(schema, doc, step, forward.mapping)
		back, ok := tx.apply_step(schema, forward.doc, inverse)
		if !testing.expectf(t, ok, "seed 8, trial %d: mapped inverse rejected", trial) { return }
		restored := b.equal_nodes({model.to_node(schema, back.doc)}, {model.to_node(schema, doc)})
		if !testing.expectf(t, restored, "seed 8, trial %d: other document not restored", trial) { return }
	}
}
