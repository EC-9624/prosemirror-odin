import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { backendFor } from "./odin-backend.mjs";
import { upstream, require, revisions, root, versions, verifySources } from "./upstream.mjs";
import { stepContracts } from "./step-contracts.mjs";

// Exact translations for the stored-mark wire round trip and step-fit assertions.
// The enclosing JS test still runs in the reference pass.
const {doc,p,blockquote} = require("prosemirror-test-builder");
const cursor = pos => ({type:"text",anchor:pos,head:pos});
function replaceAround(openEnd) {
  return ({native,compare})=>{
    const initial = openEnd ? {doc:doc(blockquote(p("x"))),selection:cursor(2)} : {doc:doc(p("a")),selection:cursor(1)};
    const step = {stepType:"replaceAround",from:openEnd?0:1,to:openEnd?1:2,gapFrom:1,gapTo:openEnd?1:2,
      insert:1,structure:true,slice:{content:[{type:"blockquote"}],openEnd}};
    const [obs] = native("replay",{initial,actions:[{kind:"replay",step}]});
    compare("fit in gap",obs.handled,Boolean(openEnd));
    compare("result",obs.state.doc,initial.doc);
  };
}
const translations = new Map([
  ["State / supports specifying and persisting storedMarks",({native,compare})=>{
    const initial = {doc:doc(p("ok")),selection:cursor(1),storedMarks:[{type:"em"}]};
    compare("stored mark round trip",native("probe",{op:"createState",state:initial}),initial);
  }],
  ["ReplaceAroundStep / verifies that the inserted content fits",replaceAround(0)],
  ["ReplaceAroundStep / considers slice openness when verifying content fit",replaceAround(1)]
]);

