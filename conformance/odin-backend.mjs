import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import path from "node:path";
import { require, root } from "./upstream.mjs";

const model = require("prosemirror-model"),
  transform = require("prosemirror-transform");
const stateAPI = require("prosemirror-state"),
  builders = require("prosemirror-test-builder");
const knownNodes = new Set([
  "doc",
  "heading",
  "paragraph",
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
const knownMarks = new Set(["strong", "em", "link", "code"]);
const wire = (value) => JSON.parse(JSON.stringify(value));
export class Missing extends Error {}
export class Difference extends Error {}

// The original test supplies the inputs, callbacks and assertions. Dispatch
// operations of the package under test to Odin. Other packages, and DTO
// construction/inspection, can be used by the fixture and its comparators.
// A missing operation is sticky even if upstream's ist.throws catches it.
export function backendFor(pkg, filePath) {
  const exports = require("prosemirror-" + pkg);
  const operations = new Map(),
    types = new Set(),
    commands = new WeakMap();
  for (const [name, value] of Object.entries(exports)) {
    if (typeof value !== "function") continue;
    operations.set(value, name);
    if (value.prototype && /^[A-Z]/.test(name)) {
      types.add(value);
      for (const [obj, prefix] of [
        [value, name],
        [value.prototype, name],
      ]) {
        for (const [key, d] of Object.entries(Object.getOwnPropertyDescriptors(obj))) {
          if (key === "constructor") continue;
          if (typeof d.value === "function") operations.set(d.value, `${prefix}.${key}`);
          if (d.get) operations.set(d.get, `${prefix}.${key}`);
        }
      }
    }
  }
  let current, checks, fault;
  const actualValues = new WeakSet(),
    transactions = new WeakMap(),
    mapResults = new WeakMap();
  const matches = new WeakMap();
  const histories = new WeakMap(),
    historyMoves = new WeakMap(),
    boundaries = new WeakSet();
  const historyOptions = new WeakMap();
  const pluginStates = new WeakMap(),
    propsOwners = new WeakMap(),
    appendedRoots = new WeakMap();
  const keyRequests = [],
    allocatedKeys = [];
  const pluginNames = (obj) =>
    Object.fromEntries(Object.entries(obj ?? {}).map(([n, p]) => [n, p.key]));
  function fixturePlugins(list) {
    return (list ?? []).map(({ key, spec }) => {
      if (spec.key?.key.startsWith("messageCount$")) return { key, kind: "count" };
      if (spec.filterTransaction && spec.appendTransaction) return { key, kind: "filterAppend" };
      if (spec.appendTransaction) return { key, kind: "appendY" };
      missing("unbound fixture plugin " + key);
    });
  }
  function upstreamOnly(fn) {
    const saved = current;
    current = null;
    try {
      return fn();
    } finally {
      current = saved;
    }
  }
  function savePluginState(state, plugins, obs) {
    pluginStates.set(state, {
      state: obs.state,
      plugins,
      fieldNames: Object.fromEntries(plugins.map((p) => [p.key, p.key])),
      fieldValues: obs.fields,
    });
    compare(
      "plugin configuration",
      obs.keys,
      state.plugins.map((p) => p.key),
    );
    compare("plugin state", obs.state, state.toJSON());
  }
  if (pkg === "transform")
    operations.set(model.ResolvedPos.prototype.blockRange, "ResolvedPos.blockRange");
  if (pkg === "history") {
    operations.set(stateAPI.EditorState.create, "history.createState");
    operations.set(stateAPI.EditorState.prototype.apply, "history.apply");
    operations.set(stateAPI.Plugin.prototype.getState, "history.pluginState");
  }
  const cache = new Map();
  function native(exe, input, ...flags) {
    const data = JSON.stringify(input),
      key = JSON.stringify([exe, flags, data]);
    if (!cache.has(key)) {
      writeFileSync(filePath, data);
      let output;
      try {
        output = execFileSync(path.join(root, "build", exe), [...flags, filePath], {
          encoding: "utf8",
          stdio: "pipe",
        });
      } catch (err) {
        if (err.status === 1 && err.stderr?.trim() === "invalid initial state")
          difference("Odin rejected the initial state");
        if (err.status === 1 && err.stderr?.trim() === "invalid slice input")
          difference("Odin rejected the slice input");
        throw err; // A crash, build error or malformed request is a harness failure.
      }
      cache.set(key, JSON.parse(output));
    }
    return cache.get(key);
  }
  function missing(op) {
    fault ??= new Missing(op);
    throw fault;
  }
  function difference(reason) {
    fault ??= new Difference(reason);
    throw fault;
  }
  function compare(op, actual, expected) {
    try {
      assert.deepEqual(actual, wire(expected));
    } catch (err) {
      difference(`${op}: ${err.message}`);
    }
    checks++;
  }
  function documentInput(doc) {
    if (!doc || doc.type.schema !== builders.schema) missing("custom schema");
    function check(node) {
      if (!knownNodes.has(node.type.name)) missing("node type " + node.type.name);
      for (const mark of node.marks)
        if (!knownMarks.has(mark.type.name)) missing("mark type " + mark.type.name);
    }
    check(doc);
    doc.descendants(check);
  }
  const probe = (op, fields) => native("probe", { op, ...fields });
  const attributes = (spec) =>
    Object.entries(spec.attrs ?? {}).map(([name, s]) => ({
      name,
      types: typeof s.validate === "string" ? s.validate : "",
      required: !("default" in s),
    }));
  function schemaRules(nodes) {
    return Object.values(nodes).map((type) => ({
      name: type.name,
      group: type.spec.group ?? "",
      content: type.spec.content ?? "",
      inline: type.isInline,
      attributes: attributes(type.spec),
      required_attrs: type.hasRequiredAttrs(),
      default_attrs: Object.fromEntries(
        Object.entries(type.spec.attrs ?? {}).map(([key, spec]) => [key, spec.default ?? null]),
      ),
      atom: !!type.spec.atom,
      isolating: !!type.spec.isolating,
      defining: !!type.spec.defining,
      no_marks: type.spec.marks === "",
      defining_content: !!type.spec.definingForContent,
      defining_context: !!type.spec.definingAsContext,
      linebreak: !!type.spec.linebreakReplacement,
      code: !!type.spec.code,
      non_selectable: type.spec.selectable === false,
    }));
  }
  function schemaConfig(schema, explicit = false) {
    if (schema === builders.schema && !explicit) return {};
    return {
      types: schemaRules(schema.nodes),
      markNames: Object.keys(schema.marks),
      markRules: Object.values(schema.marks).map(({ name, spec }) => ({
        name,
        group: spec.group ?? "",
        excludes: spec.excludes ?? name,
        noninclusive: spec.inclusive === false,
        attributes: attributes(spec),
      })),
    };
  }
  function historyCall(op, self, args, original) {
    switch (op) {
      case "history": {
        const options = args[0] ?? {};
        const unknown = Object.keys(options).filter(
          (k) => !["depth", "newGroupDelay", "preserveItems", "plugins"].includes(k),
        );
        if (unknown.length) missing("history configuration: " + unknown.join(", "));
        const plugin = original();
        const { plugins, ...config } = options;
        historyOptions.set(plugin, config);
        return plugin;
      }
      case "history.createState": {
        const state = original();
        documentInput(state.doc);
        // The suite's shared default plugin is created before case tracing.
        // Its PluginKey still identifies it in the state's configuration.
        const plugin = exports.history().spec.key.get(state);
        const options = historyOptions.get(plugin) ?? plugin?.spec.config ?? {};
        histories.set(state, {
          state: state.toJSON(),
          events: [],
          withoutHistory: !plugin,
          options,
        });
        return state;
      }
      case "closeHistory":
        boundaries.add(args[0]);
        return original();
      case "history.pluginState": {
        const record = histories.get(args[0]);
        if (!record) missing("history of unobserved EditorState");
        const result = original();
        return new Proxy(result, {
          get(target, key) {
            if (key !== "done") return target[key];
            return new Proxy(target.done, {
              get(branch, k) {
                if (k !== "compress") return branch[k];
                return (...args) => {
                  record.events = [...record.events, { kind: "compress" }];
                  return branch.compress(...args);
                };
              },
            });
          },
        });
      }
      case "history.apply": {
        const tr = args[0],
          before = histories.get(self);
        if (!before) missing("history of unobserved EditorState");
        const event = historyMoves.get(tr) ?? {
          kind: "edit",
          time: tr.time,
          steps: tr.steps.map((s) => s.toJSON()),
          selection: tr.selection.toJSON(),
          boundary: boundaries.has(tr),
          untracked: tr.getMeta("addToHistory") === false,
          rebased: tr.getMeta("rebased") ?? 0,
          mirrors: asMapping(tr.mapping).mirrors,
        };
        const applied = self.applyTransaction(tr),
          state = applied.state;
        // Additional transactions come from user plugin callbacks (fixture
        // inputs). Odin must generate undo/redo and group these edits itself.
        const appended = applied.transactions
          .slice(1)
          .map((t) => ({ steps: t.steps, selection: t.selection, time: t.time }));
        const request = { ...before, events: [...before.events, { ...event, appended }] };
        const actual = probe("history", request);
        compare(op, actual.state ?? actual, state.toJSON());
        compare(
          op,
          actual.steps,
          tr.steps.map((s) => s.toJSON()),
        );
        histories.set(state, request);
        return state;
      }
      case "undoDepth":
      case "redoDepth": {
        const state = histories.get(args[0]);
        if (!state) missing("history of unobserved EditorState");
        const actual = probe("history", state)[op === "undoDepth" ? "done" : "undone"];
        compare(op, actual, original());
        return actual;
      }
      case "undo":
      case "redo": {
        const [state, dispatch] = args,
          before = histories.get(state);
        if (!before) missing("history of unobserved EditorState");
        const event = { kind: op, time: Date.now() };
        const actual = probe("history", { ...before, events: [...before.events, event] });
        const handled = exports[op](
          state,
          dispatch &&
            ((tr) => {
              historyMoves.set(tr, event);
              dispatch(tr);
            }),
        );
        compare(op, actual.handled, handled);
        return actual.handled;
      }
      default:
        missing(op);
    }
  }
  function checkCommand(cmd, action, state, dispatch) {
    let after = state,
      steps = [],
      transaction;
    const handled = cmd(
      state,
      dispatch &&
        ((tr) => {
          transaction = tr;
          steps = tr.steps.map((s) => s.toJSON());
          after = state.apply(tr);
        }),
    );
    const [actual] = native("replay", {
      ...schemaConfig(state.schema),
      unchecked: true,
      initial: state.toJSON(),
      actions: [action],
    });
    compare(action.kind, actual.handled, handled);
    if (dispatch) {
      compare(action.kind, actual.steps, steps);
      compare(action.kind, actual.state, after.toJSON());
      if (transaction) dispatch(transaction);
    }
    return handled;
  }
  function runCommand(name, params, cmd, args, joinTypes) {
    let action;
    switch (name) {
      case "autoJoin": {
        if (!Array.isArray(params[1])) missing("autoJoin predicate");
        const inner = commands.get(params[0]) ?? { op: operations.get(params[0]), params: [] };
        return runCommand(inner.op, inner.params, cmd, args, params[1]);
      }
      case "joinBackward":
        action = { kind: "join" };
        break;
      case "joinForward":
      case "joinTextblockBackward":
      case "joinTextblockForward":
      case "lift":
      case "joinUp":
      case "joinDown":
      case "selectParentNode":
      case "selectNodeBackward":
      case "selectNodeForward":
      case "selectTextblockStart":
      case "selectTextblockEnd":
        action = { kind: name };
        break;
      case "splitBlock":
        action = { kind: "split" };
        break;
      case "liftEmptyBlock":
      case "createParagraphNear":
      case "splitBlockKeepMarks":
        action = { kind: name };
        break;
      case "splitBlockAs": {
        const { $from } = args[0].selection;
        const node = params[0](
          $from.parent,
          $from.parentOffset === $from.parent.content.size,
          $from,
        );
        action = { kind: name, name: node?.type.name, attrs: node?.attrs };
        break;
      }
      case "wrapIn":
        action = { kind: "wrap", name: params[0].name, attrs: params[1] };
        break;
      case "wrapInList":
        if (!["bullet_list", "ordered_list"].includes(params[0].name) || params[1])
          missing("list type/attributes");
        action = { kind: params[0].name === "bullet_list" ? "list" : "orderedList" };
        break;
      case "sinkListItem":
      case "liftListItem":
      case "splitListItem":
        action = {
          kind: name === "splitListItem" ? "splitItem" : name,
          itemTypes: [].concat(params[0]).map((type) => type.name),
          attrs: params[1],
        };
        break;
      case "setBlockType":
        if (typeof params[1] === "function") missing("setBlockType attribute callback");
        action = { kind: name, name: params[0].name, attrs: params[1] };
        break;
      case "toggleMark":
        action = {
          kind: "mark",
          name: params[0].name,
          text: params[1]?.href ?? "",
          options: {
            require_all: params[2]?.removeWhenPresent === false,
            skip_atoms: params[2]?.enterInlineAtoms === false,
            includeWhitespace: !!params[2]?.includeWhitespace,
          },
        };
        break;
      case "deleteSelection":
        if (args[0].selection.empty) missing("deleteSelection command applicability");
        action = { kind: "paste", slice: {} };
        break;
      default:
        missing(name);
    }
    return checkCommand(cmd, { ...action, joinTypes }, ...args);
  }
  function asMap(map) {
    const ranges = [];
    map.forEach((from, to, start, end) =>
      ranges.push({ start: from, old_size: to - from, new_size: end - start }),
    );
    return { ranges };
  }
  function asMapping(m) {
    const maps = m instanceof transform.Mapping ? m.maps.map(asMap) : [asMap(m)];
    const mirrors = [];
    for (let i = 0; i < (m.mirror?.length ?? 0); i += 2) mirrors.push(m.mirror.slice(i, i + 2));
    return { maps, mirrors, from: m.from ?? 0, to: m.to ?? maps.length };
  }
  function checkStep(op, step, doc) {
    if (
      ![
        "replace",
        "replaceAround",
        "addMark",
        "removeMark",
        "markSet",
        "attr",
        "docAttr",
        "addNodeMark",
        "removeNodeMark",
      ].includes(step.toJSON().stepType)
    )
      missing(op + " " + step.toJSON().stepType);
    const actual = probe(op, { ...schemaConfig(doc.type.schema), step, doc });
    if (op === "apply") {
      const result = step.apply(doc);
      compare("Step.apply", actual, result.doc?.toJSON() ?? null);
      return result;
    }
    const result = step.invert(doc);
    compare("Step.invert", actual, result.toJSON());
    return result;
  }
  function handle(op, self, args, original) {
    if (pkg === "history") return historyCall(op, self, args, original);
    if (
      op === "ContentMatch.parse" ||
      (matches.has(self) && ["ContentMatch.matchType", "ContentMatch.matchFragment"].includes(op))
    ) {
      let input;
      if (op === "ContentMatch.parse") {
        input = { expr: args[0], types: schemaRules(args[1]), before: [] };
      } else {
        const prev = matches.get(self);
        const names =
          op === "ContentMatch.matchType"
            ? [args[0].name]
            : args[0].content.slice(args[1] ?? 0, args[2]).map((node) => node.type.name);
        input = { ...prev, before: [...prev.before, ...names] };
      }
      const actual = probe("contentMatch", input),
        result = original();
      compare(op, actual, result ? result.validEnd : null);
      if (result) matches.set(result, input);
      return result;
    }
    if (op === "ContentMatch.fillBefore" && matches.has(self)) {
      const input = matches.get(self);
      const actual = probe("contentFill", {
        ...input,
        toEnd: args[1] ?? false,
        after: args[0].content.slice(args[2] ?? 0).map((node) => node.type.name),
      });
      if (actual === "nested filler") missing("nested default node generation");
      const result = original();
      compare(op, actual, result ? (result.toJSON() ?? []) : null);
      if (!result) return null;
      const filled = model.Fragment.fromJSON(builders.schema, actual);
      actualValues.add(filled);
      return filled;
    }
    if (pkg === "commands" || pkg === "schema-list") {
      if (op === "addListNodes") return original(); // schema setup; the wrapping command itself is compared below
      if (args[0] instanceof stateAPI.EditorState) return runCommand(op, [], exports[op], args);
      const result = original();
      if (typeof result !== "function") missing(op);
      commands.set(result, { op, params: args });
      return result;
    }
    if (op === "Node.slice") {
      documentInput(self);
      const [from, to = self.content.size, includeParents = false] = args;
      const actual = native("replay", { doc: self, from, to, includeParents }, "--slice");
      const result = original();
      compare(
        op,
        {
          content: actual.content ?? [],
          openStart: actual.openStart ?? 0,
          openEnd: actual.openEnd ?? 0,
        },
        {
          content: result.content.toJSON() ?? [],
          openStart: result.openStart,
          openEnd: result.openEnd,
        },
      );
      const nativeSlice = model.Slice.fromJSON(self.type.schema, actual);
      actualValues.add(nativeSlice);
      actualValues.add(nativeSlice.content);
      return nativeSlice;
    }
    if (op === "Fragment.findDiffStart" || op === "Fragment.findDiffEnd") {
      const end = op === "Fragment.findDiffEnd",
        other = args[0];
      for (const n of [...self.content, ...other.content]) documentInput(n);
      const actual = probe(end ? "diffEnd" : "diffStart", {
        content: self,
        otherContent: other,
        from: args[1] ?? (end ? self.size : 0),
        to: args[2] ?? (end ? other.size : 0),
      });
      compare(op, actual, original());
      return actual;
    }
    if (op === "Node.replace") {
      documentInput(self);
      const [from, to, slice] = args;
      const actual = probe("replaceNode", { doc: self, from, to, slice: slice.toJSON() ?? {} });
      let result;
      try {
        result = original();
      } catch (err) {
        if (typeof actual !== "string") difference(op + ": Odin accepted a rejected replacement");
        checks++;
        throw new model.ReplaceError(actual);
      }
      compare(op, actual, result.toJSON());
      return result;
    }
    if (op === "Node.toJSON" || op === "Schema.nodeFromJSON") {
      const node = op === "Node.toJSON" ? self : original();
      documentInput(node);
      const result = probe("nodeJSON", { doc: node.toJSON() });
      compare(op, result, node.toJSON());
      return op === "Node.toJSON" ? result : self.nodeFromJSON(result);
    }
    if (op === "Node.textContent" || op === "Node.textBetween" || op === "Node.toString") {
      const debug = op === "Node.toString",
        rendered = {};
      function render(n, pos) {
        if (debug && n.type.spec.toDebugString) rendered[pos] = n.type.spec.toDebugString(n);
        if (!debug && n.isLeaf && !n.isText) {
          const fn = args[3] || n.type.spec.leafText;
          if (fn) rendered[pos] = typeof fn === "function" ? fn(n) : fn;
        }
      }
      render(self, -1);
      self.descendants(render);
      const actual = probe(debug ? "debug" : "textBetween", {
        ...schemaConfig(self.type.schema),
        doc: self,
        from: args[0] ?? 0,
        to: args[1] ?? (self.isText ? self.nodeSize : self.content.size),
        name: args[2] ?? "",
        rendered,
      });
      compare(op, actual, original());
      return actual;
    }
    if (op === "Node.cut" || op === "Node.copy" || op === "Node.nodeAt") {
      const [arg, to = self.isText ? self.nodeSize : self.content.size] = args;
      const actual = probe(op.slice(5), {
        ...schemaConfig(self.type.schema),
        doc: self,
        from: typeof arg === "number" ? arg : 0,
        to,
        content: op === "Node.copy" ? (arg?.toJSON() ?? []) : [],
      });
      const result = original();
      compare(op, actual, result?.toJSON() ?? null);
      return result;
    }
    if (op === "Node.nodesBetween") {
      const [from, to, fn, start = 0] = args;
      const actual = probe("nodesBetween", {
        ...schemaConfig(self.type.schema),
        doc: self,
        from,
        to,
      });
      const expected = [];
      self.nodesBetween(from, to, (n, pos, _p, index) => {
        expected.push({ node: n, pos, index });
      });
      compare(op, actual, expected);
      let skipUntil = -1;
      for (const { pos, index } of actual) {
        if (pos < skipUntil) continue;
        const node = self.nodeAt(pos),
          parent = self.resolve(pos).parent;
        if (fn(node, pos + start, parent, index) === false) skipUntil = pos + node.nodeSize;
      }
      return;
    }
    if (
      (op === "Fragment.from" || op === "Fragment.fromArray") &&
      current.name.startsWith("Node / from /")
    ) {
      const v = args[0],
        nodes = v instanceof model.Fragment ? v.content : Array.isArray(v) ? v : v ? [v] : [];
      const actual = probe("fragment", { content: nodes });
      compare(op, actual, original().toJSON() ?? []);
      return model.Fragment.fromJSON(builders.schema, actual);
    }
    if (["Mark.sameSet", "Mark.eq", "Mark.isInSet"].includes(op)) {
      const marks = op === "Mark.eq" ? [self] : args[0];
      const otherMarks = op === "Mark.sameSet" ? args[1] : [op === "Mark.eq" ? args[0] : self];
      const schemas = new Set([...marks, ...otherMarks].map((m) => m.type.schema));
      if (schemas.size > 1) missing("mark equality across schema instances");
      const actual = probe(op === "Mark.isInSet" ? "hasMark" : "sameMarks", { marks, otherMarks });
      compare(op, actual, original());
      return actual;
    }
    if (op === "Mark.addToSet" || op === "Mark.removeFromSet") {
      const schema = self.type.schema;
      if (args[0].some((m) => m.type.schema !== schema))
        missing("mark sets across schema instances");
      const markRules = Object.values(schema.marks).map(({ name, spec }) => ({
        name,
        group: spec.group ?? "",
        excludes: spec.excludes ?? name,
      }));
      const actual = probe(op.slice(5), { marks: args[0], otherMarks: [self], markRules });
      compare(op, actual, original());
      return actual.map((m) => schema.markFromJSON(m));
    }
    if (op === "Node.resolve") {
      const result = original(),
        pos = args[0];
      const path = Array.from({ length: result.depth + 1 }, (_, i) => ({
        type: result.node(i).type.name,
        start: result.start(i),
        end: result.end(i),
        index: result.index(i),
      }));
      compare(op, probe("resolve", { ...schemaConfig(self.type.schema), doc: self, from: pos }), {
        pos,
        parentOffset: result.parentOffset,
        textOffset: result.textOffset,
        path,
      });
      return result;
    }
    if (op === "Node.eq") {
      const actual =
        self.type.schema === args[0].type.schema &&
        probe("diffStart", { content: [self], otherContent: [args[0]] }) === null;
      compare(op, actual, original());
      return actual;
    }
    if (op === "Node.isText") {
      const actual = probe("isText", { doc: self, ...schemaConfig(self.type.schema) });
      compare(op, actual, original());
      return actual;
    }
    if (op === "Node.check" || op === "NodeType.create" || op === "MarkType.create") {
      const err =
        op === "Node.check"
          ? probe("checkNode", { doc: self, ...schemaConfig(self.type.schema) })
          : probe("createAttrs", {
              ...schemaConfig(self.schema, true),
              name: self.name,
              attrs: args[0],
              toEnd: op === "MarkType.create",
            });
      let result;
      try {
        result = original();
      } catch (e) {
        if (!err || !e.message.startsWith(err))
          difference(`${op}: ${err || "accepted"}; expected ${e.message}`);
        checks++;
        throw new RangeError(err);
      }
      compare(op, err, "");
      return result;
    }
    if (op === "ResolvedPos.blockRange") {
      if (args[1]) missing("blockRange predicate");
      const result = original();
      const actual = probe("blockRange", {
        ...schemaConfig(self.doc.type.schema),
        doc: self.doc,
        from: self.pos,
        to: args[0]?.pos ?? self.pos,
      });
      compare(
        op,
        actual,
        result ? { start: result.start, end: result.end, depth: result.depth } : null,
      );
      return result;
    }
    if (op === "ResolvedPos.marks") {
      const result = original();
      compare(
        op,
        probe("marksAt", {
          ...schemaConfig(self.doc.type.schema),
          doc: self.doc,
          from: self.pos,
        }) ?? [],
        result,
      );
      return result;
    }
    if (op.startsWith("ResolvedPos.")) {
      const name = op.slice(12);
      if (
        [
          "node",
          "before",
          "after",
          "end",
          "start",
          "posAtIndex",
          "nodeBefore",
          "nodeAfter",
        ].includes(name)
      ) {
        const to = (name === "posAtIndex" ? args[1] : args[0]) ?? self.depth;
        const result = original();
        compare(
          op,
          probe("positionInfo", {
            ...schemaConfig(self.doc.type.schema),
            doc: self.doc,
            from: self.pos,
            to,
            name,
            assoc: args[0] ?? 0,
          }),
          result,
        );
        return result;
      }
    }
    if (self instanceof transform.Step) {
      if (op.endsWith(".toJSON")) {
        const expected = original(),
          result = probe("stepJSON", { step: expected });
        compare(op, result, expected);
        return result;
      }
      if (op.endsWith(".apply")) return checkStep("apply", self, args[0]);
      if (op.endsWith(".invert")) return checkStep("invert", self, args[0]);
      if (op.endsWith(".map")) {
        const actual = probe("mapStep", { step: self, mapping: asMapping(args[0]) });
        const result = original();
        compare(op, actual, result?.toJSON() ?? null);
        return result;
      }
      if (op.endsWith(".merge")) {
        const result = original();
        compare(op, probe("merge", { step: self, other: args[0] }), result);
        return result;
      }
    }
    if (op === "Step.fromJSON") {
      const result = probe("stepJSON", { step: args[1] });
      compare(op, result, original().toJSON());
      return transform.Step.fromJSON(args[0], result);
    }
    if (self instanceof transform.Mapping || self instanceof transform.StepMap) {
      if (["Mapping.maps", "Mapping.slice", "Mapping.setMirror"].includes(op)) return original();
      if (op === "Mapping.getMirror") {
        // Mirror pairs on a composite mapping were checked on append/invert.
        return original();
      }
      if (op === "StepMap.invert") {
        const result = original();
        compare(op, probe("invertMap", { maps: [asMap(self)] }), asMap(result));
        return result;
      }
      if (op === "Mapping.appendMapping" || op === "Mapping.invert") {
        const invert = op === "Mapping.invert";
        const actual = probe(invert ? "invertMapping" : "appendMapping", {
          mapping: asMapping(invert ? new transform.Mapping() : self),
          extra: asMapping(invert ? self : args[0]),
        });
        const result = original();
        compare(op, actual, asMapping(invert ? result : self));
        return result;
      }
      if (op.endsWith(".map") || op.endsWith(".mapResult")) {
        const [from, assoc = 1] = args,
          result = original();
        const actual = probe("mapResult", { mapping: asMapping(self), from, assoc });
        if (op.endsWith(".map")) compare(op, actual.pos, result);
        else {
          compare(op, actual, {
            pos: result.pos,
            deleted: result.deleted,
            deleted_before: result.deletedBefore,
            deleted_after: result.deletedAfter,
            deleted_across: result.deletedAcross,
          });
          mapResults.set(result, {
            deleted: actual.deleted,
            deletedBefore: actual.deleted_before,
            deletedAfter: actual.deleted_after,
            deletedAcross: actual.deleted_across,
          });
        }
        return result;
      }
    }
    if (op === "canSplit" || op === "Transform.split") {
      const [doc, pos, depth = 1, types] = op === "canSplit" ? args : [self.doc, ...args];
      if (op === "canSplit") {
        const schema = doc.type.schema;
        const actual = probe("canSplit", {
          doc,
          from: pos,
          to: depth,
          typesAfter: types?.map((t) => (t ? { type: t.type.name, attrs: t.attrs } : {})),
          types: schemaRules(schema.nodes),
          markNames: Object.keys(schema.marks),
        });
        compare(op, actual, original());
        return actual;
      }
      const actual = probe("split", {
        ...schemaConfig(doc.type.schema),
        doc,
        from: pos,
        to: depth,
        typesAfter: types?.map((t) => (t ? { type: t.type.name, attrs: t.attrs } : {})),
      });
      const start = self.steps.length;
      let result;
      try {
        result = original();
      } catch (err) {
        compare(op, actual, null);
        throw err;
      }
      compare(
        op,
        actual ? [actual] : [],
        self.steps.slice(start).map((s) => s.toJSON()),
      );
      return result;
    }
    if (op === "liftTarget" || op === "Transform.lift") {
      const range = args[0],
        doc = range.$from.doc,
        schema = doc.type.schema;
      const actual = probe(op === "liftTarget" ? op : "lift", {
        doc,
        from: range.start,
        to: range.end,
        types: schemaRules(schema.nodes),
        markNames: Object.keys(schema.marks),
      });
      if (op === "liftTarget") {
        compare(op, actual, original());
        return actual;
      }
      const start = self.steps.length,
        result = original();
      compare(
        op,
        actual ? [actual] : [],
        self.steps.slice(start).map((s) => s.toJSON()),
      );
      return result;
    }
    if (op === "dropPoint") {
      const [doc, from, slice] = args,
        schema = doc.type.schema;
      const actual = probe("dropPoint", {
        doc,
        from,
        slice: slice.toJSON() ?? {},
        types: schemaRules(schema.nodes),
        markNames: Object.keys(schema.marks),
      });
      compare(op, actual, original());
      return actual;
    }
    if (op === "findWrapping" || op === "Transform.wrap") {
      const [range, param, attrs, inner] = args;
      if (inner && inner !== range) missing("findWrapping with a separate inner range");
      const doc = range.$from.doc,
        schema = doc.type.schema;
      const input = {
        doc,
        from: range.start,
        to: range.end,
        types: schemaRules(schema.nodes),
        markNames: Object.keys(schema.marks),
      };
      if (op === "findWrapping") {
        const actual = probe("findWrapping", { ...input, name: param.name, attrs });
        const result = original();
        compare(
          op,
          actual,
          result?.map((w) =>
            w.attrs ? { type: w.type.name, attrs: w.attrs } : { type: w.type.name },
          ) ?? null,
        );
        return result;
      }
      const actual = probe("wrap", {
        ...input,
        content: param.map((w) => ({ type: w.type.name, attrs: w.attrs })),
      });
      const start = self.steps.length,
        result = original();
      compare(
        op,
        actual ? [actual] : [],
        self.steps.slice(start).map((s) => s.toJSON()),
      );
      return result;
    }
    if (pkg === "transform" && self instanceof transform.Transform) {
      const doc = self.doc,
        start = self.steps.length;
      const schema = doc.type.schema;
      const config = schemaConfig(schema);
      if (op === "Transform.step") {
        checkStep("apply", args[0], doc);
        return original();
      }
      let [from, to, payload] = args,
        mode = "fit";
      if (
        [
          "Transform.setNodeMarkup",
          "Transform.addNodeMark",
          "Transform.removeNodeMark",
          "Transform.setNodeAttribute",
          "Transform.setDocAttribute",
        ].includes(op)
      ) {
        const fields = { from };
        if (op === "Transform.setNodeMarkup")
          Object.assign(fields, { name: to?.name, attrs: payload, marks: args[3] });
        else if (op === "Transform.setNodeAttribute")
          Object.assign(fields, { name: to, step: { value: payload } });
        else if (op === "Transform.setDocAttribute")
          Object.assign(fields, { from: 0, name: from, step: { value: to } });
        else
          Object.assign(fields, {
            toEnd: to instanceof model.MarkType,
            step: { mark: to instanceof model.MarkType ? { type: to.name } : to },
          });
        const steps = probe(op.slice(10), { ...config, doc, ...fields }),
          result = original();
        compare(
          op,
          steps,
          self.steps.slice(start).map((s) => s.toJSON()),
        );
        let after = wire(doc);
        for (const step of steps) after = probe("apply", { ...config, doc: after, step });
        compare(op, after, self.doc);
        return result;
      }
      if (op === "Transform.changedRange") {
        const actual = probe("changedRange", {
          ...config,
          doc,
          maps: self.mapping.maps.map(asMap),
        });
        compare(op, actual, original());
        return actual;
      }
      if (op === "Transform.maybeStep") {
        const actual = probe("apply", { ...config, doc, step: args[0] });
        const result = original();
        compare(op, actual, result.doc ?? null);
        return result;
      }
      if (op === "Transform.setBlockType" || op === "Transform.join") {
        let attrs = args[3],
          blockAttrs;
        if (typeof attrs === "function") {
          blockAttrs = {};
          doc.nodesBetween(from, to ?? from, (n, pos) => {
            if (n.isTextblock) blockAttrs[pos] = attrs(n);
          });
          attrs = undefined;
        }
        const actual = probe(op.slice(10), {
          ...config,
          doc,
          from,
          to: to ?? (op === "Transform.join" ? 1 : from),
          name: payload?.name,
          attrs,
          blockAttrs,
        });
        const result = original();
        compare(
          op,
          actual,
          self.steps.slice(start).map((s) => s.toJSON()),
        );
        return result;
      }
      if (op === "Transform.addMark" || op === "Transform.removeMark") {
        const byType = payload instanceof model.MarkType;
        const steps = probe(op.slice(10), {
          ...config,
          doc,
          from,
          to,
          toEnd: byType,
          step: { mark: byType ? { type: payload.name } : (payload ?? {}) },
        });
        const result = original();
        compare(
          op,
          steps,
          self.steps.slice(start).map((s) => s.toJSON()),
        );
        let after = wire(doc);
        for (const step of steps) after = probe("apply", { ...config, doc: after, step });
        compare(op, after, self.doc.toJSON());
        return result;
      }
      switch (op) {
        case "Transform.insert":
          payload = to;
          to = from;
          break;
        case "Transform.delete":
        case "Transform.replaceWith":
        case "Transform.replace":
          break;
        case "Transform.deleteRange":
        case "Transform.replaceRange":
          mode = "range";
          break;
        case "Transform.replaceRangeWith":
          mode = "replaceRangeWith";
          break;
        default:
          missing(op);
      }
      const slice =
        payload instanceof model.Slice
          ? payload
          : new model.Slice(model.Fragment.from(payload), 0, 0);
      const step = probe(mode, {
        ...config,
        doc,
        from,
        to: to ?? from,
        slice: slice.toJSON() ?? {},
        content: mode === "replaceRangeWith" ? [payload] : [],
      });
      const result = original();
      compare(
        op,
        step ? [step] : [],
        self.steps.slice(start).map((s) => s.toJSON()),
      );
      if (step) compare(op, probe("apply", { ...config, doc, step }), self.doc.toJSON());
      return result;
    }
    if (op === "EditorState.create" || op === "EditorState.fromJSON") {
      const config = args[0],
        result = original();
      documentInput(result.doc);
      let initial = args[1];
      if (!initial) {
        initial = {
          doc: config.doc?.toJSON(),
          selection: config.selection?.toJSON(),
          storedMarks: config.storedMarks,
        };
      }
      const actual = probe("createState", { state: initial });
      compare(op, actual, result.toJSON());
      if (config.plugins?.length) {
        const plugins = fixturePlugins(config.plugins),
          fieldNames = pluginNames(args[2]);
        const fieldValues = Object.fromEntries(
          Object.keys(fieldNames)
            .filter((n) => initial[n] !== undefined)
            .map((n) => [n, initial[n]]),
        );
        const obs = probe("plugins", { state: actual, plugins, fieldNames, fieldValues });
        savePluginState(result, plugins, obs);
      }
      return result;
    }
    if (op === "PluginKey.get" || op === "PluginKey.getState" || op === "Plugin.getState") {
      const obs = probe("plugins", pluginStates.get(args[0])),
        result = original();
      if (op === "PluginKey.get")
        compare(op, obs.keys.find((k) => k === self.key) ?? null, result?.key ?? null);
      else compare(op, obs.fields[self.key] ?? null, result ?? null);
      return result;
    }
    if (pluginStates.has(self)) {
      const previous = pluginStates.get(self);
      if (op === "EditorState.plugins") {
        const result = original();
        compare(
          op,
          probe("plugins", previous).keys,
          result.map((p) => p.key),
        );
        return result;
      }
      if (op === "EditorState.reconfigure") {
        const nextPlugins = fixturePlugins(args[0].plugins);
        const obs = probe("plugins", { ...previous, reconfigure: true, nextPlugins });
        const state = original();
        savePluginState(state, nextPlugins, obs);
        return state;
      }
      if (op === "EditorState.toJSON") {
        const obs = probe("plugins", { ...previous, outputNames: pluginNames(args[0]) });
        const json = { ...obs.state, ...obs.serialized };
        compare(op, json, original());
        return json;
      }
      if (op === "EditorState.apply" || op === "EditorState.applyTransaction") {
        const tr = args[0],
          record = transactions.get(tr);
        if (!record) missing("unobserved plugin transaction");
        const edits = [
          { steps: tr.steps, snapshot: record.after ?? record.initial, meta: record.meta },
        ];
        const obs = probe("plugins", { ...previous, edits });
        const applied = upstreamOnly(() => self.applyTransaction(tr));
        compare(op, obs.count, applied.transactions.length);
        savePluginState(applied.state, previous.plugins, obs);
        for (const extra of applied.transactions.slice(1))
          appendedRoots.set(extra, obs.root ? tr : null);
        return op === "EditorState.apply" ? applied.state : applied;
      }
    }
    if (
      op === "Transaction.getMeta" &&
      args[0] === "appendedTransaction" &&
      appendedRoots.has(self)
    ) {
      const result = original();
      compare(op, appendedRoots.get(self) === result, true);
      return result;
    }
    if (op === "Selection.atStart") {
      documentInput(args[0]);
      const actual = probe("createState", { state: { doc: args[0] } })?.selection ?? null;
      compare(op, actual, original().toJSON());
      return stateAPI.Selection.fromJSON(args[0], actual);
    }
    if (
      op === "NodeSelection.create" ||
      op === "TextSelection.create" ||
      op === "TextSelection.between"
    ) {
      const between = op === "TextSelection.between",
        node = op === "NodeSelection.create";
      const doc = between ? args[0].doc : args[0];
      documentInput(doc);
      const from = between ? args[0].pos : args[1],
        to = between ? args[1].pos : (args[2] ?? from);
      const actual = between
        ? probe("between", { doc, from, to, assoc: args[2] ?? 0 })
        : probe("createState", {
            state: {
              doc,
              selection: node
                ? { type: "node", anchor: from }
                : { type: "text", anchor: from, head: to },
            },
          })?.selection;
      compare(op, actual, original().toJSON());
      return stateAPI.Selection.fromJSON(doc, actual);
    }
    if (self instanceof stateAPI.Transaction && transactions.has(self)) {
      const record = transactions.get(self);
      let action;
      switch (op) {
        case "Transaction.setMeta":
          (record.meta ??= {})[args[0]] = args[1];
          return original();
        case "Transaction.setSelection": {
          const selection = args[0].toJSON();
          action = {
            ...selection,
            kind: { text: "select", node: "selectNode", all: "selectAll" }[selection.type],
          };
          break;
        }
        case "Transaction.insertText":
          action =
            args[1] == null
              ? { kind: "insert", text: args[0] }
              : { kind: "insertAt", text: args[0], anchor: args[1], head: args[2] ?? args[1] };
          break;
        case "Transaction.replaceSelectionWith":
          if (args[1] === false) missing("replaceSelectionWith without mark inheritance");
          action = { kind: "replaceWith", slice: { content: [args[0]] } };
          break;
        case "Transaction.deleteSelection":
          action = { kind: "paste", slice: {} };
          break;
        case "Transaction.replaceSelection":
          action = { kind: "paste", slice: args[0].toJSON() ?? {} };
          break;
        default:
          missing(op);
      }
      const start = self.steps.length;
      record.actions.push(action);
      const obs = native("replay", { initial: record.initial, actions: record.actions }).at(-1);
      const result = original();
      compare(op, obs.handled, true);
      compare(
        op,
        obs.steps,
        self.steps.slice(start).map((s) => s.toJSON()),
      );
      compare(op, obs.state.doc, self.doc.toJSON());
      compare(op, obs.state.selection, self.selection.toJSON());
      record.after = obs.state;
      return result;
    }
    if (op === "EditorState.apply" && transactions.has(args[0])) {
      const record = transactions.get(args[0]),
        result = original();
      compare(op, record.after ?? record.initial, result.toJSON());
      return result;
    }
    missing(op);
  }
  // These construct/inspect wire values. None of them alone can earn a pass.
  const containers = new Set([
    "Schema",
    "Fragment",
    "Slice",
    "Transform",
    "Mapping",
    "StepMap",
    "ReplaceStep",
    "ReplaceAroundStep",
    "AddMarkStep",
    "RemoveMarkStep",
    "Plugin",
    "PluginKey",
    "TextSelection",
    "NodeSelection",
    "AllSelection",
  ]);
  const fixtureMethods = new Set([
    "Schema.node",
    "Schema.text",
    "Schema.mark",
    "Fragment.from",
    "Fragment.fromArray",
    "Mapping.appendMap",
    "Node.child",
    "NodeType.createChecked",
    "NodeType.create",
    "MarkType.create",
  ]);
  function invoke(fn, self, args, construct = false) {
    const original = () =>
      construct ? Reflect.construct(fn, args) : Reflect.apply(fn, self, args);
    if (pkg === "state" && construct && (fn === stateAPI.Plugin || fn === stateAPI.PluginKey)) {
      const p = original();
      if (fn === stateAPI.Plugin) propsOwners.set(p.props, p);
      if (fn === stateAPI.PluginKey || !p.spec.key) {
        // null constructs a plugin with an empty spec; a name constructs a PluginKey.
        keyRequests.push(fn === stateAPI.Plugin ? null : (args[0] ?? "key"));
        allocatedKeys.push(p.key);
        if (current) {
          const keys = probe("pluginKeys", { keyRequests });
          compare(
            "generated key identity",
            keys.map((k) => k === keys.at(-1)),
            allocatedKeys.map((k) => k === p.key),
          );
        }
      }
      return p;
    }
    const command = commands.get(fn);
    if (current && command) return runCommand(command.op, command.params, fn, args);
    const op = operations.get(fn);
    if (!current || !op) {
      const result = original();
      if (op && ["commands", "schema-list"].includes(pkg) && typeof result === "function")
        commands.set(result, { op, params: args });
      return result;
    }
    if (construct && containers.has(op)) return original();
    if (op === "Fragment.fromArray" && current.name.includes(" / toString / ")) {
      const fragment = original(),
        schema = args[0][0].type.schema,
        rendered = {};
      fragment.nodesBetween(0, fragment.size, (node, pos) => {
        if (node.type.spec.toDebugString) rendered[pos] = node.type.spec.toDebugString(node);
      });
      return new Proxy(fragment, {
        get(target, key) {
          if (key !== "toString") return target[key];
          return () => {
            const actual = probe("fragmentDebug", {
              ...schemaConfig(schema),
              doc: { type: "doc", content: fragment },
              rendered,
            });
            compare("Fragment.toString", actual, fragment.toString());
            return actual;
          };
        },
      });
    }
    if (
      fixtureMethods.has(op) &&
      !current.name.includes(" / create / ") &&
      !(op === "NodeType.create" && current.name.includes("wrong attribute types")) &&
      !(op === "Fragment.from" && current.name.startsWith("Node / from /"))
    )
      return original();
    // Slice.toString in the includeParents test is its assertion formatter.
    if (actualValues.has(self) && ["Slice.toString", "Fragment.eq"].includes(op)) return original();
    if (op === "Fragment.append" && current.name.startsWith("ContentMatch / fillBefore /"))
      return original();
    return handle(op, self, args, original);
  }
  const api = {
    fn:
      (fn) =>
      (...args) =>
        invoke(fn, undefined, args),
    method: (self, key) => {
      const fn = self[key];
      if (current && propsOwners.has(self) && key === "testProp") {
        return (...args) => {
          const owner = propsOwners.get(self),
            result = fn(...args);
          compare(
            key,
            probe("pluginProp", { plugins: fixturePlugins([owner]), name: key }),
            result === owner,
          );
          return result;
        };
      }
      if (
        current &&
        pkg === "model" &&
        self instanceof model.Node &&
        !operations.has(fn) &&
        typeof model.Node.prototype[key] === "function"
      )
        operations.set(fn, "Node." + key);
      return (...args) => invoke(fn, self, args);
    },
    construct: (fn, args) => invoke(fn, null, args, true),
    get: (self, key) => {
      if (current && mapResults.has(self) && key in mapResults.get(self))
        return mapResults.get(self)[key];
      if (current && pkg === "model" && self instanceof model.Node && key === "textContent") {
        return handle("Node.textContent", self, [], () => self.textContent);
      }
      if (current && pkg === "state" && self instanceof stateAPI.EditorState && key === "tr") {
        const tr = self.tr;
        transactions.set(tr, { initial: self.toJSON(), actions: [] });
        return tr;
      }
      if (current && self != null && typeof self === "object" && types.has(self.constructor)) {
        const getter = Object.getOwnPropertyDescriptor(self.constructor.prototype, key)?.get;
        if (getter && operations.has(getter)) {
          // A size/depth used to address a fixture is data, not an assertion
          // about a separately implemented command.
          if (
            ["size", "nodeSize", "depth", "before", "doc", "content", "tr", "selection"].includes(
              key,
            )
          )
            return self[key];
          return invoke(getter, self, []);
        }
      }
      return self[key];
    },
    run(test, translation) {
      current = test;
      checks = 0;
      fault = null;
      try {
        if (translation) translation({ native, compare });
        else test.body();
        if (!fault && !checks) missing("no Odin observation: " + test.name);
      } catch (err) {
        if (err !== fault) throw err;
      } finally {
        current = null;
      }
      return {
        status: fault instanceof Missing ? "unsupported" : fault ? "failing" : "verified",
        detail: fault?.message ?? "",
        checks,
      };
    },
  };
  return api;
}
