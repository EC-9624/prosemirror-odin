# Replay CLI

A JSON-driven CLI for scripting headless ProseMirror edits against the Odin library and
inspecting the resulting document, selection, stored marks, and steps.

- [`cmd/main.odin`](cmd/main.odin) — CLI entry point and JSON wire loader
- [`action.odin`](action.odin) — action schema and dispatch into the [`core/`](../../core/README.md) packages

## Build & run

Run from the repository root (requires Odin and Make):

```sh
make build/replay
build/replay request.json
```

Each action produces one JSON observation containing `handled`, `state`, and `steps`.

## Request format

Save a sequence such as the following to `request.json`:

```json
{
  "initial": {
    "doc": {"type": "doc", "content": [{"type": "paragraph"}]},
    "selection": {"type": "text", "anchor": 1, "head": 1}
  },
  "actions": [
    {"kind": "insert", "text": "a😀b"},
    {"kind": "select", "anchor": 4, "head": 4},
    {"kind": "insert", "text": "x"}
  ]
}
```

### Supported actions

| Category | `kind` values |
| --- | --- |
| Text & paste | `insert`, `insertAt`, `replaceWith`, `paste` |
| Selection | `select`, `selectNode`, `selectAll`, `selectParentNode`, `selectNodeBackward`, `selectNodeForward`, `selectTextblockStart`, `selectTextblockEnd` |
| Blocks & marks | `paragraph`, `heading2`, `setBlockType`, `split`, `splitBlockAs`, `splitBlockKeepMarks`, `lift`, `liftEmptyBlock`, `createParagraphNear`, `wrap`, `mark` |
| Joins | `join`, `joinForward`, `joinTextblockBackward`, `joinTextblockForward`, `joinUp`, `joinDown` |
| Lists & quotes | `list`, `orderedList`, `quote`, `splitItem`, `sinkListItem`, `liftListItem` |
| Steps & history | `replay`, `undo`, `redo` |

The `paste` action takes a ProseMirror `slice` (`content`, `openStart`, `openEnd`) and calls
`state.replace_selection` directly — the caller supplies content rather than a precomputed step.
For example, deleting across `blockquote(paragraph("ab"))` into a following `paragraph("cd")`
(`3..8`) emits a `replaceAround` step preserving `"d"`, yielding `blockquote(paragraph("ad"))`
with the caret at position `3`.

## Slice extraction mode

To extract a slice without applying an edit, pass `--slice` with a JSON file containing `doc`,
`from`, `to`, and `includeParents`:

```sh
build/replay --slice slice-request.json
```
