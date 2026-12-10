import { execFileSync } from "node:child_process";
import { mkdtempSync, writeFileSync, unlinkSync, rmdirSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";
import { Schema } from "prosemirror-model";
import { EditorState, TextSelection } from "prosemirror-state";
import { splitBlock, toggleMark } from "prosemirror-commands";
import { closeHistory, history, undo } from "prosemirror-history";
import { schema as nestedSchema } from "./schema.mjs";

const executable = fileURLToPath(new URL("../build/replay", import.meta.url));
const directory = mkdtempSync(join(tmpdir(), "pm-odin-"));
const file = join(directory, "case.json");
function compare(name, initial, actions, expected) {
  writeFileSync(file, JSON.stringify({ initial, actions }));
  const actual = JSON.parse(execFileSync(executable, [file], { maxBuffer: 32 * 1024 * 1024 }));
  assert.equal(actual.length, expected.length);
  for (let i = 0; i < actual.length; i++) {
    // Compare wire JSON: upstream keeps attrs in null-prototype objects.
    assert.deepEqual(
      actual[i],
      JSON.parse(JSON.stringify(expected[i])),
      `${name} action ${i}: ${JSON.stringify(actions[i])}`,
    );
  }
}
try {
  const fixtures = JSON.parse(readFileSync(new URL("./fixtures.json", import.meta.url)));
  for (const { name, initial, turns } of fixtures) {
    compare(
      name,
      initial,
      turns.map((t) => t.action),
      turns.map((t) => ({
        state: t.expected,
        handled: t.handled,
        steps: t.steps.map((s) => s.step),
      })),
    );
  }
  const schema = new Schema({
    nodes: { doc: { content: "paragraph+" }, paragraph: { content: "text*" }, text: {} },
    marks: { em: {}, strong: {} },
  });
  {
    const paragraph = schema.node("paragraph", null, schema.text("abcd"));
    const doc = schema.node("doc", null, Array.from({ length: 5000 }, () => paragraph));
    const selection = TextSelection.create(doc, 2500 * paragraph.nodeSize + 3);
    let state = EditorState.create({ doc, selection, plugins: [history()] });
    const initial = state.toJSON();
    const expected = [];
    for (const command of [splitBlock, undo]) {
      assert.ok(command(state, tr => {
        state = state.apply(tr);
        expected.push({ handled: true, state: state.toJSON(), steps: tr.steps.map(s => s.toJSON()) });
      }));
    }
    compare("middle paragraph split and undo", initial, [{ kind: "split" }, { kind: "undo" }], expected);
    console.log(`PASS 5,000-paragraph split + undo: upstream steps and documents match; carets ${selection.head} → ${expected[0].state.selection.head} → ${state.selection.head}`);
  }
  for (let seed = 1; seed <= 10; seed++) {
    let rng = seed;
    const pick = (n) => {
      rng = (Math.imul(rng, 1664525) + 1013904223) >>> 0;
      return Math.floor((rng / 0x100000000) * n);
    };
    let state = EditorState.create({ schema });
    const initial = state.toJSON(),
      actions = [],
      expected = [];
    for (let i = 0; i < 100; i++) {
      let action, tr;
      const dispatch = (result) => {
        tr = result;
      };
      switch (pick(5)) {
        case 0: {
          const valid = [];
          state.doc.forEach((p, start) => {
            let pos = start + 1;
            valid.push(pos);
            for (const scalar of p.textContent) {
              pos += scalar.length;
              valid.push(pos);
            }
          });
          const anchor = valid[pick(valid.length)],
            head = valid[pick(valid.length)];
          action = { kind: "select", anchor, head };
          tr = state.tr.setSelection(TextSelection.create(state.doc, anchor, head));
          break;
        }
        case 1: {
          const name = pick(2) ? "strong" : "em";
          action = { kind: "mark", name };
          toggleMark(schema.marks[name])(state, dispatch);
          break;
        }
        case 2:
          action = { kind: "split" };
          splitBlock(state, dispatch);
          break;
        default: {
          const text = ["a", "😀", "", "猫", " "][pick(5)];
          action = { kind: "insert", text };
          tr = state.tr.insertText(text);
        }
      }
      if (tr) state = state.apply(tr);
      actions.push(action);
      expected.push({
        handled: !!tr,
        state: state.toJSON(),
        steps: tr?.steps.map((s) => s.toJSON()) ?? [],
      });
    }
    compare(`seed ${seed}`, initial, actions, expected);
  }
  // Undo each generated edit so every trial starts with nested structure,
  // rather than converging on a flat paragraph after a few broad deletions.
  let nestedActions = 0;
  for (let seed = 1; seed <= 30; seed++) {
    let rng = Math.imul(seed, 0x9e3779b9) >>> 0;
    function pick(n) {
      rng = (Math.imul(rng, 1664525) + 1013904223) >>> 0;
      return Math.floor((rng / 0x100000000) * n);
    }
    function p() {
      if (!pick(4)) return nestedSchema.node("paragraph");
      const text = ["a😀", "猫b", "xy"][pick(3)];
      const marks = pick(2) ? [nestedSchema.mark("em")] : [];
      if (seed <= 24) return nestedSchema.node("paragraph", null, nestedSchema.text(text, marks));
      const parts = Array.from(text, (scalar) => {
        const target = pick(3);
        return nestedSchema.text(
          scalar,
          target ? [...marks, nestedSchema.mark("link", { href: "/" + target })] : marks,
        );
      });
      return nestedSchema.node("paragraph", null, parts);
    }
    function textblock() {
      const para = p();
      return seed > 12 && pick(2)
        ? nestedSchema.node("heading", { level: 1 + pick(6) }, para.content)
        : para;
    }
    function block(depth) {
      if (depth === 0) return textblock();
      if (pick(2)) return nestedSchema.node("blockquote", null, [block(depth - 1), textblock()]);
      return nestedSchema.node("bullet_list", null, [
        nestedSchema.node("list_item", null, [p(), block(depth - 1)]),
        nestedSchema.node("list_item", null, p()),
      ]);
    }
    const doc = nestedSchema.node("doc", null, [block(2), textblock(), block(1)]);
    let state = EditorState.create({ doc, plugins: [history()] });
    const positions = [];
    doc.descendants((node, start) => {
      if (!node.isTextblock) return;
      let pos = start + 1;
      positions.push(pos);
      for (const scalar of node.textContent) {
        pos += scalar.length;
        positions.push(pos);
      }
    });
    const initial = state.toJSON(),
      actions = [],
      expected = [];
    function apply(action, tr) {
      state = state.apply(closeHistory(tr));
      actions.push(action);
      expected.push({
        handled: true,
        state: state.toJSON(),
        steps: tr.steps.map((s) => s.toJSON()),
      });
    }
    for (let trial = 0; trial < 60; trial++) {
      const anchor = positions[pick(positions.length)],
        head = positions[pick(positions.length)];
      apply(
        { kind: "select", anchor, head },
        state.tr.setSelection(TextSelection.create(state.doc, anchor, head)),
      );
      let edit;
      if (trial % 3 === 0) {
        const a = positions[pick(positions.length)],
          b = positions[pick(positions.length)];
        const slice = doc.slice(Math.min(a, b), Math.max(a, b), pick(2) === 1);
        edit = state.tr.replaceSelection(slice);
        apply({ kind: "paste", slice: slice.toJSON() ?? {} }, edit);
      } else {
        const text = trial % 3 === 1 ? "" : "日";
        edit = state.tr.insertText(text);
        apply({ kind: "insert", text }, edit);
      }
      if (edit.docChanged) {
        undo(state, (tr) => apply({ kind: "undo" }, tr));
        assert.ok(state.doc.eq(doc));
      }
    }
    compare(`nested seed ${seed}`, initial, actions, expected);
    nestedActions += actions.length;
  }
  console.log(
    `PASS wire JSON: ${fixtures.length} reference sequences, 1,000 flat and ${nestedActions} nested seeded actions`,
  );
} finally {
  unlinkSync(file);
  rmdirSync(directory);
}
