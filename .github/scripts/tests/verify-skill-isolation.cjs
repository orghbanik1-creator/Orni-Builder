const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { test } = require("node:test");

// Execute the actual github-script body, without checking out or running PR code.
const workflow = fs.readFileSync(
  path.join(__dirname, "../../workflows/verify-skill-isolation.yml"), "utf8",
);
const match = workflow.match(/^([ \\t]*)script: \\|\\n([\\s\\S]*)$/m);
assert.ok(match, "workflow must contain an inline github-script body");
const script = match[2].split("\\n")
  .map((line) => line.slice(match[1].length + 4)).join("\\n");
const run = new (Object.getPrototypeOf(async function () {}).constructor)(
  "github", "context", "core", script,
);
const verify = ".agents/skills/verify-openhands/SKILL.md";
const file = (filename, extra = {}) => ({ filename, status: "modified", ...extra });

function makeTrees(files) {
  const base = [];
  const head = [];
  for (const item of files) {
    const name = item.filename;
    const status = item.status ?? "modified";
    if (status === "added") {
      head.push({ path: name, type: "blob", sha: `head:${name}` });
    } else if (status === "removed") {
      base.push({ path: name, type: "blob", sha: `base:${name}` });
    } else if (status === "renamed") {
      base.push({ path: item.previous_filename, type: "blob", sha: `base:${item.previous_filename}` });
      head.push({ path: name, type: "blob", sha: `head:${name}` });
    } else {
      base.push({ path: name, type: "blob", sha: `base:${name}` });
      head.push({ path: name, type: "blob", sha: `head:${name}` });
    }
  }
  return { base, head };
}

async function check(files, options = {}) {
  const errors = [];
  let reads = 0;
  const pr = {
    head: { sha: "head" }, base: { sha: "base" },
    changed_files: options.count ?? files.length,
  };
  const getPull = async () => ({
    data: ++reads === 2 && options.after ? options.after : pr,
  });
  const trees = makeTrees(files);
  const github = {
    rest: {
      pulls: { get: getPull },
      repos: {
        getCommit: async ({ ref }) => ({
          data: { commit: { tree: { sha: ref === "base" ? "base-tree" : "head-tree" } } },
        }),
      },
      git: {
        getTree: async ({ tree_sha, recursive }) => {
          assert.equal(recursive, "1");
          if (options.apiError) throw new Error("GitHub unavailable");
          return {
            data: {
              truncated: options.truncated === tree_sha,
              tree: tree_sha === "base-tree" ? trees.base : trees.head,
            },
          };
        },
      },
    },
  };
  await run(github, { repo: { owner: "org", repo: "repo" }, issue: { number: 42 } }, {
    info: () => {}, setFailed: (message) => errors.push(message),
  });
  return errors;
}

for (const [name, files, allowed] of [
  ["product-only", [file("src/app.py"), file("README.md")], true],
  ["AGENTS-only", [file("AGENTS.md"), file("nested/AGENTS.md")], true],
  ["skill-only additions and deletions", [file(verify, { status: "added" }),
    file(".agents/skills/verify-sdk/map.md", { status: "removed" })], true],
  ["skill plus AGENTS", [file(verify), file("nested/AGENTS.md")], true],
  ["mixed product and skill", [file(verify), file("src/app.py")], false],
  ["mixed other skill", [file(verify), file(".agents/skills/review/SKILL.md")], false],
  ["skill plus .pr evidence", [file(verify), file(".pr/map-maintenance/report.md")], true],
  ["nested .pr is not exempt", [file(verify), file("src/.pr/notes.md")], false],
  ["product plus .pr evidence", [file("src/app.py"), file(".pr/18160/proof.json")], true],
  ["README is not exempt", [file(verify), file("README.md")], false],
  ["lowercase agents is not exempt", [file(verify), file("agents.md")], false],
  ["verify prefix without dash is ordinary product", [file(".agents/skills/verify/SKILL.md"), file("src/app.py")], true],
  ["AGENTS suffix is not exempt", [file(verify), file("nested/NOT_AGENTS.md")], false],
  ["nested lookalike is ordinary product", [file("docs/.agents/skills/verify-x/a")], true],
  ["rename out of skill", [file("docs/map.md", { status: "renamed", previous_filename: verify })], false],
  ["rename into skill", [file(verify, { status: "renamed", previous_filename: "src/app.py" })], false],
  ["rename inside skills", [file(verify, { status: "renamed", previous_filename:
    ".agents/skills/verify-automation/SKILL.md" })], true],
  ["AGENTS renamed to product with skill", [file(verify), file("src/app.py", {
    status: "renamed", previous_filename: "AGENTS.md" })], false],
  ["AGENTS rename inside skill", [file(verify, { status: "renamed", previous_filename: "AGENTS.md" })], true],
]) {
  test(name, async () => assert.equal((await check(files)).length === 0, allowed));
}

test("large PRs are fully checked through Git trees, beyond the 3,000-file REST cap", async () => {
  const files = Array.from({ length: 3001 }, (_, i) => file(`src/${i}.py`));
  files.push(file(verify));
  assert.equal((await check(files, { count: 3002 })).length, 1);
});

test("truncated Git trees fail closed", async () => {
  assert.match((await check([file(verify)], { truncated: "head-tree" }))[0], /truncated/i);
});

test("GitHub API failures fail closed", async () => {
  assert.match((await check([], { apiError: true }))[0], /unavailable/i);
});

test("PR changes during tree comparison fail closed", async () => {
  assert.match((await check([file(verify)], { after: {
    head: { sha: "new-head" }, base: { sha: "base" }, changed_files: 1,
  } }))[0], /changed/i);
});

test("base changes during tree comparison fail closed", async () => {
  assert.match((await check([file(verify)], { after: {
    head: { sha: "head" }, base: { sha: "new-base" }, changed_files: 1,
  } }))[0], /changed/i);
});

test("file count changes during tree comparison fail closed", async () => {
  assert.match((await check([file(verify)], { after: {
    head: { sha: "head" }, base: { sha: "base" }, changed_files: 2,
  } }))[0], /changed/i);
});

test("a mixed PR's failure says how to split it and lists both sides", async () => {
  const [message] = await check([file(verify), file("src/app.py")]);
  assert.match(message, /split this PR/);
  assert.match(message, new RegExp(`- ${verify.replaceAll(".", "\\\\.")}`));
  assert.match(message, /- src\\/app\\.py/);
});
