// @vitest-environment node
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { afterAll, describe, expect, it } from "vitest";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, "../..");
const PLUGIN_DIR = path.join(REPO_ROOT, ".agents/plugins/gembaflow-flow");
const HOOKS_DIR = path.join(PLUGIN_DIR, "hooks");

function runHook(scriptName, payload, { cwd = PLUGIN_DIR, env = process.env } = {}) {
  const scriptPath = path.join(HOOKS_DIR, scriptName);
  const res = spawnSync(scriptPath, [], {
    cwd,
    env,
    input: typeof payload === "string" ? payload : JSON.stringify(payload),
    encoding: "utf8",
  });
  expect(res.status, `${scriptName} stderr: ${res.stderr}`).toBe(0);
  return JSON.parse(res.stdout.trim());
}

describe("Antigravity hooks.json & scripts (gembaflow-flow)", () => {
  it("declares valid JSON and references executable hook scripts", () => {
    const raw = fs.readFileSync(path.join(PLUGIN_DIR, "hooks.json"), "utf8");
    const cfg = JSON.parse(raw);

    const commands = [];
    for (const spec of Object.values(cfg)) {
      for (const group of spec.PreToolUse ?? []) {
        for (const h of group.hooks ?? []) commands.push(h.command);
      }
      for (const h of spec.SessionStart ?? []) commands.push(h.command);
      for (const h of spec.Stop ?? []) commands.push(h.command);
    }

    expect(commands.length).toBeGreaterThanOrEqual(4);
    for (const cmd of commands) {
      const abs = path.resolve(PLUGIN_DIR, cmd);
      expect(fs.existsSync(abs), `missing hook script: ${cmd}`).toBe(true);
      const mode = fs.statSync(abs).mode;
      expect(mode & 0o111, `hook not executable: ${cmd}`).toBeGreaterThan(0);
    }
  });
});

describe("safety-guard.sh (PreToolUse)", () => {
  const denyCommands = [
    ["gh pr merge", "gh pr merge 82"],
    ["gh -R pr merge", "gh -R example-org/app pr merge 82"],
    ["gh --repo pr merge", "gh --repo=example-org/app pr merge 82 --squash"],
    ["gh pr merge chained", "echo hi && gh pr merge 82 --squash"],
    ["git push --no-verify", "git push --no-verify origin main"],
    ["bd edit", "bd edit gf-123"],
    ["bd create-form", "bd create-form"],
    ["bd delete", "bd delete gf-123"],
    ["cat .beads/issues.jsonl", "cat .beads/issues.jsonl"],
    ["head ./.beads/interactions.jsonl", "head -n 5 ./.beads/interactions.jsonl"],
    ["cat .env.local", "cat .env.local"],
    ["head /repo/.env", "head -n 5 /repo/.env"],
    ["cat server.key", "cat server.key"],
    ["cp cert.pem", "cp certs/prod.pem /tmp/x"],
  ];

  it.each(denyCommands)("denies dangerous run_command: %s", (_label, cmd) => {
    const out = runHook("safety-guard.sh", {
      toolCall: { name: "run_command", args: { CommandLine: cmd } },
    });
    expect(out.decision).toBe("deny");
    expect(out.reason).toBeTruthy();
  });

  const denyPaths = [
    ["read_file", ".beads/issues.jsonl"],
    ["read_file", "/repo/.beads/interactions.jsonl"],
    ["write_file", "/repo/.beads/issues.jsonl"],
    ["read_file", "/repo/.env"],
    ["read_file", "/repo/.env.local"],
    ["write_file", "/repo/.env.production"],
    ["edit_file", "/repo/private.key"],
    ["read_file", "/repo/tls.pem"],
    ["read_file", "/repo/credentials.json"],
    ["read_file", "/repo/secrets.json"],
    ["read_file", "/repo/my-secret-notes.yaml"],
    ["read_file", "/repo/oauth-credentials.json"],
  ];

  it.each(denyPaths)("denies restricted file access: %s %s", (tool, filePath) => {
    const out = runHook("safety-guard.sh", {
      toolCall: { name: tool, args: { Path: filePath } },
    });
    expect(out.decision).toBe("deny");
    expect(out.reason).toBeTruthy();
  });

  const askCommands = [
    ["bd dolt push", "bd dolt push"],
    ["bd dolt pull", "bd dolt pull"],
    ["bd init", "bd init"],
    ["bd close", "bd close gf-123"],
    ["git push --force", "git push --force origin feat/x"],
    ["git push -f", "git push -f origin feat/x"],
    ["curl", "curl -sS https://example.com"],
  ];

  it.each(askCommands)("asks operator approval for: %s", (_label, cmd) => {
    const out = runHook("safety-guard.sh", {
      toolCall: { name: "run_command", args: { CommandLine: cmd } },
    });
    expect(out.decision).toBe("ask");
    expect(out.reason).toBeTruthy();
  });

  const allowCases = [
    ["run_command", { CommandLine: "npm test" }],
    ["run_command", { CommandLine: "bd show gf-123 --json" }],
    ["run_command", { CommandLine: "git push --force-with-lease origin feat/x" }],
    ["run_command", { CommandLine: "cat .env.example" }],
    ["read_file", { Path: "/repo/.env.example" }],
    ["read_file", { Path: "/repo/AGENTS.md" }],
  ];

  it.each(allowCases)("allows safe call: %s %j", (tool, args) => {
    const out = runHook("safety-guard.sh", {
      toolCall: { name: tool, args },
    });
    expect(out.decision).toBe("allow");
  });
});

