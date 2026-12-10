// @vitest-environment node
// Tests for the Antigravity plugin verification block in scripts/codespace-postcreate.sh.
//
// Strategy: run the real script in a temp directory that mimics the repo
// structure (only the files the plugin block needs), with a controlled PATH
// so sourced libs and external commands (npm, gh, uv, git) are stubbed or
// absent.

import { describe, it, expect, beforeAll, afterAll } from "vitest";
import { spawnSync } from "node:child_process";
import {
  mkdtempSync,
  mkdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
  chmodSync,
  statSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = resolve(HERE, "..", "..");
const SCRIPT = join(REPO_ROOT, "scripts", "codespace-postcreate.sh");

let workRoot;

/** Create a fresh fake repo root with the minimum scaffold. */
function makeFakeRepo(opts = {}) {
  const dir = mkdtempSync(join(workRoot, "repo-"));
  mkdirSync(join(dir, "scripts", "lib"), { recursive: true });
  writeFileSync(
    join(dir, "scripts", "lib", "version-stamp.sh"),
    "gembaflow_version_stamp() { return 0; }\n"
  );
  writeFileSync(
    join(dir, "scripts", "lib", "bd-version.sh"),
    'GEMBAFLOW_BD_VERSION="1.1.0"\n'
  );
  if (opts.withPlugin !== false) {
    const pluginDir = join(dir, ".agents", "plugins", "gembaflow-flow");
    const hooksDir = join(pluginDir, "hooks");
    mkdirSync(hooksDir, { recursive: true });
    writeFileSync(join(pluginDir, "hooks.json"), '{"hooks":{}}\n');
    const hookScript = join(hooksDir, "safety-guard.sh");
    writeFileSync(hookScript, "#!/bin/bash\nexit 0\n");
    chmodSync(hookScript, 0o644);
  }
  return dir;
}

/**
 * Build a PATH containing stubs for every external binary the script invokes
 * so the test doesn't need npm, gh, uv, or git installed.
 */
function makeStubDir() {
  const dir = mkdtempSync(join(workRoot, "stubs-"));
  const stubs = {
    git: `#!/bin/sh
case "$*" in
  "config --global user.name") echo "Test User" ;;
  "config --global user.email") echo "test@example.com" ;;
  *) true ;;
esac
exit 0`,
    gh: `#!/bin/sh
if [ "$1" = "api" ] && [ "$2" = "user" ]; then
  printf '"12345+testuser@users.noreply.github.com"'
fi
exit 0`,
    npm: `#!/bin/sh
exit 0`,
    bd: `#!/bin/sh
if [ "$1" = "--version" ]; then
  echo "bd version 1.1.0"
fi
exit 0`,
    bash: null,
  };
  for (const [name, content] of Object.entries(stubs)) {
    if (!content) continue;
    const p = join(dir, name);
    writeFileSync(p, content);
    chmodSync(p, 0o755);
  }
  return dir;
}

function runScript(repoDir) {
  const stubs = makeStubDir();
  const res = spawnSync("bash", [SCRIPT], {
    cwd: repoDir,
    env: {
      PATH: `${stubs}:/usr/bin:/bin`,
      HOME: repoDir,
      GITHUB_USER: "testuser",
      TERM: "dumb",
    },
    encoding: "utf8",
  });
  let welcome = "";
  const welcomePath = join(repoDir, "WELCOME.md");
  try {
    welcome = readFileSync(welcomePath, "utf8");
  } catch {
    welcome = "";
  }
  return {
    status: res.status,
    stdout: res.stdout ?? "",
    stderr: res.stderr ?? "",
    welcome,
  };
}

beforeAll(() => {
  workRoot = mkdtempSync(join(tmpdir(), "postcreate-test-"));
});

afterAll(() => {
  rmSync(workRoot, { recursive: true, force: true });
});

describe("codespace-postcreate.sh — Antigravity plugin verification", () => {
  it("marks plugin hook scripts executable when hooks.json exists", () => {
    const repo = makeFakeRepo({ withPlugin: true });
    const { status, welcome } = runScript(repo);
    expect(status).toBe(0);
    const mode = statSync(
      join(repo, ".agents", "plugins", "gembaflow-flow", "hooks", "safety-guard.sh")
    ).mode;
    expect(mode & 0o111).not.toBe(0);
    expect(welcome).toContain(".agents/plugins/gembaflow-flow/");
    expect(welcome).not.toContain("Antigravity safety gates, account guard, and board hooks are inactive");
  }, 20000);

  it("emits a warning when hooks.json is missing", () => {
    const repo = makeFakeRepo({ withPlugin: false });
    const { status, welcome } = runScript(repo);
    expect(status).toBe(0);
    expect(welcome).toContain("hooks.json");
    expect(welcome).toContain("Antigravity safety gates, account guard, and board hooks are inactive");
  }, 20000);

  it("is idempotent across repeated runs", () => {
    const repo = makeFakeRepo({ withPlugin: true });
    const first = runScript(repo);
    const second = runScript(repo);
    expect(first.status).toBe(0);
    expect(second.status).toBe(0);
    expect(second.welcome).toContain("hooks.json");
  }, 20000);
});