function seeded(seed, body) {
  const original = Math.random,
    now = Date.now;
  let clock = 1000000;
  Math.random = () => (seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 0x100000000;
  Date.now = () => ++clock;
  try {
    return body();
  } finally {
    Math.random = original;
    Date.now = now;
  }
}
const flags = process.argv.slice(2);
const headless = flags.includes("--headless");
const isDOM = (test) => test.pkg === "model" && test.file === "test/test-dom.ts";
if (flags.includes("--verify-sources")) {
  const files = Object.keys(revisions).reduce((n, pkg) => n + verifySources(pkg), 0);
  console.log(`PASS provenance: ${files} vendored test and helper files match pinned Git objects`);
}
const pattern = flags.includes("--case") ? flags[flags.indexOf("--case") + 1] : undefined;
if (flags.includes("--case") && (!pattern || pattern.startsWith("--")))
  throw Error("--case needs a name substring");
if ((pattern || headless) && flags.includes("--update"))
  throw Error("Cannot update the baseline with a filtered run");
const temp = mkdtempSync(path.join(tmpdir(), "pm-coverage-"));
const results = [];
try {
  for (const pkg of Object.keys(revisions)) {
    const steps = stepContracts(path.join(temp, "steps.jsonl"));
    const backend = backendFor(pkg, path.join(temp, "request.json"));
    const reference = upstream(pkg);
    const candidate = upstream(pkg, backend);
    const id = (t) => `${t.pkg}/${t.file}: ${t.name}`;
    assert.deepEqual(
      candidate.map(id),
      reference.map(id),
      "Backends must register identical cases",
    );
    for (const [i, test] of reference.entries()) {
      if (headless && isDOM(test)) continue;
      if (pattern && !id(test).includes(pattern)) continue;
      try {
        const stepRecord = seeded(i + 1, () => steps.reference(test));
        const result = seeded(i + 1, () => backend.run(candidate[i], translations.get(test.name)));
        results.push({ ...test, ...result, stepRecord });
      } catch (err) {
        throw Error(id(test), { cause: err });
      }
    }
    steps.verify();
  }
} finally {
  rmSync(temp, { recursive: true });
}
assert.ok(results.length, "No tests matched");
for (const result of results) {
  if (result.stepRecord.differences && result.status === "verified") result.status = "failing";
  if (pattern || flags.includes("--list")) {
    console.log(
      `${result.status}: ${result.pkg}/${result.file}: ${result.name}${result.detail ? "\n  " + result.detail : ""}`,
    );
    if (result.stepRecord.firstDifference)
      console.log(`Step mismatch:\n${result.stepRecord.firstDifference}`);
  }
}
const stepSummary = results.reduce(
  (s, { stepRecord: t }) => ({
    checks: s.checks + t.checks,
    differences: s.differences + t.differences,
    cases: s.cases + Number(t.checks > 0),
  }),
  { checks: 0, differences: 0, cases: 0 },
);
const statuses = ["verified", "failing", "unsupported"];
function row(name, tests) {
  const counts = statuses.map((status) => tests.filter((test) => test.status === status).length);
  return `| ${name} | ${tests.length} | ${counts.join(" | ")} |`;
}

function inventoryEntry(test) {
  let entry = `- ${test.status}: \`${test.pkg}/${test.file}\` — ${test.name}`;
  if (test.status === "unsupported") entry += ` (\`${test.detail}\`)`;
  const { checks, differences } = test.stepRecord;
  if (checks) entry += ` [step replay: ${checks - differences}/${checks}]`;
  return entry;
}

const report = [
  "# Upstream behavioral harness",
  "",
  "Every test and relative test helper from the six pinned packages is in `conformance/upstream-tests/`. Each row counts runtime-registered cases, including generated names. Every case runs its original reference body and enters the Odin harness. **Verified** requires an independent Odin comparison; **failing** means a comparison differed; **unsupported** means the native path could not exercise the entire test (missing API, schema, or harness binding). JS fixture construction alone cannot pass a test. The 103 DOM cases run against JSDOM in the reference pass; they are outside the headless library scope.",
  "",
  "| Package | Cases | Verified | Failing | Unsupported |",
  "| --- | ---: | ---: | ---: | ---: |",
  ...Object.keys(revisions).map((pkg) =>
    row(
      `${pkg} ${versions["prosemirror-" + pkg]}`,
      results.filter((c) => c.pkg === pkg),
    ),
  ),
  row("**Total**", results),
  row(
    "Headless (excluding model/test/test-dom.ts)",
    results.filter((t) => !isDOM(t)),
  ),
  "",
  `Separately, ${stepSummary.checks} distinct (case, step input) observations across ${stepSummary.cases} tests were independently replayed in Odin; ${stepSummary.differences} differed. This checks application, inverse and map ranges even when Odin lacks the higher-level API. Replaying a supplied step does not verify its generation.`,
  "",
  "`make conformance-headless` requires every headless case to be verified. `make coverage` checks every individual status against this baseline, including the DOM cases. `make conformance` additionally requires the DOM cases to pass. Run `node conformance/coverage.mjs --case 'name substring'` for the observed difference or first missing operation and `--list` for all outcomes. Pass `--verify-sources` to compare the vendored files with their exact Git objects. Use `--update` only after reviewing a changed result.",
  "",
  "## Case inventory",
  "",
  ...results.map(inventoryEntry),
  "",
].join("\n");
if (!pattern && !headless) {
  const target = path.join(root, "COVERAGE.md");
  if (flags.includes("--update")) writeFileSync(target, report);
  else
    assert.equal(
      report,
      readFileSync(target, "utf8"),
      "Per-case coverage changed; inspect before updating COVERAGE.md",
    );
}
console.log(`PASS upstream reference: ${results.length} cases`);
console.log(row("Odin", results));
console.log(
  `Native step contracts: ${stepSummary.checks} across ${stepSummary.cases} cases, ${stepSummary.differences} differences`,
);
if (flags.includes("--strict") && results.some((t) => t.status !== "verified"))
  process.exitCode = 1;