describe("ensure-github-account-agy.sh (PreToolUse + .gembaflow-config.json fallback)", () => {
  const tmpDirs = [];
  afterAll(() => {
    for (const d of tmpDirs) fs.rmSync(d, { recursive: true, force: true });
  });

  it("fast-exits allow for non-PR commands", () => {
    const out = runHook("ensure-github-account-agy.sh", {
      toolCall: { name: "run_command", args: { CommandLine: "npm test" } },
    });
    expect(out.decision).toBe("allow");
  });

  it("allows read-only gh pr view without switching accounts", () => {
    const out = runHook("ensure-github-account-agy.sh", {
      toolCall: {
        name: "run_command",
        args: { CommandLine: "gh pr view 82 --json state" },
      },
    });
    expect(out.decision).toBe("allow");
  });

  it("passes through quoted gh pr mentions", () => {
    const out = runHook("ensure-github-account-agy.sh", {
      toolCall: {
        name: "run_command",
        args: { CommandLine: 'echo "gh pr create and gh pr comment"' },
      },
    });
    expect(out.decision).toBe("allow");
  });

  it("refuses a command invoking both worker and reviewer PR subcommands", () => {
    const out = runHook("ensure-github-account-agy.sh", {
      toolCall: {
        name: "run_command",
        args: {
          CommandLine: "gh -R example-org/app pr create && gh pr comment 82 --body ok",
        },
      },
    });
    expect(out.decision).toBe("deny");
    expect(out.reason).toMatch(/blocked/i);
  });

  it("falls back to .gembaflow-config.json bot logins when env vars are unset", () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "gf-cfg-fallback-"));
    tmpDirs.push(tmp);
    const fakeHooks = path.join(tmp, ".agents/plugins/gembaflow-flow/hooks");
    const fakeScriptsLib = path.join(tmp, "scripts/lib");
    const fakeBin = path.join(tmp, "bin");
    fs.mkdirSync(fakeHooks, { recursive: true });
    fs.mkdirSync(fakeScriptsLib, { recursive: true });
    fs.mkdirSync(fakeBin, { recursive: true });

    fs.copyFileSync(
      path.join(HOOKS_DIR, "ensure-github-account-agy.sh"),
      path.join(fakeHooks, "ensure-github-account-agy.sh"),
    );
    fs.chmodSync(path.join(fakeHooks, "ensure-github-account-agy.sh"), 0o755);
    fs.copyFileSync(
      path.join(REPO_ROOT, "scripts/lib/env-compat.sh"),
      path.join(fakeScriptsLib, "env-compat.sh"),
    );

    fs.writeFileSync(
      path.join(tmp, ".gembaflow-config.json"),
      JSON.stringify({
        org: "example-org",
        bot: { worker: "cfg-worker-bot", reviewer: "cfg-reviewer-bot" },
      }),
    );

    const switchLog = path.join(tmp, "switch.log");
    fs.writeFileSync(
      path.join(fakeBin, "gh"),
      `#!/bin/bash
if [ "$1" = "auth" ] && [ "$2" = "status" ]; then
  echo "github.com"
  echo "  ✓ Logged in to github.com account someone-else (keyring)"
  echo "  - Active account: true"
  exit 0
fi
if [ "$1" = "auth" ] && [ "$2" = "switch" ]; then
  echo "$4" >> "${switchLog}"
  exit 0
fi
exit 0
`,
      { mode: 0o755 },
    );

    const cleanEnv = { ...process.env, PATH: `${fakeBin}:${process.env.PATH}` };
    delete cleanEnv.GEMBAFLOW_WORKER_ACCOUNT;
    delete cleanEnv.AGILE_FLOW_WORKER_ACCOUNT;
    delete cleanEnv.GEMBAFLOW_REVIEWER_ACCOUNT;
    delete cleanEnv.AGILE_FLOW_REVIEWER_ACCOUNT;

    const workerRes = spawnSync(
      path.join(fakeHooks, "ensure-github-account-agy.sh"),
      [],
      {
        cwd: tmp,
        env: cleanEnv,
        input: JSON.stringify({
          toolCall: { name: "run_command", args: { CommandLine: "gh pr create --fill" } },
        }),
        encoding: "utf8",
      },
    );
    expect(workerRes.status, workerRes.stderr).toBe(0);
    expect(JSON.parse(workerRes.stdout.trim()).decision).toBe("allow");

    const revRes = spawnSync(
      path.join(fakeHooks, "ensure-github-account-agy.sh"),
      [],
      {
        cwd: tmp,
        env: cleanEnv,
        input: JSON.stringify({
          toolCall: {
            name: "run_command",
            args: { CommandLine: "gh pr comment 8 --body-file review.md" },
          },
        }),
        encoding: "utf8",
      },
    );
    expect(revRes.status, revRes.stderr).toBe(0);
    expect(JSON.parse(revRes.stdout.trim()).decision).toBe("allow");

    const switched = fs.readFileSync(switchLog, "utf8").trim().split("\n");
    expect(switched).toEqual(["cfg-worker-bot", "cfg-reviewer-bot"]);
  });
});

