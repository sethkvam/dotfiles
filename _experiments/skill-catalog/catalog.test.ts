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
  chmodSync,
  statSync,
  lstatSync,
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
  prepareActivation,
  applyActivation,
  undoActivation,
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

test("YAML parsing supports multiline metadata, defaults the name to the folder, and rejects a missing description", () => {
  expect(
    parseSkill(
      "---\nname: example\ndescription: |\n  First line.\n  Second line.\nmetadata:\n  version: 1.0.0\n---\n# Body",
    ).meta.description,
  ).toContain("Second line.");
  expect(
    parseSkill("---\ndescription: Folder named.\n---\nBody", "folder-skill")
      .meta.name,
  ).toBe("folder-skill");
  expect(() => parseSkill("---\ndescription: Unnamed.\n---\nBody")).toThrow(
    "name",
  );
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
  ).toBe(409);
});

test("Codex Apply merges exact paths, keeps unrelated settings, and Undo restores exact bytes and mode", () => {
  const f = fixture(),
    file = join(f.home, ".codex/config.toml");
  const original =
    readFileSync(file, "utf8") +
    '\n# Keep my host preferences\n[features]\nkeep = true\n[mcp_servers.private]\ncommand = "private-tool"\n';
  f.write(file, original);
  chmodSync(file, 0o640);
  const review = prepareActivation(f.db, "starter-codex", f.repo, f.home);
  expect(review.plan.blockers).toEqual([]);
  const result = applyActivation(f.db, review, f.repo, f.home);
  expect(result.status).toBe("applied");
  const settings = Bun.TOML.parse(readFileSync(file, "utf8"));
  expect(settings.model).toBe("example");
  expect(settings.features.keep).toBe(true);
  expect(settings.mcp_servers.private.command).toBe("private-tool");
  const entries = settings.skills.config;
  expect(new Set(entries.map((entry: any) => entry.path)).size).toBe(
    entries.length,
  );
  expect(
    entries.find(
      (entry: any) => entry.path === join(f.shared, "diagnosing-bugs/SKILL.md"),
    ).enabled,
  ).toBe(true);
  expect(statSync(file).mode & 0o777).toBe(0o640);
  expect(
    lstatSync(join(f.home, ".agents/skills/pr-writing")).isSymbolicLink(),
  ).toBe(true);
  expect(
    prepareActivation(f.db, "starter-codex", f.repo, f.home).plan.change_count,
  ).toBe(0);
  undoActivation(f.db, result.id!);
  expect(readFileSync(file, "utf8")).toBe(original);
  expect(statSync(file).mode & 0o777).toBe(0o640);
  expect(existsSync(join(f.home, ".agents/skills/pr-writing"))).toBe(false);
  expect(existsSync(join(f.home, ".agents/skills/diagnosing-bugs"))).toBe(true);
});

test("Claude Apply sets a complete working set, preserves hooks and provider overrides, and removes only its links on Undo", () => {
  const f = fixture(),
    file = join(f.home, ".claude/settings.json");
  f.add("local-extra", "", "", join(f.home, ".claude/skills"));
  const before = JSON.stringify({
    hooks: { keep: true },
    permissions: { ask: ["Bash(gh:*)"] },
    skillOverrides: {
      "synced-example": "name-only",
      "useful-tests": "user-invocable-only",
    },
  });
  f.write(file, before);
  const synced = join(
      f.home,
      ".claude/skills/synced/account/synced-example/SKILL.md",
    ),
    syncedBefore = readFileSync(synced, "utf8");
  const run = applyActivation(
    f.db,
    prepareActivation(f.db, "starter-claude", f.repo, f.home),
    f.repo,
    f.home,
  );
  const settings = JSON.parse(readFileSync(file, "utf8"));
  expect(settings.hooks).toEqual({ keep: true });
  expect(settings.permissions.ask).toEqual(["Bash(gh:*)"]);
  expect(settings.skillOverrides["synced-example"]).toBe("name-only");
  expect(settings.skillOverrides["local-extra"]).toBe("off");
  expect(settings.skillOverrides["pr-writing"]).toBe("on");
  expect(settings.skillOverrides["useful-tests"]).toBe("user-invocable-only");
  undoActivation(f.db, run.id!);
  expect(readFileSync(file, "utf8")).toBe(before);
  expect(readFileSync(synced, "utf8")).toBe(syncedBefore);
  expect(existsSync(join(f.home, ".claude/skills/local-extra/SKILL.md"))).toBe(
    true,
  );
  expect(existsSync(join(f.home, ".claude/skills/pr-writing"))).toBe(false);
});

