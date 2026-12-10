import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import ts from "typescript";

export const require = createRequire(import.meta.url);
export const root = path.resolve(import.meta.dirname, "..");
export const versions = require("./package.json").dependencies;
export const revisions = {
  commands: "59fee8d89be2d033b28c2bac68e6736e2989bf9d",
  history: "4042c6ce7be9fac86c850760cbbbf2651fc79017",
  model: "819b9869b1a1257182c9bbdbf908b4e782ae98b7",
  "schema-list": "a47ac73607482c8d087ed512a2763d847b9625d7",
  state: "d6fdcd19c4f7f68206b0a8d49649860365672585",
  transform: "fe4882e9aca29ae9a9841cb747624cf12c4da719",
};

const suiteDir = (pkg) => path.join(import.meta.dirname, "upstream-tests", pkg);

export function verifySources(pkg, refresh = false) {
  const name = `prosemirror-${pkg}`,
    revision = revisions[pkg];
  const dir = path.join(root, "build", "upstream", name);
  if (!existsSync(dir)) {
    mkdirSync(path.dirname(dir), { recursive: true });
    execFileSync("git", [
      "clone",
      "--quiet",
      "--depth=1",
      "--branch",
      versions[name],
      `https://code.haverbeke.berlin/prosemirror/${name}.git`,
      dir,
    ]);
  }
  const git = (...args) =>
    execFileSync("git", ["-C", dir, ...args], { encoding: "utf8" }).trimEnd();
  assert.equal(git("rev-parse", `${versions[name]}^{commit}`), revision);
  const files = git("ls-tree", "-r", "--name-only", revision, "test")
    .split("\n")
    .filter((f) => f.endsWith(".ts"));
  for (const file of files) {
    const source = execFileSync("git", ["-C", dir, "show", `${revision}:${file}`]);
    const dest = path.join(suiteDir(pkg), file);
    if (refresh) {
      mkdirSync(path.dirname(dest), { recursive: true });
      writeFileSync(dest, source);
    }
    assert.ok(source.equals(readFileSync(dest)), `${pkg}/${file} differs from ${revision}`);
  }
  assert.deepEqual(listSources(pkg), files);
  return files.length;
}
function listSources(pkg) {
  return readdirSync(path.join(suiteDir(pkg), "test"))
    .filter((f) => f.endsWith(".ts"))
    .sort()
    .map((f) => "test/" + f);
}

// The same vendored program runs against each backend, including its relative
// helpers. Registration (not a text scan) includes parameterized test names.
export function upstream(pkg, backend) {
  const cache = new Map(),
    cases = [],
    groups = [];
  let assertions = 0;
  const ist = require("ist");
  function check(...args) {
    assertions++;
    return ist(...args);
  }
  check.throws = (...args) => {
    assertions++;
    return ist.throws(...args);
  };
  function evaluate(file) {
    if (cache.has(file)) return cache.get(file);
    const exports = {};
    cache.set(file, exports);
    const source = readFileSync(path.join(suiteDir(pkg), file), "utf8");
    const js = ts.transpileModule(source, {
      compilerOptions: {
        target: ts.ScriptTarget.ES2022,
        module: ts.ModuleKind.CommonJS,
        esModuleInterop: true,
      },
      transformers: backend ? { after: [instrumentCalls] } : undefined,
    }).outputText;
    const localRequire = (id) =>
      id.startsWith(".")
        ? evaluate(path.posix.join(path.posix.dirname(file), id.replace(/\.js$/, ".ts")))
        : id === "ist"
          ? check
          : require(id);
    function describe(title, body) {
      groups.push(title);
      try {
        body();
      } finally {
        groups.pop();
      }
    }
    function it(title, body) {
      assert.equal(typeof body, "function", `${file}: ${title}`);
      cases.push({
        pkg,
        file,
        name: [...groups, title].join(" / "),
        body() {
          const before = assertions;
          body();
          return assertions - before;
        },
      });
    }
    // The transform suite's optional EMIT_JSON exporter is unrelated to our
    // runner. Do not install its process-exit file writer.
    Function(
      "require",
      "exports",
      "describe",
      "it",
      "$pm",
      "process",
      js,
    )(localRequire, exports, describe, it, backend, undefined);
    return exports;
  }
  for (const file of listSources(pkg)) {
    if (/^test\/test-.*\.ts$/.test(file)) evaluate(file);
  }
  return cases;
}

// Intercept calls at the test/fixture boundary rather than patching library
// prototypes. Internal calls in the JS implementation never become Odin
// results. Binding the receiver before evaluating arguments preserves JS
// method evaluation order and also handles commands saved in local variables.
function instrumentCalls(context) {
  const f = context.factory;
  const hook = (name, args) =>
    f.createCallExpression(
      f.createPropertyAccessExpression(f.createIdentifier("$pm"), name),
      undefined,
      args,
    );
  function visit(node) {
    if (
      ts.isCallExpression(node) &&
      !node.questionDotToken &&
      node.expression.kind !== ts.SyntaxKind.SuperKeyword &&
      node.expression.kind !== ts.SyntaxKind.ImportKeyword
    ) {
      const callee = node.expression;
      const bound =
        ts.isPropertyAccessExpression(callee) && !callee.questionDotToken
          ? hook("method", [visit(callee.expression), f.createStringLiteral(callee.name.text)])
          : hook("fn", [visit(callee)]);
      return f.updateCallExpression(node, bound, undefined, node.arguments.map(visit));
    }
    if (ts.isNewExpression(node)) {
      return hook("construct", [
        visit(node.expression),
        f.createArrayLiteralExpression((node.arguments || []).map(visit)),
      ]);
    }
    if (
      ts.isPropertyAccessExpression(node) &&
      !node.questionDotToken &&
      node.parent &&
      !ts.isDeleteExpression(node.parent) &&
      !ts.isPostfixUnaryExpression(node.parent) &&
      !ts.isPrefixUnaryExpression(node.parent) &&
      !(
        ts.isBinaryExpression(node.parent) &&
        node.parent.left === node &&
        node.parent.operatorToken.kind >= ts.SyntaxKind.FirstAssignment &&
        node.parent.operatorToken.kind <= ts.SyntaxKind.LastAssignment
      )
    ) {
      return hook("get", [visit(node.expression), f.createStringLiteral(node.name.text)]);
    }
    return ts.visitEachChild(node, visit, context);
  }
  return (source) => ts.visitNode(source, visit);
}
