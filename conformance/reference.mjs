import { readFileSync, writeFileSync } from "node:fs";
import assert from "node:assert/strict";
import { Fragment, Slice } from "prosemirror-model";
import { schema } from "./schema.mjs";
import { Step } from "prosemirror-transform";
import { EditorState, TextSelection, NodeSelection, AllSelection } from "prosemirror-state";
import { splitBlock, joinBackward, toggleMark, wrapIn, setBlockType } from "prosemirror-commands";
import { splitListItem, wrapInList } from "prosemirror-schema-list";
import { history, closeHistory, undo, redo } from "prosemirror-history";

const paragraph = (text) => schema.node("paragraph", null, text ? schema.text(text) : []);
const doc = (...children) => schema.node("doc", null, children);
const select = (anchor, head = anchor) => ({ kind: "select", anchor, head });
const insert = (text) => ({ kind: "insert", text });
const mark = (name) => ({ kind: "mark", name });
const command = (kind) => ({ kind });
const replay = (step) => ({ kind: "replay", step });
const quote = (...blocks) => schema.node("blockquote", null, blocks);
const list = (...texts) =>
  schema.node(
    "bullet_list",
    null,
    texts.map((text) => schema.node("list_item", null, paragraph(text))),
  );
const paste = (slice) => ({ kind: "paste", slice: slice.toJSON() });
const copied = doc(paragraph("foo"), paragraph("bar")).slice(2, 7, true);
const heading = (text, level = 2) =>
  schema.node("heading", { level }, text ? schema.text(text) : []);
