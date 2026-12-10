// Package history implements ProseMirror undo/redo stacks, edit grouping,
// collaborative rebasing, and branch compression on top of pm:state and
// pm:transform.
//
// Key types: History, Event, and History_Move.
//
// Memory contract: retained undo/redo branches, inverse steps, and proposed
// History_Move payloads (attached to transactions via the "history$" metadata
// key) are allocated on context.allocator (typically a caller-managed arena);
// transient scratch slices and mappings during branch remapping and rebasing
// use context.temp_allocator.
package history

import "../model"
import editor "../state"
import "../transform"
import "core:slice"

@(private = "file")
HISTORY_META_KEY :: "history$"

// A history transaction carries the reverse event until it is accepted.
// The history package owns the undo/redo stacks and consumes this payload.
Event :: struct {
	inverses: [dynamic]transform.Step,
	selection: editor.Selection,
}

History_Move :: struct {
	redo: bool,
	reverse: Event,
}

History :: struct {
	done, undone: [dynamic]Event,
	last_time, last_start, last_end: int,
	depth: int,
	group_delay: Maybe(i64),
	preserve_items: bool,
}

@(private = "file")
history_move_of :: proc(tr: editor.Transaction) -> ^History_Move {
	if meta, ok := editor.get_meta(tr, HISTORY_META_KEY); ok {
		if ptr, is_ptr := meta.(rawptr); is_ptr {
			return (^History_Move)(ptr)
		}
	}
	return nil
}

@(private = "file")
push_inverses :: proc(
	event: ^Event,
	schema: model.Schema,
	inverses: []transform.Step,
	preserve := false,
) {
	for inverse in inverses {
		if !preserve && len(event.inverses) != 0 {
			last := &event.inverses[len(event.inverses) - 1]
			if merged, ok := transform.merge_replacements(schema, inverse, last^); ok {
				last^ = merged
				continue
			}
		}
		append(&event.inverses, inverse)
	}
}

// Supply a monotonic millisecond timestamp. Explicit boundaries are useful for
// commands and make history tests independent of the clock.
record :: proc(h: ^History, tr: editor.Transaction, time_ms: int, boundary := false) {
	if boundary {
		h.last_start, h.last_end = -1, -1
	}
	if movement := history_move_of(tr); movement != nil {
		source, target := &h.done, &h.undone
		if movement.redo {
			source, target = target, source
		}
		assert(len(source^) > 0, "record each accepted history transaction once")
		pop(source)
		if len(movement.reverse.inverses) != 0 {
			append(target, movement.reverse)
		}
		h.last_start, h.last_end = -1, -1
		return
	}
	if len(tr.steps) == 0 {
		return
	}

	clear(&h.undone)
	adjacent := false
	if h.last_start >= 0 {
		for m in tr.maps {
			if len(m.ranges) == 0 {
				continue
			}
			for r in m.ranges {
				if r.start <= h.last_end && r.start + r.old_size >= h.last_start {
					adjacent = true
					break
				}
			}
			break
		}
	}

	delay := h.group_delay.? or_else 500
	if boundary || len(h.done) == 0 || !adjacent || delay <= 0 || i64(time_ms) - i64(h.last_time) > delay {
		append(&h.done, Event{selection = tr.before.selection})
	}
	push_inverses(&h.done[len(h.done) - 1], tr.before.schema, tr.inverses[:], h.preserve_items)

	depth := h.depth if h.depth > 0 else 100
	if len(h.done) > depth + 20 {
		copy(h.done[:depth], h.done[len(h.done) - depth:])
		resize(&h.done, depth)
	}

	h.last_time = time_ms
	h.last_start, h.last_end = -1, -1
	for i := len(tr.maps) - 1; i >= 0; i -= 1 {
		ranges := tr.maps[i].ranges
		if len(ranges) == 0 {
			continue
		}
		last := ranges[len(ranges) - 1]
		h.last_start, h.last_end = last.start, last.start + last.new_size
		break
	}
}

