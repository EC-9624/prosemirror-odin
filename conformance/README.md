# Conformance & Differential Testing

This directory verifies the Odin library against pinned upstream ProseMirror JavaScript packages.
JavaScript is used only here as a reference oracle — the Odin library itself has no JS dependency.

## Quick commands

Run from the repository root:

```sh
make oracle                # Install pinned Node packages and verify fixtures.json provenance
make test-fixtures         # Replay the 42 checked-in reference sequences in Odin alone (no Node)
make differential          # Compare build/replay JSON output against upstream JS + seeded fuzzing
make coverage              # Run all 806 upstream cases and verify against COVERAGE.md
make conformance-headless  # Strict gate: fails on any mismatch across the 703 headless cases
make conformance           # Strict gate including the 103 DOM-only cases
```

## How the harnesses work

- **Checked-in fixture oracle (`reference.mjs` & `fixtures-test/oracle.odin`):**
  `reference.mjs` executes the pinned upstream packages headlessly (without `EditorView`) and
  records inputs, handled/declined flags, resulting states, steps, inverses, and mapped boundary
  positions into `fixtures.json`. `fixtures-test/oracle.odin` replays each action natively in
  Odin, independently replays the upstream steps, and verifies snapshot immutability under strict
  zero-leak tracking.
- **Differential & seeded trials (`differential.mjs`):**
  Compares JSON output from `build/replay` against the JS reference across the 42 fixture
  sequences, a 5,000-paragraph split + undo benchmark case, 1,000 deterministic flat editing
  actions, and 1,800 randomly seeded range-edit trials across 30 nested documents (checking
  selections, text/delete/slice replacements, and undo).
- **Upstream test corpus (`coverage.mjs` & `probe/`):**
  Vendored copies of the upstream test suites live in `conformance/upstream-tests/`.
  `coverage.mjs` runs the original test bodies with a deterministic clock and seed, dispatching
  package operations to Odin via `build/replay` and the test-only `build/probe`. It also
  independently replays every captured step (6,609 observations across 332 cases) to verify
  application, inversion, and position mapping. See [COVERAGE.md](../COVERAGE.md) for per-case
  results.

## Running targeted cases

```sh
node conformance/coverage.mjs --case 'history / tracks multiple levels of history'
node conformance/coverage.mjs --case 'joinBackward / joins list items' --strict
node conformance/coverage.mjs --list
```

Pass `--strict` to exit non-zero on any mismatch or missing native binding.

## Provenance & refreshing fixtures

- Pinned upstream versions are locked in `conformance/package.json` and
  `conformance/package-lock.json`.
- Verify vendored test files against upstream Git tags with:
  ```sh
  node conformance/coverage.mjs --verify-sources
  ```
- Run `npm run generate` inside `conformance/` only when intentionally regenerating
  `fixtures.json`, and pass `--update` to `coverage.mjs` only after reviewing changes to
  `COVERAGE.md`.
- Upstream attribution and license terms are in [UPSTREAM-LICENSE](../UPSTREAM-LICENSE).