test("both project agents apply and undo in the project while global settings stay intact", () => {
  const f = fixture();
  for (const agent of ["codex", "claude"]) {
    const project = join(f.base, agent);
    mkdirSync(project);
    saveProfile(f.db, {
      id: agent,
      name: agent,
      agent,
      scope: "project",
      project_path: project,
      skill_ids: [f.id("pr-writing")],
    });
    const globalFile = join(
      f.home,
      agent === "codex" ? ".codex/config.toml" : ".claude/settings.json",
    );
    const before = readFileSync(globalFile, "utf8");
    const review = prepareActivation(f.db, agent, f.repo, f.home);
    expect(review.plan.blockers).toEqual([]);
    const run = applyActivation(f.db, review, f.repo, f.home);
    expect(existsSync(review.plan.settings_file)).toBe(true);
    expect(statSync(review.plan.settings_file).mode & 0o777).toBe(0o600);
    expect(readFileSync(globalFile, "utf8")).toBe(before);
    undoActivation(f.db, run.id!);
    expect(existsSync(review.plan.settings_file)).toBe(false);
    expect(
      existsSync(join(project, agent === "codex" ? ".agents" : ".claude")),
    ).toBe(false);
  }
});

test("Apply rejects stale settings, sources, selections, and target ownership before writes", () => {
  for (const mutate of ["settings", "source", "profile", "target"]) {
    const f = fixture(),
      file = join(f.home, ".claude/settings.json");
    const review = prepareActivation(f.db, "starter-claude", f.repo, f.home);
    if (mutate === "settings") f.write(file, '{"hooks":{"edited":true}}');
    if (mutate === "source") f.add("pr-writing", "", "Edited source");
    if (mutate === "profile")
      saveProfile(f.db, { ...review.plan.profile, skill_ids: [] });
    if (mutate === "target")
      f.write(
        join(f.home, ".claude/skills/pr-writing/SKILL.md"),
        "Owned elsewhere",
      );
    const before = readFileSync(file, "utf8");
    expect(() => applyActivation(f.db, review, f.repo, f.home)).toThrow(
      "changed since",
    );
    expect(readFileSync(file, "utf8")).toBe(before);
    expect(catalogState(f.db).activations).toEqual([]);
  }
});

test("invalid settings and Stow-folded parents block Apply without overwriting tracked files", () => {
  const f = fixture();
  for (const [agent, raw] of [
    ["codex", "model = ="],
    ["codex", 'skills = "invalid"'],
    ["codex", '[skills]\nconfig = { path = "invalid" }'],
    [
      "codex",
      '[[skills.config]]\npath = "duplicate"\nenabled = true\n[[skills.config]]\npath = "duplicate"\nenabled = false',
    ],
    ["claude", '{"skillOverrides": []}'],
  ]) {
    f.write(
      join(
        f.home,
        agent === "codex" ? ".codex/config.toml" : ".claude/settings.json",
      ),
      raw,
    );
    const review = prepareActivation(f.db, `starter-${agent}`, f.repo, f.home);
    expect(review.plan.blockers.length).toBeGreaterThan(0);
    expect(() => applyActivation(f.db, review, f.repo, f.home)).toThrow();
  }
  const other = fixture();
  rmSync(join(other.home, ".agents/skills"), { recursive: true });
  symlinkSync(other.shared, join(other.home, ".agents/skills"));
  const review = prepareActivation(
    other.db,
    "starter-codex",
    other.repo,
    other.home,
  );
  expect(review.plan.blockers.join(" ")).toContain(
    "parent is a file or symlink",
  );
  expect(existsSync(join(other.shared, "i-have-adhd"))).toBe(false);
  const linked = fixture(),
    file = join(linked.home, ".claude/settings.json");
  const template = join(linked.repo, "claude-template.json"),
    original = readFileSync(file, "utf8");
  linked.write(template, original);
  rmSync(file);
  symlinkSync(template, file);
  expect(
    prepareActivation(
      linked.db,
      "starter-claude",
      linked.repo,
      linked.home,
    ).plan.blockers.join(" "),
  ).toContain("host-owned file");
  expect(readFileSync(template, "utf8")).toBe(original);
});

