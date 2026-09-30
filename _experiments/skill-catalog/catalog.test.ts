import { afterEach, expect, test } from "bun:test";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  writeFileSync,
  symlinkSync,
  rmSync,
  existsSync,
  realpathSync,
  utimesSync,
} from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import {
  activationPlan,
  catalogState,
  createHandler,
  openCatalog,
  parseSkill,
  saveGroup,
  saveProfile,
  scanCatalog,
} from "./catalog";

const cleanup: (() => void)[] = [];
afterEach(() => {
  for (const run of cleanup.splice(0).reverse()) run();
});
function fixture() {
  const base = realpathSync(mkdtempSync(join(tmpdir(), "skill-catalog-"))),
    repo = join(base, "repo"),
    home = join(base, "home");
  cleanup.push(() => rmSync(base, { recursive: true, force: true }));
  const shared = join(repo, "STOWED/agents/.agents/skills");
  const write = (path: string, value: string) => {
    mkdirSync(join(path, ".."), { recursive: true });
    writeFileSync(path, value);
  };
  const add = (
    name: string,
    metadata = "",
    body = "# Instructions",
    directory = shared,
  ) => {
    const path = join(directory, name, "SKILL.md");
    write(
      path,
      `---\nname: ${name}\ndescription: >-\n  A useful ${name} workflow.\n${metadata}---\n${body}\n`,
    );
    return path;
  };
  add(
    "diagnosing-bugs",
    "metadata:\n  version: '1.2.0'\n",
    "Use $useful-tests for proportional testing.",
  );
  add("useful-tests");
  add("progress-check");
  add("pr-writing");
  const adhd = add(
    "i-have-adhd",
    "",
    "Lead with the next action.",
    join(repo, "STOWED/agents/.config/opencode/skills"),
  );
  write(
    join(adhd, "../UPSTREAM.md"),
    "Repository: https://github.com/example/adhd\nRevision: `revision123`\n",
  );
  write(
    join(repo, "STOWED/agents/skills-lock.json"),
    JSON.stringify({
      skills: {
        "diagnosing-bugs": {
          source: "vendor/tools",
          ref: "commit123",
          computedHash: "installer456",
        },
      },
    }),
  );
  mkdirSync(join(home, ".agents/skills"), { recursive: true });
  symlinkSync(
    join(shared, "diagnosing-bugs"),
    join(home, ".agents/skills/diagnosing-bugs"),
  );
  symlinkSync(
    join(shared, "useful-tests"),
    join(home, ".agents/skills/useful-tests"),
  );
  write(
    join(home, ".codex/config.toml"),
    `model = "example"\n[[skills.config]]\npath = ${JSON.stringify(join(shared, "diagnosing-bugs/SKILL.md"))}\nenabled = false\n`,
  );
  write(
    join(home, ".claude/settings.json"),
    JSON.stringify({
      hooks: { keep: true },
      skillOverrides: { "diagnosing-bugs": "off" },
    }),
  );
  add(
    "synced-example",
    "",
    "Provider instructions",
    join(home, ".claude/skills/synced/account"),
  );
  // Hidden staging files and trash are not current skills.
  add("ignored", "", "", join(home, ".claude/skills/.trash"));
  const db = openCatalog(join(base, "data/catalog.sqlite3"));
  cleanup.push(() => db.close());
  scanCatalog(db, repo, home);
  const id = (name: string) =>
    (catalogState(db).skills as any[]).find((s) => s.name === name).id;
  return { base, repo, home, shared, write, add, db, id };
}

test("YAML parsing supports multiline metadata and rejects missing name/description", () => {
  expect(
    parseSkill(
      "---\nname: example\ndescription: |\n  First line.\n  Second line.\nmetadata:\n  version: 1.0.0\n---\n# Body",
    ).meta.description,
  ).toContain("Second line.");
  expect(() => parseSkill("---\nname: example\n---\nBody")).toThrow(
    "description",
  );
});