describe("session-start-agy.sh & stop-render-boards-agy.sh (hermetic)", () => {
  const tmpDirs = [];
  afterAll(() => {
    for (const d of tmpDirs) fs.rmSync(d, { recursive: true, force: true });
  });

  function makeFakeRepo({ withBd = true } = {}) {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "gf-agy-hooks-"));
    tmpDirs.push(tmp);
    const fakeHooks = path.join(tmp, ".agents/plugins/gembaflow-flow/hooks");
    const fakeScripts = path.join(tmp, "scripts");
    const fakeBin = path.join(tmp, "bin");
    fs.mkdirSync(fakeHooks, { recursive: true });
    fs.mkdirSync(fakeScripts, { recursive: true });
    fs.mkdirSync(fakeBin, { recursive: true });
    fs.mkdirSync(path.join(tmp, ".beads"), { recursive: true });

    for (const f of ["session-start-agy.sh", "stop-render-boards-agy.sh"]) {
      fs.copyFileSync(path.join(HOOKS_DIR, f), path.join(fakeHooks, f));
      fs.chmodSync(path.join(fakeHooks, f), 0o755);
    }

    const markerFile = path.join(tmp, "board-refreshed.txt");
    fs.writeFileSync(
      path.join(fakeScripts, "render-boards.mjs"),
      `import { appendFileSync } from "node:fs";\nappendFileSync(${JSON.stringify(markerFile)}, "refreshed\\n");\n`,
    );

    if (withBd) {
      const fakeBd = path.join(fakeBin, "bd");
      fs.writeFileSync(
        fakeBd,
        `#!/bin/bash\nif [ "$1" = "prime" ]; then echo "PRIMED_GEMBAFLOW_BEADS"; fi\n`,
        { mode: 0o755 },
      );
    }

    return {
      tmp,
      fakeHooks,
      fakeBin,
      markerFile,
      pluginDir: path.join(tmp, ".agents/plugins/gembaflow-flow"),
    };
  }

  it("session-start-agy.sh refreshes boards and injects bd prime via injectSteps", () => {
    const { fakeHooks, fakeBin, markerFile, pluginDir } = makeFakeRepo({
      withBd: true,
    });
    const res = spawnSync(path.join(fakeHooks, "session-start-agy.sh"), [], {
      cwd: pluginDir,
      input: JSON.stringify({
        conversationId: "test-conv",
        hookEventName: "SessionStart",
      }),
      env: { ...process.env, PATH: `${fakeBin}:${process.env.PATH}` },
      encoding: "utf8",
    });
    expect(res.status, res.stderr).toBe(0);
    const out = JSON.parse(res.stdout.trim());
    expect(out.injectSteps?.[0]?.systemMessage?.systemMessage).toBe(
      "PRIMED_GEMBAFLOW_BEADS",
    );
    expect(fs.readFileSync(markerFile, "utf8")).toContain("refreshed");
  });

  it("session-start-agy.sh emits {} cleanly when .beads/ is absent", () => {
    const { tmp, fakeHooks, pluginDir } = makeFakeRepo({ withBd: false });
    fs.rmSync(path.join(tmp, ".beads"), { recursive: true, force: true });
    const res = spawnSync(path.join(fakeHooks, "session-start-agy.sh"), [], {
      cwd: pluginDir,
      input: "{}",
      encoding: "utf8",
    });
    expect(res.status, res.stderr).toBe(0);
    expect(JSON.parse(res.stdout.trim())).toEqual({});
  });

  it("stop-render-boards-agy.sh refreshes boards and emits allow decision", () => {
    const { fakeHooks, markerFile, pluginDir } = makeFakeRepo({ withBd: false });
    const res = spawnSync(path.join(fakeHooks, "stop-render-boards-agy.sh"), [], {
      cwd: pluginDir,
      input: "{}",
      encoding: "utf8",
    });
    expect(res.status, res.stderr).toBe(0);
    expect(JSON.parse(res.stdout.trim())).toEqual({ decision: "allow" });
    expect(fs.readFileSync(markerFile, "utf8")).toContain("refreshed");
  });
});