test("schema migration retains saved profiles and groups and protects private backups", () => {
  const f = fixture(),
    before = catalogState(f.db),
    path = join(f.base, "data/catalog.sqlite3");
  f.db.run("DROP TABLE activation_runs; PRAGMA user_version=1;");
  const reopened = openCatalog(path);
  try {
    const after = catalogState(reopened);
    expect(after.profiles).toEqual(before.profiles);
    expect(after.profile_skills).toEqual(before.profile_skills);
    expect(after.group_skills).toEqual(before.group_skills);
    expect(
      (reopened.query("PRAGMA user_version").get() as any).user_version,
    ).toBe(3);
    for (const file of [path, path + "-wal", path + "-shm"])
      if (existsSync(file)) expect(statSync(file).mode & 0o777).toBe(0o600);
  } finally {
    reopened.close();
  }
});

test("a write failure after the settings merge rolls back the whole apply", () => {
  const f = fixture(),
    file = join(f.home, ".claude/settings.json"),
    directory = join(f.home, ".claude/skills");
  const original = readFileSync(file, "utf8");
  chmodSync(directory, 0o500);
  try {
    const review = prepareActivation(f.db, "starter-claude", f.repo, f.home);
    expect(() => applyActivation(f.db, review, f.repo, f.home)).toThrow(
      "rolled back",
    );
    expect(readFileSync(file, "utf8")).toBe(original);
    expect(existsSync(join(directory, "pr-writing"))).toBe(false);
    expect((catalogState(f.db).activations[0] as any).status).toBe(
      "rolled_back",
    );
  } finally {
    chmodSync(directory, 0o700);
  }
});

test("Undo preflights every change and refuses to overwrite later edits", () => {
  const f = fixture(),
    file = join(f.home, ".claude/settings.json");
  const run = applyActivation(
    f.db,
    prepareActivation(f.db, "starter-claude", f.repo, f.home),
    f.repo,
    f.home,
  );
  f.write(file, '{"hooks":{"later":true}}');
  expect(() => undoActivation(f.db, run.id!)).toThrow("preserve your edits");
  expect(readFileSync(file, "utf8")).toBe('{"hooks":{"later":true}}');
  expect(existsSync(join(f.home, ".claude/skills/pr-writing"))).toBe(true);
  expect((catalogState(f.db).activations[0] as any).status).toBe("applied");
});

test("an interrupted apply can recover from its durable snapshots after reopening the catalog", () => {
  const f = fixture(),
    review = prepareActivation(f.db, "starter-claude", f.repo, f.home);
  const run = applyActivation(f.db, review, f.repo, f.home);
  // Simulate a crash during Undo after one link has already been removed.
  rmSync(join(f.home, ".claude/skills/pr-writing"));
  f.db
    .query("UPDATE activation_runs SET status='undoing' WHERE id=?")
    .run(run.id!);
  const reopened = openCatalog(join(f.base, "data/catalog.sqlite3"));
  try {
    expect(() =>
      applyActivation(
        reopened,
        prepareActivation(reopened, "starter-codex", f.repo, f.home),
        f.repo,
        f.home,
      ),
    ).toThrow("Recover interrupted");
    undoActivation(reopened, run.id!);
    expect(existsSync(join(f.home, ".claude/skills/diagnosing-bugs"))).toBe(
      false,
    );
    expect(
      JSON.parse(readFileSync(join(f.home, ".claude/settings.json"), "utf8"))
        .skillOverrides["diagnosing-bugs"],
    ).toBe("off");
    expect((catalogState(reopened).activations[0] as any).status).toBe(
      "undone",
    );
  } finally {
    reopened.close();
  }
});