test("import deduplicates symlink exposure, preserves provenance, and labels provider ownership", () => {
  const f = fixture(),
    state = catalogState(f.db),
    rows = state.skills as any[];
  expect(rows).toHaveLength(6);
  expect(rows.find((s) => s.name === "ignored")).toBeUndefined();
  const diagnosis = rows.find((s) => s.name === "diagnosing-bugs");
  expect(diagnosis.author).toBe("vendor");
  expect(diagnosis.author_basis).toBe("repository owner");
  expect(diagnosis.version).toBe("1.2.0");
  expect(diagnosis.revision).toBe("commit123");
  expect(rows.find((s) => s.name === "useful-tests").version).toBeNull();
  expect(rows.find((s) => s.name === "i-have-adhd").source).toBe(
    "example/adhd",
  );
  expect(rows.find((s) => s.name === "synced-example").external).toBe(1);
  expect(
    (state.exposures as any[]).find((e) => e.skill_id === diagnosis.id).state,
  ).toBe("off");
  expect(
    (state.relationships as any[]).find((r) => r.from_id === diagnosis.id).kind,
  ).toBe("mentions");
});

test("rescan preserves editable groups and profiles and retains missing selections", () => {
  const f = fixture(),
    members = [f.id("diagnosing-bugs")];
  saveProfile(f.db, {
    id: "custom",
    name: "Focused",
    agent: "claude",
    scope: "global",
    skill_ids: members,
  });
  saveGroup(f.db, {
    id: "starter",
    name: "My starter",
    description: "Custom membership",
    skill_ids: members,
  });
  rmSync(join(f.shared, "diagnosing-bugs"), { recursive: true });
  scanCatalog(f.db, f.repo, f.home);
  const state = catalogState(f.db);
  expect((state.groups as any[]).find((g) => g.id === "starter").name).toBe(
    "My starter",
  );
  expect(
    (state.profile_skills as any[]).filter((m) => m.profile_id === "custom"),
  ).toHaveLength(1);
  expect(
    (state.skills as any[]).find((s) => s.id === members[0]).available,
  ).toBe(0);
  expect(activationPlan(f.db, "custom").blockers.join(" ")).toContain(
    "source is missing",
  );
});

test("archive epoch timestamps are reported as unknown rather than an update in 1970", () => {
  const f = fixture();
  const path = f.add(
    "cached-example",
    "",
    "Provider skill",
    join(f.home, ".codex/plugins/cache/openai-test/example/1.0.0/skills"),
  );
  utimesSync(path, 0, 0);
  scanCatalog(f.db, f.repo, f.home);
  const row = (catalogState(f.db).skills as any[]).find(
    (s) => s.name === "cached-example",
  );
  expect(row.updated_at).toBe("");
  expect(row.updated_basis).toContain("unknown");
  expect(row.package_version).toBe("1.0.0");
  expect(row.author).toBe("OpenAI");
});

test("Codex preview uses documented visibility entries and leaves settings and links unchanged", () => {
  const f = fixture(),
    settingsFile = join(f.home, ".codex/config.toml"),
    before = readFileSync(settingsFile, "utf8");
  const p = activationPlan(f.db, "starter-codex");
  expect(p.links).toHaveLength(3);
  expect(p.fragment).toContain("[[skills.config]]");
  expect(
    p.settings.some(
      (s) => s.path === join(f.shared, "diagnosing-bugs/SKILL.md") && s.enabled,
    ),
  ).toBe(true);
  expect(readFileSync(settingsFile, "utf8")).toBe(before);
  for (const link of p.links) expect(existsSync(link.target)).toBe(false);
  saveProfile(f.db, {
    id: "empty",
    name: "Empty",
    agent: "codex",
    scope: "global",
    skill_ids: [],
  });
  expect(activationPlan(f.db, "empty").settings.every((s) => !s.enabled)).toBe(
    true,
  );
});

test("Claude plans select skills by name, preserve synced files, and detect target collisions", () => {
  const f = fixture(),
    file = join(f.home, ".claude/settings.json"),
    before = readFileSync(file, "utf8");
  const synced = join(
      f.home,
      ".claude/skills/synced/account/synced-example/SKILL.md",
    ),
    syncedBefore = readFileSync(synced, "utf8");
  f.write(
    join(f.home, ".claude/skills/pr-writing/SKILL.md"),
    "Unmanaged folder",
  );
  const p = activationPlan(f.db, "starter-claude");
  expect(p.links).toHaveLength(5);
  expect(JSON.parse(p.fragment).skillOverrides["diagnosing-bugs"]).toBe("on");
  expect(p.blockers.join(" ")).toContain("already exists");
  expect(readFileSync(file, "utf8")).toBe(before);
  expect(readFileSync(synced, "utf8")).toBe(syncedBefore);
});

