// @vitest-environment node
import { describe, it, expect } from "vitest";
import { readFileSync, existsSync, readdirSync, statSync } from "node:fs";
import { resolve, dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = resolve(__dirname, "../..");
const PLUGIN_ROOT = resolve(REPO_ROOT, ".agents/plugins/gembaflow-flow");

function walkFiles(dir) {
  const results = [];
  for (const entry of readdirSync(dir)) {
    const full = join(dir, entry);
    if (statSync(full).isDirectory()) {
      results.push(...walkFiles(full));
    } else {
      results.push(full);
    }
  }
  return results;
}

describe("Antigravity Phase 4 workflows, UI specialists, & skill upgrades", () => {
  it("declares valid v2.x gembaflow-flow plugin manifest matching .gembaflow-version", () => {
    const manifestPath = resolve(PLUGIN_ROOT, "plugin.json");
    expect(existsSync(manifestPath)).toBe(true);
    const manifest = JSON.parse(readFileSync(manifestPath, "utf8"));
    const repoVersion = JSON.parse(
      readFileSync(resolve(REPO_ROOT, ".gembaflow-version"), "utf8"),
    ).version;
    expect(manifest.name).toBe("gembaflow-flow");
    expect(manifest.version).toMatch(/^2\.\d+\.\d+$/);
    expect(manifest.version).toBe(repoVersion);
  });

  describe("run_workflow scripts and schemas", () => {
    const workflows = [
      {
        name: "swarm_variants",
        script: "workflows/swarm_variants.py",
        manifest: "workflows/swarm_variants.workflow.json",
        requiredTokens: [
          'workspace="share"',
          "parallel(",
          "github-ticket-worker",
          "WORKER_RESULT_SCHEMA",
          "phase(",
        ],
      },
      {
        name: "drain_runner",
        script: "workflows/drain_runner.py",
        manifest: "workflows/drain_runner.workflow.json",
        requiredTokens: [
          "safety:hot",
          "reversibles_window_min",
          "consecutive_failures >= 3",
          "merged_not_deployed_count >= 2",
          "CYCLE_RESULT_SCHEMA",
          "os.replace(",
        ],
      },
    ];

    for (const wf of workflows) {
      it(`${wf.name}: script and workflow.json manifest exist and are valid`, () => {
        const scriptPath = resolve(PLUGIN_ROOT, wf.script);
        const manifestPath = resolve(PLUGIN_ROOT, wf.manifest);
        expect(existsSync(scriptPath)).toBe(true);
        expect(existsSync(manifestPath)).toBe(true);

        const source = readFileSync(scriptPath, "utf8");
        for (const token of wf.requiredTokens) {
          expect(source).toContain(token);
        }

        const manifest = JSON.parse(readFileSync(manifestPath, "utf8"));
        expect(manifest.name).toBe(wf.name);
        expect(manifest.argsSchema?.type).toBe("object");
        expect(Array.isArray(manifest.argsSchema?.required)).toBe(true);
        expect(manifest.argsSchema.required.length).toBeGreaterThan(0);
      });
    }
  });

  describe("skill upgrades & UI exploration surface", () => {
    it("swarm-variants uses workspace: share and run_workflow while keeping PR serialization", () => {
      const text = readFileSync(
        resolve(PLUGIN_ROOT, "skills/swarm-variants/SKILL.md"),
        "utf8",
      );
      expect(text).toContain('workspace: "share"');
      expect(text).toContain("swarm_variants.py");
      expect(text).toContain("Serialize PR creation");
      expect(text).toContain("Never auto-merge any PR");
    });

    it("drain uses drain_runner.py with /goal fallback while forbidding gh pr merge", () => {
      const text = readFileSync(
        resolve(PLUGIN_ROOT, "skills/drain/SKILL.md"),
        "utf8",
      );
      expect(text).toContain("drain_runner.py");
      expect(text).toContain("--driver goal");
      expect(text).toContain("never invoke `gh pr merge` directly");
      expect(text).toContain("safety:hot");
    });

    it("validate-epic adds browser visual preview check verified against BROWSER_HOST_FACTS", () => {
      const text = readFileSync(
        resolve(PLUGIN_ROOT, "skills/validate-epic/SKILL.md"),
        "utf8",
      );
      expect(text).toContain("## 5b. Visual preview smoke check");
      expect(text).toContain("BROWSER_HOST_FACTS");
      expect(text).toContain("--skip-visual");
      expect(text).toContain("<!-- bdd-results -->");
    });

    it("mockup skill and archetype reference templates exist", () => {
      expect(existsSync(resolve(PLUGIN_ROOT, "skills/mockup/SKILL.md"))).toBe(true);
      expect(
        existsSync(resolve(PLUGIN_ROOT, "skills/mockup/references/SCHEMA.md")),
      ).toBe(true);
      const templatesDir = resolve(PLUGIN_ROOT, "skills/mockup/references/templates");
      expect(existsSync(join(templatesDir, "styles.json"))).toBe(true);
      for (const archetype of ["dashboard", "editor", "landing", "marketplace", "wizard"]) {
        expect(existsSync(join(templatesDir, archetype, "skeleton.html"))).toBe(true);
      }
    });

    it("includes all 4 UI specialist agents", () => {
      for (const agent of [
        "a11y-engineer.md",
        "i18n-engineer.md",
        "data-viz-engineer.md",
        "compliance-engineer.md",
      ]) {
        expect(existsSync(resolve(PLUGIN_ROOT, "agents", agent))).toBe(true);
      }
    });

    it("bootstrap orchestrates optional /mockup reaction gate between product and architecture", () => {
      const bootstrapSkill = readFileSync(
        resolve(PLUGIN_ROOT, "skills/bootstrap/SKILL.md"),
        "utf8",
      );
      expect(bootstrapSkill).toContain("Step 2b");
      expect(bootstrapSkill).toContain("ask_question");
      expect(bootstrapSkill).toContain("mockup:complete");
      expect(bootstrapSkill).toContain("mockup:skipped");
      expect(bootstrapSkill).toContain("STOP and wait for the operator's reaction");

      const productSkill = readFileSync(
        resolve(PLUGIN_ROOT, "skills/bootstrap-product/SKILL.md"),
        "utf8",
      );
      expect(productSkill).toContain("/mockup (recommended optional gate) or /bootstrap-architecture");

      const archSkill = readFileSync(
        resolve(PLUGIN_ROOT, "skills/bootstrap-architecture/SKILL.md"),
        "utf8",
      );
      expect(archSkill).toContain("docs/mockups/mockup.meta.yaml");

      const agentsSkill = readFileSync(
        resolve(PLUGIN_ROOT, "skills/bootstrap-agents/SKILL.md"),
        "utf8",
      );
      expect(agentsSkill).toContain("docs/mockups/mockup.meta.yaml");
    });

    it("pyproject.toml excludes Antigravity workflows from ruff", () => {
      const toml = readFileSync(resolve(REPO_ROOT, "pyproject.toml"), "utf8");
      expect(toml).toContain(".agents/plugins/**/workflows");
    });

    it("contains zero legacy Claude Code primitives across AGENTS.md and plugin files", () => {
      const forbidden = /AskUserQuestion|TodoWrite|SubagentType|\.claude\/|CLAUDE\.md/;
      const files = [
        resolve(REPO_ROOT, "AGENTS.md"),
        ...walkFiles(resolve(PLUGIN_ROOT, "agents")),
        ...walkFiles(resolve(PLUGIN_ROOT, "skills")),
        ...walkFiles(resolve(PLUGIN_ROOT, "rules")),
        ...walkFiles(resolve(PLUGIN_ROOT, "hooks")),
        ...walkFiles(resolve(PLUGIN_ROOT, "workflows")),
      ];
      for (const file of files) {
        const content = readFileSync(file, "utf8");
        expect(content, `legacy Claude reference in ${file}`).not.toMatch(forbidden);
      }
    });

    it("all agent and skill frontmatters have non-empty name and non-placeholder description", () => {
      const bareIndicators = new Set(["|-", "|", ">-", ">", "|+", ">+"]);

      const parseFrontmatterKeys = (filePath) => {
        const raw = readFileSync(filePath, "utf8");
        const lines = raw.split(/\r?\n/);
        expect(lines[0], `${relative(REPO_ROOT, filePath)}: must start with ---`).toBe("---");
        const result = {};
        let closed = false;
        let currentKey = "";
        let hasVal = false;
        for (let i = 1; i < lines.length; i++) {
          const line = lines[i];
          if (line === "---") {
            if (currentKey) result[currentKey] = hasVal;
            closed = true;
            break;
          }
          if (!line.trim() || /^\s*#/.test(line)) continue;
          if (/^\s+/.test(line)) {
            if (currentKey && /\S/.test(line)) hasVal = true;
            continue;
          }
          const kv = line.match(/^([A-Za-z0-9_-]+):(.*)$/);
          expect(kv, `${relative(REPO_ROOT, filePath)}: invalid frontmatter line ${i + 1}`).not.toBeNull();
          if (currentKey) result[currentKey] = hasVal;
          currentKey = kv[1];
          const val = kv[2].trim();
          hasVal = !(val === "" || val === '""' || val === "''" || bareIndicators.has(val));
        }
        expect(closed, `${relative(REPO_ROOT, filePath)}: missing closing ---`).toBe(true);
        return result;
      };

      const targets = [
        ...walkFiles(resolve(PLUGIN_ROOT, "agents")).filter((f) => f.endsWith(".md")),
        ...walkFiles(resolve(PLUGIN_ROOT, "skills")).filter((f) => f.endsWith("/SKILL.md")),
      ];
      expect(targets.length).toBeGreaterThanOrEqual(45);
      for (const filePath of targets) {
        const label = relative(REPO_ROOT, filePath);
        const keys = parseFrontmatterKeys(filePath);
        expect(keys.name, `${label}: missing non-empty name`).toBe(true);
        expect(keys.description, `${label}: missing non-empty description`).toBe(true);
      }
    });

    it("gembaflow-flow markdown files contain no /Users/ paths or stale Claude wording", () => {
      const mdFiles = walkFiles(PLUGIN_ROOT).filter((f) => f.endsWith(".md"));
      const machinePathRe = /(?:^|[\s`'"])\/Users\/[^/\s]+/;
      const staleStrings = [
        "in this Claude Code setup",
        ".claude/commands/",
        "main Claude session",
      ];
      for (const filePath of mdFiles) {
        const label = relative(REPO_ROOT, filePath);
        const text = readFileSync(filePath, "utf8");
        expect(machinePathRe.test(text), `${label}: contains machine-specific /Users/ path`).toBe(
          false,
        );
        for (const stale of staleStrings) {
          expect(text, `${label}: contains stale string ${JSON.stringify(stale)}`).not.toContain(
            stale,
          );
        }
      }
    });
  });
});
