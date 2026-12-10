package builders

import "core:mem"
import "core:mem/virtual"

Test_Arena :: struct {
	arena:   virtual.Arena,
	backing: mem.Allocator,
}

// Allocate a scoped growing virtual.Arena backed by OS virtual memory so
// committed test objects live in the destroyed arena, transient scratch lives
// in context.temp_allocator (cleared on exit), and core:testing's outer
// Tracking_Allocator still catches any escaped heap leak or bad free.
@(deferred_out = destroy_test_arena)
test_arena :: proc(backing := context.allocator) -> mem.Allocator {
	state := new(Test_Arena, backing)
	state.backing = backing
	return virtual.arena_allocator(&state.arena)
}

destroy_test_arena :: proc(alloc: mem.Allocator) {
	free_all(context.temp_allocator)
	state := (^Test_Arena)(alloc.data)
	virtual.arena_destroy(&state.arena)
	free(state, state.backing)
}