// A host that hasn't installed history passes nil. Queries and commands
// remain available and report that there is nothing to undo or redo.
history_depth :: proc(h: ^History, redo: bool) -> int {
	if h == nil {
		return 0
	}
	return len(h.undone) if redo else len(h.done)
}

history_transaction :: proc(h: ^History, state: editor.State, redo: bool) -> (editor.Transaction, bool) {
	if history_depth(h, redo) == 0 {
		return {}, false
	}

	source := &h.done
	if redo {
		source = &h.undone
	}
	event := source^[len(source^) - 1]
	tr := editor.transaction(state)
	for i := len(event.inverses) - 1; i >= 0; i -= 1 {
		if !editor.add_step(&tr, event.inverses[i]) {
			return {}, false
		}
	}

	switch sel in event.selection {
	case editor.Text_Selection:
		if !editor.select_between(&tr, sel.anchor, sel.head) {
			return {}, false
		}
	case editor.Node_Selection:
		if !editor.select_node(&tr, sel.pos) {
			editor.select_near(&tr, sel.pos)
		}
	case editor.All_Selection:
		editor.select_all(&tr)
	}

	pos := editor.selection_head(state.selection)
	if len(tr.steps) > 0 {
		if _, to, has_range := transform.step_range(tr.steps[0]); has_range {
			pos = to
		}
		if len(tr.maps) > 0 {
			if ranges := tr.maps[0].ranges; len(ranges) != 0 {
				last := ranges[len(ranges) - 1]
				pos = last.start + last.old_size
			}
		}
	}
	if near, found := editor.near_text(state, pos); found {
		pos = near
	}

	reverse := Event {
		selection = editor.Text_Selection{pos, pos},
	}
	push_inverses(&reverse, state.schema, tr.inverses[:], h.preserve_items)
	// Proposing undo must not consume it: a plugin can decline dispatch.
	move := new_clone(History_Move{redo, reverse})
	editor.set_meta(&tr, HISTORY_META_KEY, rawptr(move))
	return tr, true
}

@(private = "file")
map_event_selection :: proc(sel: editor.Selection, m: transform.Mapping) -> editor.Selection {
	switch s in sel {
	case editor.Text_Selection:
		return editor.Text_Selection {
			anchor = transform.map_pipeline(m, s.anchor).pos,
			head = transform.map_pipeline(m, s.head).pos,
		}
	case editor.Node_Selection:
		return editor.Node_Selection {
			pos = transform.map_pipeline(m, s.pos).pos,
			end = transform.map_pipeline(m, s.end).pos,
		}
	case editor.All_Selection:
		return editor.All_Selection {
			end = transform.map_pipeline(m, s.end).pos,
		}
	}
	return sel
}

@(private = "file")
advance_remap :: proc(m: transform.Mapping, old, mapped: transform.Step, mapped_ok: bool) -> transform.Mapping {
	context.allocator = context.temp_allocator
	back := transform.inverse_map(transform.step_map(old))
	prefix := transform.Mapping {
		maps = {back},
		to = 1,
	}
	next_m := transform.append_mapping(prefix, m)
	if mapped_ok {
		next := transform.step_map(mapped)
		next_m = transform.append_mapping(next_m, {maps = {next}, to = 1})
		pairs := make([][2]int, len(next_m.mirrors) + 1)
		copy(pairs, next_m.mirrors)
		pairs[len(next_m.mirrors)] = {0, next_m.to - 1}
		next_m.mirrors = pairs
	}
	return next_m
}

// Each older inverse is expressed in the document after undoing all newer
// changes. Move the mapping into that coordinate system before using it on
// the next inverse or on the event's selection bookmark.
@(private = "file")
remap_branch :: proc(events: []Event, changes: transform.Mapping) {
	m := changes
	for i := len(events) - 1; i >= 0; i -= 1 {
		event := &events[i]
		kept := make([dynamic]transform.Step, 0, len(event.inverses), context.temp_allocator)
		for j := len(event.inverses) - 1; j >= 0; j -= 1 {
			old := event.inverses[j]
			step, ok := transform.map_step(old, m)
			if ok {
				append(&kept, step)
			}
			m = advance_remap(m, old, step, ok)
		}
		clear(&event.inverses)
		for j := len(kept) - 1; j >= 0; j -= 1 {
			append(&event.inverses, kept[j])
		}
		event.selection = map_event_selection(event.selection, m)
	}
}