test("project profiles use project paths and provider selections are held for provider configuration", () => {
  const f = fixture(),
    project = join(f.base, "project");
  mkdirSync(project);
  saveProfile(f.db, {
    id: "project",
    name: "Project",
    agent: "claude",
    scope: "project",
    project_path: project,
    skill_ids: [f.id("pr-writing")],
  });
  const p = activationPlan(f.db, "project");
  expect(p.settings_file).toBe(join(project, ".claude/settings.local.json"));
  expect(p.links[0].target).toBe(join(project, ".claude/skills/pr-writing"));
  saveProfile(f.db, {
    id: "provider",
    name: "Provider",
    agent: "claude",
    scope: "global",
    skill_ids: [f.id("synced-example")],
  });
  expect(activationPlan(f.db, "provider").blockers.join(" ")).toContain(
    "managed by its provider",
  );
  expect(() =>
    saveProfile(f.db, {
      name: "Bad",
      agent: "codex",
      scope: "project",
      project_path: "relative",
      skill_ids: [],
    }),
  ).toThrow("absolute");
});

test("duplicate selected names and explicit missing requirements block previews", () => {
  const f = fixture();
  f.add("pr-writing", "", "", join(f.home, ".codex/skills"));
  scanCatalog(f.db, f.repo, f.home);
  const duplicates = (catalogState(f.db).skills as any[]).filter(
    (s) => s.name === "pr-writing",
  );
  expect(() =>
    saveProfile(f.db, {
      name: "Collision",
      agent: "claude",
      scope: "global",
      skill_ids: duplicates.map((s) => s.id),
    }),
  ).toThrow("one version");
  saveProfile(f.db, {
    id: "required",
    name: "Required",
    agent: "codex",
    scope: "global",
    skill_ids: [f.id("diagnosing-bugs")],
  });
  f.db
    .query("INSERT INTO relationships VALUES (?,?,?,?)")
    .run(
      f.id("diagnosing-bugs"),
      f.id("useful-tests"),
      "requires",
      "Testing workflow required",
    );
  expect(activationPlan(f.db, "required").blockers.join(" ")).toContain(
    "unselected required skill",
  );
});

test("HTTP API permits same-origin catalog writes and rejects cross-origin writes and traversal", async () => {
  const f = fixture(),
    handler = createHandler(f.db, f.repo, f.home),
    url = "http://127.0.0.1:4317";
  const request = (origin: string, headers: any = {}) =>
    new Request(url + "/api/profile", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Origin: origin,
        ...headers,
      },
      body: JSON.stringify({
        name: "Web",
        agent: "claude",
        scope: "global",
        skill_ids: [],
      }),
    });
  expect(
    (
      await handler(
        request("https://other.example", { "X-Skill-Catalog": "1" }),
      )
    ).status,
  ).toBe(403);
  expect((await handler(request(url))).status).toBe(403);
  expect((await handler(request(url, { "X-Skill-Catalog": "1" }))).status).toBe(
    200,
  );
  expect(
    (await handler(new Request("http://attacker.example/api/catalog"))).status,
  ).toBe(403);
  expect((await handler(new Request(url + "/schema.sql"))).status).toBe(404);
  expect(
    (
      await handler(
        new Request(url + "/api/apply", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "X-Skill-Catalog": "1",
          },
          body: "{}",
        }),
      )
    ).status,
  ).toBe(404);
});

test("private proxy accepts only its configured origin and preserves write protections", async () => {
  const f = fixture();
  const origin = "http://cabinet.example.ts.net:4317";
  const handler = createHandler(f.db, f.repo, f.home, origin);
  expect((await handler(new Request(origin + "/api/catalog"))).status).toBe(200);
  for (const other of ["http://cabinet.example.ts.net:4318", "https://cabinet.example.ts.net:4317", "http://attacker.example:4317"])
    expect((await handler(new Request(other + "/api/catalog"))).status).toBe(403);
  const write = (requestOrigin: string, catalogHeader = "1") =>
    handler(new Request(origin + "/api/profile", {
      method: "POST",
      headers: { "Content-Type": "application/json", Origin: requestOrigin, "X-Skill-Catalog": catalogHeader },
      body: JSON.stringify({ name: "Mobile", agent: "claude", scope: "global", skill_ids: [] }),
    }));
  expect((await write("http://attacker.example")).status).toBe(403);
  expect((await write(origin, "")).status).toBe(403);
  expect((await write(origin)).status).toBe(200);
  expect(() => createHandler(f.db, f.repo, f.home, origin + "/path")).toThrow();
  expect(() => createHandler(f.db, f.repo, f.home, "*")).toThrow();
});
