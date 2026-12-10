# ProseMirror in Odin

A headless [Odin](https://odin-lang.org/) implementation of the [ProseMirror](https://prosemirror.net/)
editing model: immutable documents, schema content expressions, composable steps and position
mapping, transactions, plugins, editing commands, lists, and undo/redo history.

No Node.js or browser runtime is required to use the library — JavaScript is only used by the
conformance test harness.

> **Disclaimer:** This project was built heavily with AI coding agents. Correctness is
> checked mechanically against pinned upstream ProseMirror packages via the differential
> harness, all 703 headless upstream test cases, strict `odin check -vet`, and zero-leak
> memory tracking — review carefully before relying on it in production.

## Packages & Conformance

The compatibility target is the headless behavior of six pinned ProseMirror packages (plus the
bundled basic schema). All **703 headless upstream cases** have named Odin tests in `make test`
and pass independent verification against upstream JavaScript in `make conformance-headless`
(alongside 6,609 replayed step contracts with 0 differences). See [COVERAGE.md](COVERAGE.md)
for the full per-case matrix.

| Odin package | Upstream target | Verified cases | Responsibility |
| --- | --- | ---: | --- |
| `pm:model` | `prosemirror-model` 1.25.13 | 208 / 208\* | Compiled schemas, persistent tree documents, UTF-16 positions, slices, diffs |
| `pm:transform` | `prosemirror-transform` 1.12.7 | 258 / 258 | Atomic steps, slice fitting, inversion, `Step_Map` / `Mapping`, JSON wire format |
| `pm:state` | `prosemirror-state` 1.4.4 | 35 / 35 | Selections, transactions, typed metadata, stateful plugins, JSON serialization |
| `pm:commands` | `prosemirror-commands` 1.7.2 | 134 / 134 | Splits, joins, lifts, `wrap_in`, selection navigation, mark toggling |
| `pm:schema_list` | `prosemirror-schema-list` 1.6.1 | 38 / 38 | `wrap_in_list`, split/lift/sink list items |
| `pm:history` | `prosemirror-history` 1.5.2 | 30 / 30 | Undo/redo stacks, edit grouping, compression, collaboration rebasing |
| `pm:schema_basic` | `prosemirror-schema-basic` | — | Standard basic schema compiled through `model.compile_schema` |

\* Excludes the 103 DOM-only cases in `model/test/test-dom.ts`.

### Design highlights

- **Persistent immutable trees:** Edits return a new `model.Document` that shares unchanged
  subtrees by pointer, with cached child sizes for UTF-16 position lookups.
- **Custom schemas & plugins:** Compile custom node/mark schemas via `model.compile_schema`
  (content expressions, `Node_Flag`, `Mark_Rule` attributes/exclusions/non-inclusivity) and
  attach native Odin plugins (`init`, `apply`, `filter`, `append_transactions`).
- **Explicit allocator contract:** Committed trees, steps, states, and history allocate from
  `context.allocator` (typically a caller-managed arena); transient scratch uses
  `context.temp_allocator`. All native suites run under strict leak tracking.
- **Decoupled layers:** `pm:history` attaches moves via transaction metadata rather than
  coupling `pm:state` to history internals.

### Out of scope

- DOM parsing, serialization, rendering, and browser input handling (`prosemirror-view`) — these
  belong to the host application.
- JavaScript plugin execution or network collaboration transport (though `pm:history` supports
  rebasing local history over remote steps).

## Quick start

Add `core/` to your Odin project (e.g., as a Git submodule or vendored directory) and pass
`-collection:pm=path/to/prosemirror-odin/core` to `odin`:

```odin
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
	defer free_all(context.temp_allocator)

	schema := schema_basic.schema()
	doc, valid := model.from_node(schema, {type = "doc", content = {{type = "paragraph"}}})
	assert(valid)
	before, ready := state.create_state(schema, doc, {anchor = 1, head = 1})
	assert(ready)

	tr := state.transaction(before)
	assert(state.insert_text(&tr, "hello"))
	assert(state.set_selection(&tr, {anchor = 3, head = 3}))
	assert(commands.split_block(&tr))

	after, applied := state.apply_transaction(before, tr)
	assert(applied)
	fmt.println(model.node_debug(model.to_node(schema, after.doc)))
	// Output: doc(paragraph("he"), paragraph("llo"))
}
```

Run the bundled examples from the repository root:

```sh
odin run examples/headless -collection:pm=core
odin run examples/custom-editor -collection:pm=core
```

See [`core/README.md`](core/README.md) for the full API guide, ProseMirror-to-Odin mapping
table, typed error handling (`model.Model_Error`, `transform.Step_Error`), and memory rules.

## Repository layout

| Path | Description |
| --- | --- |
| [`core/`](core/README.md) | The Odin `pm:` library packages |
| [`examples/headless/`](examples/headless/main.odin) | Minimal headless editing example (`"hello"` → split into two paragraphs) |
| [`examples/custom-editor/`](examples/custom-editor/main.odin) | Custom schema (`callout`, `highlight`), stateful plugin with `append_transactions`, and undo/redo |
| [`tools/replay/`](tools/replay/README.md) | JSON CLI for scripting edits and inspecting documents, selections, and steps |
| [`tests/`](tests/) | Native Odin tests grouped by package, plus [Odin-specific regressions](tests/regressions/) |
| [`conformance/`](conformance/README.md) | Differential harness and upstream JS conformance runner |

## Verification & development

Tested with Odin `dev-2026-12` and Node 24. Native checks require only Odin, Make, and awk;
JS conformance targets require `make oracle` first.

```sh
make vet                  # Odin compiler vet & strict-style checks across all 21 packages
make test                 # 703 native upstream tests, inventory check, and regressions (zero-leak)
make test-fixtures        # Replay the 42 checked-in reference sequences in Odin (zero-leak)
make fmt                  # Format all .odin sources in place with odinfmt
make fmt-check            # Verify .odin formatting without modifying files
make oracle               # Install locked upstream JS packages and verify fixture provenance
make differential         # Compare the Odin replay CLI against the JS reference
make coverage             # Run full upstream corpus and check per-case results against COVERAGE.md
make conformance-headless # Strict gate on all 703 headless cases (skips model/test/test-dom.ts)
make conformance          # Same corpus including DOM cases
make clean                # Remove generated artifacts under build/
```

`make test` and `make test-fixtures` run with `-define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true`.
The upstream test files are vendored in `conformance/upstream-tests/`; pass
`node conformance/coverage.mjs --verify-sources` to check them against their pinned Git tags.

## License & Attribution

This library is released under the [MIT License](LICENSE).
ProseMirror's design and vendored upstream test suites are copyright Marijn Haverbeke and
contributors under the MIT License; see [UPSTREAM-LICENSE](UPSTREAM-LICENSE).
