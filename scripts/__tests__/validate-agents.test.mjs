// @vitest-environment node
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, describe, expect, it } from "vitest";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, "../..");
const VALIDATE_SCRIPT = path.join(
  REPO_ROOT,
  "scripts/validation/validate-agents.sh"
);

const tempDirs = [];

function createTempAgentsDir(files) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "validate-agents-"));
  tempDirs.push(dir);
  for (const [name, content] of Object.entries(files)) {
    fs.writeFileSync(path.join(dir, name), content, "utf8");
  }
  return dir;
}

function runValidateWithFixtures(files) {
  const dir = createTempAgentsDir(files);
  return spawnSync("bash", [VALIDATE_SCRIPT], {
    cwd: REPO_ROOT,
    env: { ...process.env, AGENTS_DIR: dir },
    encoding: "utf8",
  });
}

const VALID_BODY = `
## Role

Responsible for testing agent definition validation cleanly.

## Owns

- Handles verification and quality checks across target files.

## Cannot Do

- Must not skip required frontmatter fields or boundaries.

${"Padding details to ensure minimum character threshold is met. ".repeat(8)}
`;

afterEach(() => {
  while (tempDirs.length > 0) {
    const dir = tempDirs.pop();
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

describe("scripts/validation/validate-agents.sh", () => {
  it("passes on all real repository agent definitions", () => {
    const res = spawnSync("bash", [VALIDATE_SCRIPT], {
      cwd: REPO_ROOT,
      encoding: "utf8",
    });
    expect(res.status, `stdout:\n${res.stdout}\nstderr:\n${res.stderr}`).toBe(0);
    expect(res.stdout).toContain("SUCCESS: All agent files valid");
  });

  it("fails when YAML frontmatter contains a bare unindented non-key line", () => {
    const res = runValidateWithFixtures({
      "bad-stray.md": `---\nname: bad-stray\nstray unindented text\ndescription: Valid description\n---\n${VALID_BODY}`,
    });
    expect(res.status).toBe(1);
    expect(res.stdout).toContain("bad-stray.md");
    expect(res.stdout).toContain("non-key line");
  });

  it("fails when YAML frontmatter is missing a non-empty description key", () => {
    const res = runValidateWithFixtures({
      "missing-desc.md": `---\nname: missing-desc\n---\n${VALID_BODY}`,
    });
    expect(res.status).toBe(1);
    expect(res.stdout).toContain("missing-desc.md");
    expect(res.stdout).toContain("description:");
  });

  it("fails when YAML frontmatter is missing the opening delimiter on line 1", () => {
    const res = runValidateWithFixtures({
      "missing-open.md": `name: missing-open\ndescription: Valid description\n---\n${VALID_BODY}`,
    });
    expect(res.status).toBe(1);
    expect(res.stdout).toContain("missing-open.md");
    expect(res.stdout).toContain(
      "Missing opening YAML frontmatter delimiter '---' on line 1"
    );
  });

  it("fails when YAML frontmatter is missing the closing delimiter", () => {
    const res = runValidateWithFixtures({
      "missing-close.md": `---\nname: missing-close\ndescription: Valid description\n${VALID_BODY}`,
    });
    expect(res.status).toBe(1);
    expect(res.stdout).toContain("missing-close.md");
    expect(res.stdout).toContain(
      "Missing closing YAML frontmatter delimiter '---'"
    );
  });

  it("fails when YAML frontmatter has empty double-quoted name", () => {
    const res = runValidateWithFixtures({
      "empty-name.md": `---\nname: ""\ndescription: Valid description\n---\n${VALID_BODY}`,
    });
    expect(res.status).toBe(1);
    expect(res.stdout).toContain("empty-name.md");
    expect(res.stdout).toContain("YAML frontmatter missing non-empty 'name:' key");
  });

  it("fails when YAML frontmatter has empty single-quoted description", () => {
    const res = runValidateWithFixtures({
      "empty-desc.md": `---\nname: empty-desc\ndescription: ''\n---\n${VALID_BODY}`,
    });
    expect(res.status).toBe(1);
    expect(res.stdout).toContain("empty-desc.md");
    expect(res.stdout).toContain(
      "YAML frontmatter missing non-empty 'description:' key"
    );
  });

  it("passes when YAML frontmatter uses a multiline block-scalar description with indented content", () => {
    const res = runValidateWithFixtures({
      "multiline-desc.md": `---\nname: multiline-desc\ndescription: |\n  First line of description.\n  Second line of description.\n---\n${VALID_BODY}`,
    });
    expect(res.status, `stdout:\n${res.stdout}\nstderr:\n${res.stderr}`).toBe(0);
    expect(res.stdout).toContain("PASS: multiline-desc.md");
    expect(res.stdout).toContain("SUCCESS: All agent files valid");
  });

  it("fails when YAML frontmatter uses an empty block-scalar description with no indented content", () => {
    const res = runValidateWithFixtures({
      "empty-block-desc.md": `---\nname: empty-block-desc\ndescription: |\n---\n${VALID_BODY}`,
    });
    expect(res.status).toBe(1);
    expect(res.stdout).toContain("empty-block-desc.md");
    expect(res.stdout).toContain(
      "YAML frontmatter missing non-empty 'description:' key"
    );
  });
});