test("HTTP Apply requires a one-use server preview and same-origin headers; backups never enter responses", async () => {
  const f = fixture(),
    handler = createHandler(f.db, f.repo, f.home),
    origin = "http://127.0.0.1:4317";
  const post = (path: string, body: any, source = origin) =>
    handler(
      new Request(origin + path, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Skill-Catalog": "1",
          Origin: source,
        },
        body: JSON.stringify(body),
      }),
    );
  expect(
    (await post("/api/apply", { profile_id: "starter-claude" })).status,
  ).toBe(409);
  const plan = await (
    await handler(new Request(origin + "/api/plan?profile=starter-claude"))
  ).json();
  expect(JSON.stringify(plan)).not.toContain('"content":');
  expect(
    (
      await post(
        "/api/apply",
        { review_id: plan.review_id },
        "https://other.example",
      )
    ).status,
  ).toBe(403);
  const result = await (
    await post("/api/apply", { review_id: plan.review_id })
  ).json();
  expect(result.status).toBe("applied");
  expect((await post("/api/apply", { review_id: plan.review_id })).status).toBe(
    409,
  );
  const state = await (
    await handler(new Request(origin + "/api/catalog"))
  ).json();
  expect(state.activations[0].journal).toBeUndefined();
  expect(
    (await post("/api/undo", { id: result.id }, "https://other.example"))
      .status,
  ).toBe(403);
  expect((await post("/api/undo", { id: result.id })).status).toBe(200);
  expect((await post("/api/undo", { id: result.id })).status).toBe(400);
});

test("private proxy accepts only its configured origin and preserves write protections", async () => {
  const f = fixture();
  const origin = "http://cabinet.example.ts.net:4317";
  const handler = createHandler(f.db, f.repo, f.home, origin);
  expect((await handler(new Request(origin + "/api/catalog"))).status).toBe(
    200,
  );
  for (const other of [
    "http://cabinet.example.ts.net:4318",
    "https://cabinet.example.ts.net:4317",
    "http://attacker.example:4317",
  ])
    expect((await handler(new Request(other + "/api/catalog"))).status).toBe(
      403,
    );
  const write = (requestOrigin: string, catalogHeader = "1") =>
    handler(
      new Request(origin + "/api/profile", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: requestOrigin,
          "X-Skill-Catalog": catalogHeader,
        },
        body: JSON.stringify({
          name: "Mobile",
          agent: "claude",
          scope: "global",
          skill_ids: [],
        }),
      }),
    );
  expect((await write("http://attacker.example")).status).toBe(403);
  expect((await write(origin, "")).status).toBe(403);
  expect((await write(origin)).status).toBe(200);
  expect(() => createHandler(f.db, f.repo, f.home, origin + "/path")).toThrow();
  expect(() => createHandler(f.db, f.repo, f.home, "*")).toThrow();
});

test("HTTPS proxy uses the forwarded protocol only for its exact configured host", async () => {
  const f = fixture(),
    origin = "https://cabinet.example.ts.net";
  const handler = createHandler(f.db, f.repo, f.home, origin);
  const get = (url: string, proto = "") =>
    handler(
      new Request(url + "/api/catalog", {
        headers: { "X-Forwarded-Proto": proto },
      }),
    );
  expect((await get("http://cabinet.example.ts.net", "https")).status).toBe(
    200,
  );
  expect((await get("http://cabinet.example.ts.net")).status).toBe(403);
  expect((await get("http://cabinet.example.ts.net", "http")).status).toBe(403);
  expect(
    (await get("http://cabinet.example.ts.net:4317", "https")).status,
  ).toBe(403);
  expect((await get("http://other.example", "https")).status).toBe(403);
  const post = (source: string, catalogHeader = "1") =>
    handler(
      new Request("http://cabinet.example.ts.net/api/apply", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: source,
          "X-Skill-Catalog": catalogHeader,
          "X-Forwarded-Proto": "https",
        },
        body: '{"review_id":"invalid"}',
      }),
    );
  expect((await post(origin)).status).toBe(409);
  expect((await post("http://cabinet.example.ts.net")).status).toBe(403);
  expect((await post("https://other.example")).status).toBe(403);
  expect((await post(origin, "")).status).toBe(403);
  const local = createHandler(f.db, f.repo, f.home);
  expect(
    (
      await local(
        new Request("http://cabinet.example.ts.net/api/catalog", {
          headers: { "X-Forwarded-Proto": "https" },
        }),
      )
    ).status,
  ).toBe(403);
});
