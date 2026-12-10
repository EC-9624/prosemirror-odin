import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import path from "node:path";
import { require, root } from "./upstream.mjs";

const { schema } = require("prosemirror-test-builder");
const {
  ReplaceStep,
  ReplaceAroundStep,
  AddMarkStep,
  RemoveMarkStep,
  AddNodeMarkStep,
  RemoveNodeMarkStep,
  AttrStep,
  DocAttrStep,
} = require("prosemirror-transform");
const nodes = new Set([
  "doc",
  "paragraph",
  "heading",
  "blockquote",
  "bullet_list",
  "ordered_list",
  "list_item",
  "text",
  "image",
  "code_block",
  "horizontal_rule",
  "hard_break",
]);
const marks = new Set(["em", "strong", "link", "code"]);
function encodable(node) {
  return (
    nodes.has(node.type) &&
    (node.marks ?? []).every((m) => marks.has(m.type)) &&
    (node.content ?? []).every(encodable)
  );
}

// These are independent, lower-level assertions, including for commands the
// port cannot generate yet. Never promote a test to verified for step replay.
export function stepContracts(file) {
  const cases = [],
    unique = new Map();
  function capture(step, doc, result) {
    if (doc.type.schema !== schema) return;
    const input = { doc: doc.toJSON(), step: step.toJSON() };
    if (
      !encodable(input.doc) ||
      !(input.step.slice?.content ?? []).every(encodable) ||
      (input.step.mark && !marks.has(input.step.mark.type))
    )
      return;
    const key = JSON.stringify(input);
    if (!unique.has(key)) {
      let expected = null;
      if (!result.failed) {
        const ranges = [];
        step
          .getMap()
          .forEach((from, to, start, end) =>
            ranges.push({ start: from, old_size: to - from, new_size: end - start }),
          );
        expected = { doc: result.doc.toJSON(), inverse: step.invert(doc).toJSON(), ranges };
      }
      unique.set(key, {
        input: key,
        expected: JSON.parse(JSON.stringify(expected)),
        tests: new Set(),
      });
    }
    unique.get(key).tests.add(cases.at(-1));
  }
  return {
    reference(test) {
      const index = { name: test.name, checks: 0, differences: 0, unsupported: 0 };
      cases.push(index);
      const restorers = [];
      try {
        for (const type of [
          ReplaceStep,
          ReplaceAroundStep,
          AddMarkStep,
          RemoveMarkStep,
          AddNodeMarkStep,
          RemoveNodeMarkStep,
          AttrStep,
          DocAttrStep,
        ]) {
          const original = type.prototype.apply;
          type.prototype.apply = function (doc) {
            const result = original.call(this, doc);
            capture(this, doc, result);
            return result;
          };
          restorers.push(() => {
            type.prototype.apply = original;
          });
        }
        index.assertions = test.body();
      } finally {
        for (const restore of restorers) restore();
      }
      return index;
    },
    verify() {
      if (!unique.size) return;
      writeFileSync(file, [...unique.keys()].join("\n"));
      const lines = execFileSync(path.join(root, "build/probe"), ["--steps", file], {
        encoding: "utf8",
        maxBuffer: 128 * 1024 * 1024,
      })
        .trimEnd()
        .split("\n");
      assert.equal(lines.length, unique.size, "one native response per upstream step contract");
      let i = 0;
      for (const contract of unique.values()) {
        const actual = JSON.parse(lines[i++]);
        let mismatch;
        if (actual !== "unsupported document") {
          try {
            assert.deepEqual(actual, contract.expected);
          } catch (err) {
            mismatch = `${contract.input}\n${err.message}`;
          }
        }
        for (const test of contract.tests) {
          if (actual === "unsupported document") {
            test.unsupported++;
            continue;
          }
          test.checks++;
          if (mismatch) {
            test.differences++;
            test.firstDifference ??= mismatch;
          }
        }
      }
    },
  };
}
