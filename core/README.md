# Using the `pm` Library

The Odin library lives under `core/` and is imported via the `pm:` collection
(`-collection:pm=core`, preconfigured in [`ols.json`](../ols.json) and [`Makefile`](../Makefile)).

**Contents:**
[Quick example](#quick-example) ·
[ProseMirror to Odin](#prosemirror-to-odin) ·
[Core types and errors](#core-types-and-errors) ·
[Transactions, plugins, and history](#transactions-plugins-and-history) ·
[Memory and allocators](#memory-and-allocators) ·
[Custom schemas](#custom-schemas) ·
[Codebase map](#codebase-map)

---

## Quick example

Import only the packages you need: `pm:model`, `pm:transform`, `pm:state`, `pm:commands`,
`pm:schema_list`, `pm:history`, and `pm:schema_basic`.

```odin
import "pm:model"
import "pm:schema_basic"
import "pm:state"

schema := schema_basic.schema()
doc, valid := model.from_node(schema, {type = "doc", content = {{type = "paragraph"}}})
assert(valid)
before, ready := state.create_state(schema, doc, {anchor = 1, head = 1})
assert(ready)

tr := state.transaction(before)
assert(state.insert_text(&tr, "a😀b"))
after, applied := state.apply_transaction(before, tr)
assert(applied)
// `before` is unchanged. `state.selection_head(after.selection)` is 5 (UTF-16 units).
```

See the full runnable examples:
- [`examples/headless/main.odin`](../examples/headless/main.odin) — minimal typing + split
- [`examples/custom-editor/main.odin`](../examples/custom-editor/main.odin) — custom schema, stateful plugin, and undo/redo

---

## ProseMirror to Odin

In JS, commands receive `(state, dispatch)`. In Odin, you create a `state.Transaction`, pass
`&tr` to the command, and apply `tr` when the command returns `true`.

| ProseMirror JS | Odin (`pm:`) | Notes |
| --- | --- | --- |
| `EditorState.create(...)` | `state.create_state(schema, doc, sel)` | Build `doc` with `model.from_node` |
| `state.tr`; `state.apply(tr)` | `state.transaction(st)`; `state.apply_transaction(st, tr)` | Immutable snapshots; publish on `ok` |
| `state.applyTransaction(tr)` | `state.apply_transactions(st, tr)` | Returns `result.state` and accepted `result.transactions` |
| `node.slice(a, b)` | `model.slice_node(schema, node, a, b)` | Also works on non-document roots |
| `tr.replaceSelection(slice)` | `state.replace_selection(&tr, slice)` | Paste or delete at current selection |
| `tr.insertText(text[, a, b])` | `state.insert_text(&tr, text)` / `state.insert_text_at(&tr, a, b, text)` | Selection-based or explicit range |
| `splitBlock` / `splitListItem` | `commands.split_block(&tr)` / `schema_list.split_list_item(&tr)` | Try list split first on Enter, then fall back |
| `wrapIn` / `wrapInList` | `commands.wrap_in(&tr, name, attrs)` / `schema_list.wrap_in_list(&tr, name, attrs)` | `wrap_in_list` handles list items & nesting |
| `joinBackward` / `joinForward` | `commands.join_backward(&tr)` / `commands.join_at_edge(&tr, 1)` | Direction `-1` or `1` |
| `toggleMark(type, attrs)` | `commands.toggle_mark(&tr, name, attrs)` | Optional `model.Attrs`; toggles cursor `stored_marks` |
| `undo` / `redo` | `history.history_transaction(&hist, st, redo)` | `false` = undo, `true` = redo |

---

## Core types and errors

### Positions & slices
- Position `0` is before the first child of the document.
- Text counts **1 per UTF-16 code unit**, leaf nodes count **1**, and containers add **1 open + 1 close**
  (in `doc(p("ab"))`, `"ab"` is `1..3`).
- `model.Slice` carries `{content, open_start, open_end}` (`openStart`/`openEnd` in JSON).
- `model.block_range_between` resolves whole sibling block ranges for lift/wrap operations.

### Selections & stored marks
- `state.Selection` is a `#no_nil` union of `Text_Selection`, `Node_Selection`, and `All_Selection`.
- Use helpers instead of switching manually: `state.selection_anchor`, `state.selection_head`,
  `state.selection_from`, `state.selection_to`, `state.selection_empty`.
- `State.stored_marks` is `Maybe(Stored_Marks)` (`nil` inherits marks from surrounding text via
  `state.input_marks`).

### Steps & JSON wire format
- `transform.Step` is a union of `Replace_Step`, `Replace_Around_Step`, `Add_Mark_Step`,
  `Remove_Mark_Step`, `Mark_Set_Step`, `Attr_Step`, `Doc_Attr_Step`, `Add_Node_Mark_Step`, and
  `Remove_Node_Mark_Step` (`nil` is a valid no-op).
- Convert to/from ProseMirror JSON with `transform.wire_step` and `transform.step_from_wire`.

### Typed errors

Validation and step application expose typed errors alongside `bool` helpers:

```odin
node, err := model.create_node_checked(schema, "heading", attrs)
if !model.is_ok(err) {
	// inspect err.kind (Model_Error_Kind) or model.error_message(err)
}

res, step_err := transform.apply_step_with_reason(schema, doc, step)
if !transform.is_step_ok(step_err) {
	// inspect step_err.kind (Step_Error_Kind) or transform.step_error_message(step_err)
}
```

- **Model (`model.Model_Error`):** `validate_attrs`, `create_mark`, `create_node`,
  `create_node_checked`, `check_node`, `replace_node`.
- **Transform (`transform.Step_Error`):** `apply_step_with_reason` (or `apply_step` for a simple `bool`).

---

## Transactions, plugins, and history

- **Atomic staging:** If `state.add_step` returns `false`, the transaction is left untouched.
- **Metadata:** Attach typed values (`int`, `bool`, `string`, `^Transaction`, `rawptr`) via
  `state.set_meta` / `state.get_meta`.
- **Plugins:** Native Odin callbacks (`init`, `apply`, `filter`, `append_transactions`) taking
  `self: ^Plugin` and optional `user_data: rawptr`. Filtered transactions succeed with the
  original state and an empty `result.transactions`.
- **Decoupled history:** `pm:state` does not import `pm:history`. History moves attach to
  transactions via the `"history$"` metadata key.

Typical dispatch loop with plugins and history:

```odin
defer free_all(context.temp_allocator)
res, ok := state.apply_transactions(st, tr)
if ok && len(res.transactions) > 0 {
	history.record(&hist, res.transactions[0], time_ms)
	for appended in res.transactions[1:] {
		history.record_appended(&hist, appended, res.transactions[0], time_ms)
	}
	st = res.state
}
```

- **Grouping:** Pass a monotonic millisecond timestamp to `history.record`. `History.group_delay`
  is `Maybe(i64)` (`nil` = `500` ms, `0` = disable grouping).
- **Untracked edits & rebasing:** Use `history.record_untracked` to remap history over remote or
  non-undoable edits. For collab rebasing, set `state.set_meta(&tr, "rebased", count)` (see the
  [rebasing test](../tests/history/history_test.odin)).

---

## Memory and allocators

Documents are **persistent immutable trees** (`Document` holds only its `^Tree_Node` root and
validated schema ID). Edits rebuild only the modified spine and share unchanged subtrees by
pointer.

| Lifetime | Allocator | Rule |
| --- | --- | --- |
| **Committed state** (`Document`, `State`, `Step`, `History`) | `context.allocator` | Typically an editor/document arena. Keep it (and your schema/plugin data) alive while snapshots reference them. |
| **Transient scratch** (paths, slices, candidates, remaps) | `context.temp_allocator` | Call `free_all(context.temp_allocator)` periodically (e.g., after each dispatched edit). |
| **Long-lived compaction** | New arena | Copy live trees into a fresh arena with `model.clone_document`, `model.clone_tree_node`, or `model.rebuild_root_with_children`, then destroy the old arena. |

`model.to_node` returns a borrowed read-only view (no deep copy). For quick inspection without
materializing trees, use `model.document_size(doc)`, `model.token_at(doc, pos)`, and
`model.tree_node_at(doc, pos)`.

---

## Custom schemas

Compile custom schemas with `model.compile_schema` (see [`schema_basic/schema.odin`](schema_basic/schema.odin)
and [`examples/custom-editor/main.odin`](../examples/custom-editor/main.odin)):

- **Content expressions:** Groups, choices, sequences, `?`, `*`, `+`, `{m, n}`, `{m,}`.
- **`model.Node_Flag`:** `.Code` (code-block newline conversion), `.Linebreak` (linebreak leaf
  conversion), `.Non_Selectable`, `.Defining`, `.Defining_Content`, `.Defining_Context`,
  `.Isolating`, `.No_Marks`, `.Atom`, `.Leaf`, `.Inline`, `.Required_Attrs`.
- **`model.Mark_Rule`:** Arbitrary `attributes` (`Attribute_Spec`), `excludes`, and `noninclusive`
  boundary inheritance.
- **Unicode safety:** Positions count UTF-16 units (including inside surrogate pairs), while text
  selections and edits enforce Unicode scalar boundaries so lone surrogates cannot be produced.

---

## Codebase map

Inside `core/`, packages use relative imports so the `pm:` collection stays relocatable.
Dependencies flow strictly one way: `model` → `transform` → `state` → `{commands, schema_list, history}`.

| Package | Responsibility | Tests | Make target |
| --- | --- | --- | --- |
| [`core/model/`](model) | Trees, schemas, positions, slices, exact replacement | [`tests/model/`](../tests/model) (208) | `make test-model` |
| [`core/transform/`](transform) | Fit, apply, invert, and map steps | [`tests/transform/`](../tests/transform) (258) | `make test-transform` |
| [`core/state/`](state) | Selections, transactions, plugins, JSON wire | [`tests/state/`](../tests/state) (35) | `make test-state` |
| [`core/commands/`](commands) | Splits, joins, wraps, lifts, mark toggles | [`tests/commands/`](../tests/commands) (134) | `make test-commands` |
| [`core/schema_list/`](schema_list) | List wrapping and item split/lift/sink | [`tests/schema_list/`](../tests/schema_list) (38) | `make test-schema_list` |
| [`core/history/`](history) | Undo/redo stacks, grouping, rebasing | [`tests/history/`](../tests/history) (30) | `make test-history` |
| [`core/schema_basic/`](schema_basic) | Bundled schema via `model.compile_schema` | — | — |

### Finding upstream equivalents

| Upstream file | Odin files |
| --- | --- |
| `prosemirror-transform/src/structure.ts` | [`join.odin`](transform/join.odin), [`lift.odin`](transform/lift.odin), [`blocks.odin`](transform/blocks.odin), [`structure.odin`](transform/structure.odin) |
| `prosemirror-transform/src/map.ts` | [`step_map.odin`](transform/step_map.odin), [`mapping.odin`](transform/mapping.odin) |
| `prosemirror-transform/src/replace.ts` | [`fit.odin`](transform/fit.odin), [`replace_range.odin`](transform/replace_range.odin) |

**Tracing a command:** e.g. for Backspace joins, follow [`commands/join.odin`](commands/join.odin)
(why it triggers) → [`transform/join.odin`](transform/join.odin) (which steps it builds) →
[`state/join.odin`](state/join.odin) (how steps commit together).

**Finding a test:** Search `tests/` for any title from [COVERAGE.md](../COVERAGE.md) (`// Case:`
and `// Upstream:` tags are checked by `make test-inventory`). Odin-specific regressions live in
[`tests/regressions/`](../tests/regressions).