// The first count steps roll back local items, newest first. A mirror names
// the later step that actually reapplied that item on top of the remote edit.
// Its inverse was computed against the rebased document by add_step.
@(private = "file")
rebase_branch :: proc(
	branch: ^[dynamic]Event,
	tr: editor.Transaction,
	mapping: transform.Mapping,
	count: int,
) {
	older := len(branch^)
	remaining := mapping
	for older > 0 && remaining.from < count {
		older -= 1
		event := &branch^[older]
		keep := max(0, len(event.inverses) - (count - remaining.from))
		replayed := make([dynamic]transform.Step, 0, len(event.inverses) - keep, context.temp_allocator)
		for _ in keep ..< len(event.inverses) {
			index, has_mirror := transform.mirror_of(mapping, remaining.from)
			remaining.from += 1
			if has_mirror && index >= count && index < remaining.to {
				append(&replayed, tr.inverses[index])
				remaining.to = index
			}
		}
		resize(&event.inverses, keep)
		if keep > 0 {
			// Only a suffix of this event was rebased. Map its older
			// inverses (and the earlier events) through the remaining edits.
			remap_branch(branch^[:older + 1], remaining)
		} else {
			event.selection = map_event_selection(event.selection, remaining)
		}

		for i := len(replayed) - 1; i >= 0; i -= 1 {
			append(&event.inverses, replayed[i])
		}
		if len(event.inverses) == 0 {
			ordered_remove(branch, older)
		}
		if keep > 0 {
			return
		}
	}

	remap_branch(branch^[:older], remaining)
}

record_untracked :: proc(h: ^History, tr: editor.Transaction, mirrors: [][2]int = nil) {
	if len(tr.maps) == 0 {
		return
	}
	m := transform.Mapping {
		maps = tr.maps[:],
		to = len(tr.maps),
	}
	rebased := 0
	if meta, has_meta := editor.get_meta(tr, "rebased"); has_meta {
		if count, is_int := meta.(int); is_int {
			rebased = count
		}
	}
	if rebased > 0 {
		m.mirrors = mirrors
		rebase_branch(&h.done, tr, m, min(rebased, len(tr.steps)))
		rebase_branch(&h.undone, tr, m, min(rebased, len(tr.steps)))
	} else {
		// Ordinary untracked steps only contribute position maps to history.
		remap_branch(h.done[:], m)
		remap_branch(h.undone[:], m)
	}
	if h.last_start >= 0 {
		h.last_start = transform.map_pipeline(m, h.last_start, 1).pos
		h.last_end = transform.map_pipeline(m, h.last_end, -1).pos
	}
}

record_appended :: proc(h: ^History, tr: editor.Transaction, root: editor.Transaction, time_ms: int) {
	if len(tr.steps) == 0 {
		return
	}
	root_move := history_move_of(root)
	branch := &h.done
	if root_move != nil && !root_move.redo {
		branch = &h.undone
	}
	if len(branch^) == 0 {
		record(h, tr, time_ms, true)
		return
	}
	push_inverses(&branch^[len(branch^) - 1], tr.before.schema, tr.inverses[:], h.preserve_items)
	if root_move == nil {
		h.last_time = time_ms
		if h.last_start >= 0 {
			h.last_start = transform.map_through(tr.maps[:], h.last_start, 1)
			h.last_end = transform.map_through(tr.maps[:], h.last_end, -1)
		}
	}
}

compress_history :: proc(branch: []Event, schema: model.Schema) {
	for &event in branch {
		if len(event.inverses) <= 1 {
			continue
		}
		steps := slice.clone(event.inverses[:], context.temp_allocator)
		clear(&event.inverses)
		push_inverses(&event, schema, steps)
	}
}