const cases = [
  [
    "non-inclusive link endpoints, paste and undo",
    doc(
      schema.node("paragraph", null, [
        schema.text("a"),
        schema.text("xy", [schema.mark("link", { href: "https://example.org" })]),
        schema.text("b"),
      ]),
    ),
    [
      select(2),
      insert("L"),
      select(4),
      insert("I"),
      select(6),
      insert("R"),
      command("undo"),
      select(4, 5),
      paste(
        doc(
          schema.node(
            "paragraph",
            null,
            schema.text("copy", [schema.mark("link", { href: "/other" })]),
          ),
        ).slice(2, 4, true),
      ),
      command("undo"),
    ],
  ],
  [
    "toggle and remove neighboring link targets",
    doc(paragraph("word")),
    [
      select(1, 3),
      { kind: "mark", name: "link", text: "/one" },
      select(3, 5),
      { kind: "mark", name: "link", text: "/two" },
      select(1, 5),
      { kind: "mark", name: "link", text: "/unused" },
      command("undo"),
      select(5),
      { kind: "mark", name: "link", text: "/three" },
      insert("!"),
    ],
  ],
  [
    "H2 conversion, middle and end splits, undo",
    doc(paragraph("helloworld")),
    [
      select(6),
      command("heading2"),
      command("split"),
      select(13),
      command("split"),
      command("undo"),
      command("undo"),
      command("undo"),
    ],
  ],
  ["heading split at start", doc(heading("abc")), [command("split"), command("undo")]],
  ["empty heading splits to paragraph", doc(heading("")), [command("split"), command("undo")]],
  [
    "missing heading level uses schema default",
    doc(paragraph("end")),
    [
      replay({ stepType: "replace", from: 0, to: 0, slice: { content: [{ type: "heading" }] } }),
      command("undo"),
    ],
  ],
  [
    "convert backward multiblock selection",
    doc(heading("one", 3), paragraph("two")),
    [select(8, 2), command("heading2"), command("heading2"), command("paragraph"), command("undo")],
  ],
  [
    "heading cannot replace required list paragraph",
    doc(list("abc")),
    [select(4), command("heading2")],
  ],
  [
    "paste open heading slice into empty paragraph",
    doc(paragraph("")),
    [paste(doc(heading("copied", 3)).slice(1, 7, true)), command("undo")],
  ],
  [
    "paste heading and paragraph mid-heading",
    doc(heading("ab")),
    [select(2), paste(doc(heading("pq", 3), paragraph("rs")).slice(2, 6, true)), command("undo")],
  ],
  [
    "delete across heading and paragraph",
    doc(heading("ab"), paragraph("cd")),
    [select(2, 6), insert(""), command("undo")],
  ],
  [
    "join paragraph to heading",
    doc(heading("ab"), paragraph("cd")),
    [select(5), command("join"), command("undo")],
  ],
  [
    "delete from quote into paragraph",
    doc(quote(paragraph("ab")), paragraph("cd")),
    [select(3, 8), insert(""), command("undo"), command("redo")],
  ],
  [
    "delete from paragraph into quote",
    doc(paragraph("ab"), quote(paragraph("cd"))),
    [select(7, 2), insert(""), command("undo")],
  ],
  [
    "replace across list items",
    doc(list("ab", "cd")),
    [select(4, 10), insert("猫"), command("undo")],
  ],
  [
    "paste two partial paragraphs across quote boundary",
    doc(quote(paragraph("ab")), paragraph("cd")),
    [select(3, 8), paste(copied), command("undo"), command("redo")],
  ],
  [
    "paste block at start of nested paragraph",
    doc(list("ab", "cd")),
    [select(3), paste(new Slice(quote(paragraph("q")).content, 0, 0)), command("undo")],
  ],
  [
    "wrap a pasted list item in a list",
    doc(paragraph("ab")),
    [
      select(2),
      paste(new Slice(Fragment.from(schema.node("list_item", null, paragraph("item"))), 0, 0)),
      command("undo"),
    ],
  ],
  [
    "paste empty open paragraph and text",
    doc(quote(paragraph("head")), paragraph("tail")),
    [
      select(3, 10),
      paste(new Slice(Fragment.fromArray([paragraph(""), paragraph("end")]), 1, 1)),
      command("undo"),
    ],
  ],
  [
    "resolve nested marked text",
    doc(
      paragraph(""),
      schema.node(
        "blockquote",
        null,
        schema.node("paragraph", null, [
          schema.text("a😀"),
          schema.text("bc", [schema.mark("em")]),
        ]),
      ),
    ),
    [],
  ],
  ["upstream: applies transform transactions", doc(paragraph("")), [insert("hi")]],
  ["UTF-16 caret", doc(paragraph("a😀b")), [select(4), insert("x")]],
  [
    "backward selection; undo and redo",
    doc(paragraph("hello")),
    [select(5, 2), insert("a"), command("undo"), command("redo")],
  ],
  ["split and join", doc(paragraph("foobar")), [select(4), command("split"), command("join")]],
  ["split a selection", doc(paragraph("abcd")), [select(2, 4), command("split")]],
  [
    "stored marks and inheritance",
    doc(paragraph("")),
    [mark("strong"), insert("bold"), mark("em"), insert("!"), mark("em"), insert(".")],
  ],
  [
    "format selection",
    doc(paragraph("one two")),
    [select(4, 8), mark("strong"), select(1, 8), mark("strong"), command("undo"), command("redo")],
  ],
  [
    "cross-paragraph deletion",
    doc(paragraph("foo"), paragraph("bar")),
    [select(3, 7), insert(""), command("undo")],
  ],
  [
    "nested paragraph split",
    doc(schema.node("blockquote", null, paragraph("abc"))),
    [select(3), command("split"), command("undo")],
  ],
  [
    "split inside list item",
    doc(schema.node("bullet_list", null, schema.node("list_item", null, paragraph("list")))),
    [select(5), command("split")],
  ],
  ["cannot join at document start", doc(paragraph("a")), [command("join")]],
  [
    "schema rejects inline root",
    doc(paragraph("x")),
    [
      replay({
        stepType: "replace",
        from: 0,
        to: 0,
        slice: { content: [{ type: "text", text: "bad" }] },
      }),
    ],
  ],
  [
    "structure guard rejects overwrite",
    doc(paragraph("abc")),
    [replay({ stepType: "replace", from: 1, to: 2, structure: true })],
  ],
  [
    "closed block slice",
    doc(paragraph("end")),
    [
      replay({
        stepType: "replace",
        from: 0,
        to: 0,
        slice: { content: [paragraph("start").toJSON()] },
      }),
    ],
  ],
  [
    "wrap and unwrap selected blocks",
    doc(paragraph("one"), paragraph("two")),
    [select(2, 7), command("quote"), command("undo"), command("redo")],
  ],
  [
    "wrap in bullet list",
    doc(paragraph("one"), paragraph("two")),
    [select(2, 7), command("list"), select(4), command("splitItem"), command("undo")],
  ],
  ["do not split list item outside list", doc(paragraph("a")), [command("splitItem")]],
  [
    "reject open gap",
    doc(paragraph("abc")),
    [replay({ stepType: "replaceAround", from: 0, to: 5, gapFrom: 1, gapTo: 5, insert: 0 })],
  ],
  [
    "marks preserved by deletion",
    doc(paragraph("abcd")),
    [select(2, 4), mark("strong"), select(2, 4), insert(""), insert("x")],
  ],
  [
    "replace whole document then undo",
    doc(paragraph("one"), paragraph("two")),
    [command("selectAll"), insert(""), command("undo"), insert("猫")],
  ],
  [
    "replace a selected block",
    doc(paragraph("one"), paragraph("two")),
    [{ kind: "selectNode", anchor: 0 }, insert("x"), command("undo"), insert("")],
  ],
  [
    "grouped typing and redo invalidation",
    doc(paragraph("")),
    [
      insert("a"),
      { ...insert("😀"), group: true },
      { ...insert("b"), group: true },
      command("undo"),
      command("redo"),
      command("undo"),
      insert("new"),
      command("redo"),
    ],
  ],
];
const fixture = cases.map(([name, initialDoc, actions]) => {
  let state = EditorState.create({ doc: initialDoc, plugins: [history()] });
  const initial = state.toJSON();
  const turns = actions.map((action, i) => {
    const before = state.toJSON();
    let transaction;
    const dispatch = (tr) => {
      transaction = tr;
    };
    let handled = true;
    switch (action.kind) {
      case "select":
        dispatch(
          state.tr.setSelection(TextSelection.create(state.doc, action.anchor, action.head)),
        );
        break;
      case "selectNode":
        dispatch(state.tr.setSelection(NodeSelection.create(state.doc, action.anchor)));
        break;
      case "selectAll":
        dispatch(state.tr.setSelection(new AllSelection(state.doc)));
        break;
      case "insert":
        dispatch(state.tr.insertText(action.text));
        break;
      case "heading2":
        handled = setBlockType(schema.nodes.heading, { level: 2 })(state, dispatch);
        break;
      case "paragraph":
        handled = setBlockType(schema.nodes.paragraph)(state, dispatch);
        break;
      case "paste":
        dispatch(state.tr.replaceSelection(Slice.fromJSON(schema, action.slice)));
        break;
      case "split":
        handled = splitBlock(state, dispatch);
        break;
      case "join":
        handled = joinBackward(state, dispatch);
        break;
      case "quote":
        handled = wrapIn(schema.nodes.blockquote)(state, dispatch);
        break;
      case "list":
        handled = wrapInList(schema.nodes.bullet_list)(state, dispatch);
        break;
      case "splitItem":
        handled = splitListItem(schema.nodes.list_item)(state, dispatch);
        break;
      case "mark":
        handled = toggleMark(
          schema.marks[action.name],
          action.name === "link" ? { href: action.text } : null,
        )(state, dispatch);
        break;
      case "undo":
        handled = undo(state, dispatch);
        break;
      case "redo":
        handled = redo(state, dispatch);
        break;
      case "replay": {
        const tr = state.tr;
        handled = !tr.maybeStep(Step.fromJSON(schema, action.step)).failed;
        if (handled) dispatch(tr);
        break;
      }
    }
    const steps = (transaction?.steps ?? []).map((step, i) => {
      const original = transaction.docs[i];
      const map = step.getMap();
      const positions = Array.from({ length: original.content.size + 1 }, (_, pos) => [
        map.map(pos, -1),
        map.map(pos, 1),
      ]);
      // Four bits per association encode the public deletion flags.
      const deletion = positions.map((_, pos) =>
        [-1, 1].map((assoc) => {
          const r = map.mapResult(pos, assoc);
          return (
            +r.deleted | (+r.deletedBefore << 1) | (+r.deletedAfter << 2) | (+r.deletedAcross << 3)
          );
        }),
      );
      return { step: step.toJSON(), inverse: step.invert(original).toJSON(), positions, deletion };
    });
    if (transaction) {
      // Fixtures explicitly choose grouping and never depend on wall-clock time.
      const previous = state;
      transaction.setTime(1000 + i);
      state = state.apply(action.group ? transaction : closeHistory(transaction));
      assert.deepEqual(previous.toJSON(), before);
    }
    return { action, handled, steps, expected: state.toJSON() };
  });
  const result = { name, initial, turns };
  if (name === "resolve nested marked text") {
    result.positions = Array.from({ length: initialDoc.content.size + 1 }, (_, pos) => {
      const p = initialDoc.resolve(pos);
      const path = Array.from({ length: p.depth + 1 }, (_, d) => ({
        type: p.node(d).type.name,
        start: p.start(d),
        end: p.end(d),
        index: p.index(d),
      }));
      return { pos, parentOffset: p.parentOffset, textOffset: p.textOffset, path };
    });
  }
  return result;
});
const output = new URL("./fixtures.json", import.meta.url);
const bytes = JSON.stringify(fixture, null, 2) + "\n";
if (process.argv.includes("--check")) assert.equal(readFileSync(output, "utf8"), bytes);
else writeFileSync(output, bytes);
console.log(
  `${fixture.length} oracle cases; ${fixture.reduce((n, c) => n + c.turns.length, 0)} actions`,
);
