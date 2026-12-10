package main

import "pm:commands"
import "pm:model"
import "pm:schema_basic"
import "pm:state"
import "core:fmt"
import "core:mem/virtual"

main :: proc() {
	arena: virtual.Arena
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)

	schema := schema_basic.schema()
	doc, valid := model.from_node(schema, {type = "doc", content = {{type = "paragraph"}}})
	assert(valid)
	before, ready := state.create_state(schema, doc, {anchor = 1, head = 1})
	assert(ready)

	tr := state.transaction(before)
	inserted := state.insert_text(&tr, "hello")
	assert(inserted)

	// The paragraph starts at position 1, so position 3 is between "he" and "llo".
	cursor := 3
	selected := state.set_selection(&tr, {anchor = cursor, head = cursor})
	assert(selected)
	handled := commands.split_block(&tr)
	assert(handled)

	after, applied := state.apply_transaction(before, tr)
	assert(applied)
	fmt.println(model.node_debug(model.to_node(schema, after.doc)))
}
