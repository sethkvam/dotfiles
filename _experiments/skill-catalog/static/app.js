const $ = (selector) => document.querySelector(selector);
const esc = (value) =>
  String(value ?? "").replace(
    /[&<>"']/g,
    (c) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[
        c
      ],
  );
let state,
  profileId,
  selected = new Set(),
  filter = "group",
  groupId = "starter",
  detailId = null,
  dirty = false,
  plan,
  groupEditing,
  toastTimer,
  installs = new Map(),
  upstream = new Map();
const AGENTS = { claude: "Claude Code", codex: "Codex" };
const CUSTOMIZATION = {
  custom: "Custom",
  modified: "Modified",
  upstream: "Upstream copy",
  unverified: "Upstream · unverified",
  provider: "Provider",
  unknown: "Provenance unknown",
};
const profile = () => state.profiles.find((p) => p.id === profileId);
const skill = (id) => state.skills.find((s) => s.id === id);
const tilde = (path) =>
  state.home && path.startsWith(state.home + "/")
    ? "~" + path.slice(state.home.length)
    : path;
const place = (scope) =>
  scope === "global" ? "Global" : scope.split("/").pop() || scope;
const plural = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;
async function api(path, data) {
  let response;
  try {
    response = await fetch(
      path,
      data === undefined
        ? {}
        : {
            method: "POST",
            headers: {
              "Content-Type": "application/json",
              "X-Skill-Catalog": "1",
            },
            body: JSON.stringify(data),
          },
    );
  } catch {
    throw new Error(
      "Could not reach the local server. Check that Skill cabinet is running, then try again.",
    );
  }
  let result;
  try {
    result = await response.json();
  } catch {
    throw new Error(
      "The local server returned an unreadable response. Try again.",
    );
  }
  if (!response.ok)
    throw new Error(result.error || "Request failed. Try again.");
  return result;
}
function toast(message, error = false) {
  $("#status").textContent = message;
  $("#status").className = `show${error ? " error" : ""}`;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(
    () => ($("#status").className = ""),
    error ? 12000 : 5000,
  );
}
function clearFormError(form) {
  const message = form.querySelector(".form-error");
  if (!message) return;
  message.hidden = true;
  message.textContent = "";
  for (const input of form.querySelectorAll('[aria-invalid="true"]')) {
    input.removeAttribute("aria-invalid");
    const descriptions = (input.getAttribute("aria-describedby") || "")
      .split(" ")
      .filter((id) => id && id !== message.id);
    if (descriptions.length)
      input.setAttribute("aria-describedby", descriptions.join(" "));
    else input.removeAttribute("aria-describedby");
  }
}
function showFormError(form, error) {
  const message = form.querySelector(".form-error");
  const projectError =
    form.id === "profile-form" && /^Project /.test(error.message);
  message.textContent = projectError
    ? "Choose an existing project directory using its full absolute path, then try again."
    : /try again/i.test(error.message)
      ? error.message
      : `${error.message.replace(/[.!?]$/, "")}. Review this form and try again.`;
  message.hidden = false;
  if (projectError) {
    const input = form.elements.project_path;
    input.setAttribute("aria-invalid", "true");
    input.setAttribute("aria-describedby", message.id);
    input.focus();
  } else {
    message.tabIndex = -1;
    message.focus();
  }
}
function guard(fn) {
  return async (...args) => {
    // Capture currentTarget before awaiting: it is cleared after dispatch.
    const form =
      args[0]?.currentTarget instanceof HTMLFormElement
        ? args[0].currentTarget
        : null;
    const submit = form?.querySelector(
      'button[type="submit"], button:not([type])',
    );
    const label = submit?.textContent;
    if (form) {
      args[0].preventDefault();
      if (form.getAttribute("aria-busy") === "true") return;
      clearFormError(form);
      form.setAttribute("aria-busy", "true");
      if (submit) {
        submit.disabled = true;
        submit.textContent = submit.dataset.busyLabel || "Saving…";
      }
    }
    try {
      await fn(...args);
    } catch (error) {
      if (form) showFormError(form, error);
      else toast(error.message, true);
    } finally {
      if (form) form.setAttribute("aria-busy", "false");
      if (submit) {
        submit.disabled = false;
        submit.textContent = label;
      }
    }
  };
}
async function load(keepSelection = false) {
  state = await api("/api/catalog");
  installs = new Map();
  for (const e of state.exposures)
    installs.set(e.skill_id, [...(installs.get(e.skill_id) || []), e]);
  upstream = new Map(state.upstream.map((u) => [u.skill_id, u]));
  profileId =
    profileId && state.profiles.some((p) => p.id === profileId)
      ? profileId
      : "starter-claude";
  if (!profile()) profileId = state.profiles[0]?.id;
  if (!keepSelection) {
    selected = new Set(
      state.profile_skills
        .filter((s) => s.profile_id === profileId)
        .map((s) => s.skill_id),
    );
    dirty = false;
  }
  render();
  $(".collection").setAttribute("aria-busy", "false");
}
function visibleSkills() {
  const query = $("#search").value.toLowerCase().trim(),
    author = $("#author").value,
    origin = $("#origin").value,
    agent = $("#agent").value,
    location = $("#location").value,
    status = $("#status-filter").value;
  const members = new Set(
    state.group_skills
      .filter((s) => s.group_id === groupId)
      .map((s) => s.skill_id),
  );
  return state.skills.filter(
    (s) =>
      s.available &&
      (filter === "all" ||
        (filter === "local" && !s.external) ||
        (filter === "external" && s.external) ||
        (filter === "group" && members.has(s.id))) &&
      (!query ||
        [s.name, s.description, s.author, s.source]
          .join(" ")
          .toLowerCase()
          .includes(query)) &&
      (!author || (s.author || "Unknown") === author) &&
      (!origin || s.origin === origin) &&
      (!agent ||
        (agent === "none"
          ? !installs.has(s.id)
          : (installs.get(s.id) || []).some((e) => e.agent === agent))) &&
      (!location ||
        (installs.get(s.id) || []).some((e) => e.scope === location)) &&
      (!status ||
        (status === "update"
          ? upstream.get(s.id)?.state === "update"
          : s.customization === status)),
  );
}
function showInstalled(agent, location) {
  filter = "all";
  groupId = null;
  $("#agent").value = agent;
  $("#location").value = location;
  renderList();
  renderNav();
}
function agentBadges(id) {
  const rows = installs.get(id) || [];
  return Object.entries(AGENTS)
    .map(([agent, label]) => {
      const mine = rows.filter((e) => e.agent === agent);
      if (!mine.length) return "";
      const global = mine.some((e) => e.scope === "global");
      const projects = new Set(
        mine.filter((e) => e.scope !== "global").map((e) => e.scope),
      ).size;
      const off = mine.every((e) => e.state === "off");
      const where = projects
        ? ` · ${global ? "global + " : ""}${plural(projects, "project")}`
        : "";
      return `<span class="origin-badge agent-badge${off ? " off" : ""}">${esc(label + where + (off ? " · off" : ""))}</span>`;
    })
    .join("");
}
function latestNote(s) {
  const u = upstream.get(s.id);
  if (!u) return "";
  if (u.state === "update") {
    const latest = u.latest_version
      ? "v" + u.latest_version
      : u.latest_revision
        ? u.latest_revision.slice(0, 7)
        : "upstream";
    return `<br><small class="update-note">Latest ${esc(latest)}${u.latest_date ? " · " + esc(u.latest_date.slice(0, 10)) : ""}</small>`;
  }
  return `<br><small>${u.state === "current" ? "Up to date" : u.state === "error" ? "Update check failed" : "Latest unknown"}</small>`;
}
function latestDetail(s) {
  const u = upstream.get(s.id);
  if (!u)
    return s.customization === "custom"
      ? "Custom skill; there is no upstream to check."
      : s.external
        ? "The provider manages updates."
        : !["upstream", "modified", "unverified"].includes(s.customization)
          ? "No upstream source is recorded."
          : state.updates_checked_at
            ? "Not checked since this skill last changed. Use Check for updates."
            : "Not checked yet. Use Check for updates.";
  const label = {
    current: "Up to date",
    update: "Update available",
    unknown: "Unknown",
    error: "Check failed",
  }[u.state];
  const revision =
    u.latest_revision && /^[\w.-]+\/[\w.-]+$/.test(s.source || "")
      ? `<a href="https://github.com/${esc(s.source)}/commit/${esc(u.latest_revision)}" target="_blank" rel="noreferrer">revision ${esc(u.latest_revision.slice(0, 12))}</a>`
      : "";
  const latest = [
    u.latest_version && esc("v" + u.latest_version),
    revision,
    u.latest_date && esc(new Date(u.latest_date).toLocaleDateString()),
  ].filter(Boolean);
  return `<strong>${label}</strong>${latest.length ? " · " + latest.join(" · ") : ""}<br><span class="muted">${esc(u.basis)} Checked ${esc(new Date(u.checked_at).toLocaleString())}.</span>${u.state === "update" && s.customization === "modified" ? '<br><span class="muted">This copy has local edits; merge upstream changes by hand.</span>' : ""}`;
}
function render() {
  const available = state.skills.filter((s) => s.available);
  $("#total").textContent = available.length;
  $("#local-count").textContent = available.filter((s) => !s.external).length;
  $("#external-count").textContent = available.filter((s) => s.external).length;
  $("#groups").innerHTML = state.groups
    .map(
      (g) =>
        `<button class="nav" aria-pressed="false" data-group="${esc(g.id)}">${esc(g.name)}<span>${state.group_skills.filter((s) => s.group_id === g.id && skill(s.skill_id)?.available).length}</span></button>`,
    )
    .join("");
  for (const button of $("#groups").querySelectorAll("button"))
    button.onclick = () => {
      filter = "group";
      groupId = button.dataset.group;
      renderList();
      renderNav();
    };
  const installedCount = (match) =>
    available.filter((s) => (installs.get(s.id) || []).some(match)).length;
  $("#agents-nav").innerHTML = Object.entries(AGENTS)
    .map(
      ([agent, label]) =>
        `<button class="nav" aria-pressed="false" data-agent="${agent}">${label}<span>${installedCount((e) => e.agent === agent)}</span></button>`,
    )
    .join("");
  const scopes = [
    "global",
    ...[...new Set(state.exposures.map((e) => e.scope))]
      .filter((scope) => scope !== "global")
      .sort((a, b) => place(a).localeCompare(place(b))),
  ];
  $("#locations").innerHTML = scopes
    .map(
      (scope) =>
        `<button class="nav" aria-pressed="false" data-location="${esc(scope)}" title="${esc(scope === "global" ? "User-wide skill folders and plugins" : tilde(scope))}">${esc(place(scope))}<span>${installedCount((e) => e.scope === scope)}</span></button>`,
    )
    .join("");
  for (const button of $("#agents-nav").querySelectorAll("button"))
    button.onclick = () => showInstalled(button.dataset.agent, "");
  for (const button of $("#locations").querySelectorAll("button"))
    button.onclick = () => showInstalled("", button.dataset.location);
  const locationValue = $("#location").value;
  $("#location").innerHTML =
    '<option value="">All locations</option>' +
    scopes
      .map(
        (scope) =>
          `<option value="${esc(scope)}">${esc(scope === "global" ? "Global" : tilde(scope))}</option>`,
      )
      .join("");
  $("#location").value = scopes.includes(locationValue) ? locationValue : "";
  $("#scan-time").textContent =
    `Scanned ${new Date(state.scanned_at).toLocaleString()}`;
  $("#updates-time").textContent = state.updates_checked_at
    ? `Updates checked ${new Date(state.updates_checked_at).toLocaleString()}`
    : "Updates not checked yet";
  $("#profile").innerHTML = state.profiles
    .map(
      (p) =>
        `<option value="${esc(p.id)}" ${p.id === profileId ? "selected" : ""}>${esc(p.name)}</option>`,
    )
    .join("");
  const authorValue = $("#author").value,
    originValue = $("#origin").value;
  $("#author").innerHTML =
    '<option value="">All authors</option>' +
    [...new Set(available.map((s) => s.author || "Unknown"))]
      .sort()
      .map((a) => `<option>${esc(a)}</option>`)
      .join("");
  $("#author").value = authorValue;
  $("#origin").innerHTML =
    '<option value="">All sources</option>' +
    [...new Set(available.map((s) => s.origin))]
      .sort()
      .map((o) => `<option>${esc(o)}</option>`)
      .join("");
  $("#origin").value = originValue;
  renderProfile();
  renderList();
  renderNav();
  if (detailId)
    showDetail(detailId).catch((error) => toast(error.message, true));
}
function renderNav() {
  const agent = $("#agent").value,
    location = $("#location").value;
  for (const button of document.querySelectorAll(".sidebar .nav")) {
    const data = button.dataset;
    const active = data.group
      ? filter === "group" && groupId === data.group
      : data.agent
        ? filter === "all" && agent === data.agent && !location
        : data.location
          ? filter === "all" && location === data.location && !agent
          : filter === button.id &&
            (button.id !== "all" || (!agent && !location));
    button.classList.toggle("active", active);
    button.setAttribute("aria-pressed", String(active));
  }
}
function renderProfile() {
  const p = profile();
  $("#target").textContent = `${p.agent} · ${p.scope}`;
  $("#selected-count").textContent =
    `${selected.size} selected${dirty ? " · unsaved" : ""}`;
  $("#profile-path").textContent =
    p.scope === "project" ? p.project_path : "User-wide working set";
  $("#save-profile").disabled = !dirty;
  const runs = state.activations || [];
  $("#activation-runs").innerHTML = runs.length
    ? runs
        .map(
          (run) =>
            `<div class="activation-run"><div><strong>${esc(run.profile_name)}</strong><span>${esc(run.agent)} · ${esc(run.scope)} · ${esc(run.status.replaceAll("_", " "))} · ${esc(new Date(run.created_at).toLocaleString())}</span><code>${esc(run.settings_file)}</code></div>${["applied", "applying", "undoing", "recovery_required"].includes(run.status) ? `<button data-undo="${esc(run.id)}" aria-label="Undo apply of ${esc(run.profile_name)}">Undo</button>` : ""}</div>`,
        )
        .join("")
    : '<p class="muted">No profiles have been applied from this cabinet yet.</p>';
  for (const button of document.querySelectorAll("[data-undo]"))
    button.onclick = () => undoRun(button.dataset.undo, button);
}
function renderList() {
  const focused = $("#skills").contains(document.activeElement)
    ? document.activeElement
    : null;
  const focusSelector = focused?.dataset.detail
    ? `[data-detail="${CSS.escape(focused.dataset.detail)}"]`
    : focused?.dataset.id
      ? `input[data-id="${CSS.escape(focused.dataset.id)}"]`
      : null;
  const group = state.groups.find((g) => g.id === groupId),
    rows = visibleSkills(),
    agent = AGENTS[$("#agent").value],
    location = $("#location").value;
  const installed = filter === "all" && !!(agent || location);
  $("#collection-title").textContent =
    filter === "group"
      ? group?.name
      : filter === "local"
        ? "Shareable local skills"
        : filter === "external"
          ? "Managed by providers"
          : installed
            ? [
                agent && `Installed for ${agent}`,
                location &&
                  (location === "global"
                    ? "Global"
                    : `Project · ${place(location)}`),
              ]
                .filter(Boolean)
                .join(" · ")
            : "All skills";
  $("#collection-description").textContent =
    filter === "group"
      ? `${group.description} (${group.basis})`
      : filter === "external"
        ? "Provider-managed skills are inspectable here. Their provider controls activation."
        : installed
          ? location && location !== "global"
            ? `Skills in ${tilde(location)}, with each agent's visibility state.`
            : location === "global"
              ? "User-wide skill folders and installed plugins, available in every project."
              : "Skills this agent can discover globally or in a project, with their visibility state."
          : "Browse the collection and choose what belongs in your working set.";
  $("#result-count").textContent = `${rows.length} skills`;
  $("#edit-group").hidden = filter !== "group";
  $("#skills").innerHTML =
    rows
      .map(
        (s) =>
          `<div data-skill="${s.id}" class="skill-row ${selected.has(s.id) ? "chosen" : ""} ${detailId === s.id ? "open" : ""}">${s.external ? '<div class="skill-check"><span class="managed" title="Provider managed">↗</span></div>' : `<label class="skill-check"><input type="checkbox" data-id="${s.id}" aria-label="Include ${esc(s.name)} from ${esc(s.source || s.origin)}" ${selected.has(s.id) ? "checked" : ""}></label>`}<button class="skill-link" data-detail="${s.id}" aria-controls="detail" aria-expanded="${detailId === s.id}"><span class="skill-name">${esc(s.name)}</span><span class="skill-description">${esc(s.description)}</span><span class="badges"><span class="origin-badge">${esc(s.origin)}</span>${s.customization === "provider" ? "" : `<span class="origin-badge custom-${esc(s.customization)}" title="${esc(s.customization_basis)}">${esc(CUSTOMIZATION[s.customization] || s.customization)}</span>`}${agentBadges(s.id)}${upstream.get(s.id)?.state === "update" ? '<span class="origin-badge update-badge">Update available</span>' : ""}</span></button><div class="provenance">${esc(s.author || "Unknown author")}<br><small>${esc(s.version ? "v" + s.version : s.package_version ? "package " + s.package_version : s.revision ? "rev " + s.revision.slice(0, 8) : "Version undeclared")}</small>${latestNote(s)}<br><small>${esc(s.updated_at ? s.updated_at.slice(0, 10) : "Update unknown")}</small></div></div>`,
      )
      .join("") ||
    '<div class="empty"><p>No skills match this collection and its filters.</p><button id="reset-filters">Browse all skills</button></div>';
  if ($("#reset-filters"))
    $("#reset-filters").onclick = () => {
      $("#search").value = $("#author").value = $("#origin").value = "";
      filter = "all";
      groupId = null;
      renderNav();
      renderList();
      $("#search").focus();
    };
  for (const check of $("#skills").querySelectorAll("input"))
    check.onchange = () => {
      check.checked
        ? selected.add(check.dataset.id)
        : selected.delete(check.dataset.id);
      dirty = true;
      renderProfile();
      check.closest(".skill-row").classList.toggle("chosen", check.checked);
    };
  for (const button of $("#skills").querySelectorAll("[data-detail]"))
    button.onclick = guard(() => showDetail(button.dataset.detail));
  if (focusSelector)
    $("#skills").querySelector(focusSelector)?.focus({ preventScroll: true });
}
async function showDetail(id) {
  const moveFocus =
    $("#detail").contains(document.activeElement) ||
    (window.matchMedia("(max-width: 950px)").matches &&
      document.activeElement?.matches("[data-detail]"));
  detailId = id;
  $("#detail").setAttribute("aria-busy", "true");
  const loading = document.createElement("p");
  loading.className = "muted detail-loading";
  loading.textContent = "Loading skill details…";
  $("#detail .detail-loading")?.remove();
  $("#detail").prepend(loading);
  let s;
  try {
    s = await api("/api/skill?id=" + encodeURIComponent(id));
  } catch (error) {
    if (detailId === id) {
      loading.textContent =
        "Could not load these details. Choose the skill again to retry.";
      loading.setAttribute("role", "alert");
    }
    throw error;
  } finally {
    if (detailId === id) $("#detail").setAttribute("aria-busy", "false");
  }
  if (detailId !== id) return;
  const exposures = state.exposures.filter((e) => e.skill_id === id),
    groups = state.groups.filter((g) =>
      state.group_skills.some((m) => m.group_id === g.id && m.skill_id === id),
    );
  const relations = state.relationships.filter(
    (r) => r.from_id === id || r.to_id === id,
  );
  $("#detail").innerHTML =
    `<button id="back-to-collection" class="back-to-collection">Back to collection ↑</button><div class="section-label">${esc(s.external ? "PROVIDER MANAGED" : "SKILL DETAILS")}</div><h2 class="detail-title" tabindex="-1">${esc(s.name)}</h2><p class="detail-desc">${esc(s.description)}</p><section class="detail-section"><h3>Provenance</h3><dl><dt>Author / owner</dt><dd>${esc(s.author || "Unknown")} <span class="muted">· ${esc(s.author_basis)}</span></dd><dt>Source</dt><dd>${s.source_url ? `<a href="${esc(s.source_url)}" target="_blank" rel="noreferrer">${esc(s.source)}</a>` : esc(s.origin)}</dd><dt>Last local update</dt><dd>${esc(s.updated_at ? new Date(s.updated_at).toLocaleString() : "Unknown")}<br><span class="muted">${esc(s.updated_basis)}</span></dd><dt>SKILL.md SHA256</dt><dd><code>${esc(s.content_hash)}</code></dd><dt>Canonical path</dt><dd><code>${esc(s.path)}</code></dd></dl></section><section class="detail-section"><h3>Version and updates</h3><dl><dt>Installed</dt><dd>${esc([s.version && "v" + s.version, s.package_version && "package " + s.package_version, s.revision && "revision " + s.revision.slice(0, 12)].filter(Boolean).join(" · ") || "No version or revision recorded")}</dd><dt>Local changes</dt><dd><span class="origin-badge custom-${esc(s.customization)}">${esc(CUSTOMIZATION[s.customization] || s.customization)}</span><br><span class="muted">${esc(s.customization_basis)}</span></dd><dt>Latest upstream</dt><dd>${latestDetail(s)}</dd>${upstream.get(id)?.latest_release ? `<dt>Latest repository release</dt><dd>${esc(upstream.get(id).latest_release)} <span class="muted">· a release can include changes outside this skill</span></dd>` : ""}</dl></section><section class="detail-section"><h3>Installed for</h3>${Object.entries(
      AGENTS,
    )
      .map(([agent, label]) => {
        const mine = exposures.filter((e) => e.agent === agent);
        return `<p><strong>${label}</strong>${mine.length ? mine.map((e) => `<br><span class="pill">${esc(place(e.scope))} · ${esc(e.state)}</span> <code>${esc(tilde(e.path))}</code>`).join("") : " · not installed"}</p>`;
      })
      .join(
        "",
      )}${s.origin === "plugin cache" && !exposures.length ? "<p>Cached plugin files; Codex's configuration does not list this plugin.</p>" : ""}<p class="muted">Filesystem and settings evidence; session loading is unverified.</p></section><section class="detail-section"><h3>Groups</h3>${groups.map((g) => `<span class="pill">${esc(g.name)}</span>`).join("") || "<p>No group assigned.</p>"}</section><section class="detail-section"><h3>Connected skills</h3>${
      relations
        .map((r, i) => {
          const other = skill(r.from_id === id ? r.to_id : r.from_id);
          return `<button class="related" data-related="${esc(other.id)}">${esc(other.name)}<span>${esc(r.kind)} · ${r.from_id === id ? "outgoing" : "incoming"}</span><span>${esc(r.evidence)}</span></button>${r.kind !== "mentions" ? `<button class="relation-remove" data-remove="${i}">Remove relationship</button>` : ""}`;
        })
        .join("") || "<p>No explicit connections found.</p>"
    }<details><summary>Add a relationship</summary><form class="relation-form" id="relation-form"><label>Related skill<select name="to_id" aria-label="Related skill">${state.skills
      .filter((o) => o.available && o.id !== id && !o.external)
      .map(
        (o) =>
          `<option value="${o.id}">${esc(o.name)} · ${esc(o.source || o.origin)}</option>`,
      )
      .join(
        "",
      )}</select></label><label>Relationship type<select name="kind" aria-label="Relationship type"><option value="complements">Complements</option><option value="alternative">Alternative</option><option value="requires">Requires</option></select></label><label>Reason (required)<input name="evidence" required placeholder="Why they belong together" aria-label="Relationship reason"></label><p id="relation-form-error" class="form-error" role="alert" hidden></p><button type="submit">Add connection</button></form></details></section><section class="detail-section"><details><summary>Read SKILL.md instructions</summary><pre>${esc(s.body)}</pre></details><details><summary>Frontmatter metadata</summary><pre>${esc(JSON.stringify(JSON.parse(s.frontmatter), null, 2))}</pre></details></section>`;
  for (const button of $("#detail").querySelectorAll("[data-related]"))
    button.onclick = guard(() => showDetail(button.dataset.related));
  for (const button of $("#detail").querySelectorAll("[data-remove]"))
    button.onclick = guard(async () => {
      await api("/api/relationship", {
        ...relations[Number(button.dataset.remove)],
        remove: true,
      });
      await load(true);
      toast("Relationship removed.");
    });
  $("#relation-form").addEventListener("input", () =>
    clearFormError($("#relation-form")),
  );
  $("#relation-form").onsubmit = guard(async (event) => {
    event.preventDefault();
    await api("/api/relationship", {
      from_id: id,
      ...Object.fromEntries(new FormData(event.target)),
    });
    await load(true);
    toast("Relationship saved.");
  });
  $("#back-to-collection").onclick = () => {
    const row = $("#skills").querySelector(`[data-detail="${CSS.escape(id)}"]`);
    (row || $("#search")).focus({ preventScroll: true });
    (row || $(".collection")).scrollIntoView({ block: "center" });
  };
  for (const row of $("#skills").querySelectorAll("[data-skill]")) {
    const open = row.dataset.skill === id;
    row.classList.toggle("open", open);
    row
      .querySelector("[data-detail]")
      .setAttribute("aria-expanded", String(open));
  }
  if (moveFocus) {
    $("#detail .detail-title").focus({ preventScroll: true });
    $("#detail").scrollIntoView({ block: "start" });
  }
}
async function saveCurrent() {
  const fromSaveButton = document.activeElement === $("#save-profile");
  const p = profile();
  await api("/api/profile", { ...p, skill_ids: [...selected] });
  dirty = false;
  await load(true);
  if (
    fromSaveButton &&
    (document.activeElement === document.body ||
      document.activeElement === $("#save-profile"))
  )
    $("#preview").focus({ preventScroll: true });
  toast("Selections saved. Agent settings are unchanged.");
}
$("#save-profile").onclick = guard(saveCurrent);
$("#profile").onchange = (event) => {
  if (dirty && !confirm("Discard unsaved selections in this working set?")) {
    event.target.value = profileId;
    return;
  }
  profileId = event.target.value;
  selected = new Set(
    state.profile_skills
      .filter((s) => s.profile_id === profileId)
      .map((s) => s.skill_id),
  );
  dirty = false;
  renderProfile();
  renderList();
};
for (const id of ["all", "local", "external"])
  $("#" + id).onclick = () => {
    filter = id;
    groupId = null;
    if (id === "all") $("#agent").value = $("#location").value = "";
    renderList();
    renderNav();
  };
for (const id of ["search", "author", "origin"])
  $("#" + id).addEventListener(
    id === "search" ? "input" : "change",
    renderList,
  );
for (const id of ["agent", "location", "status-filter"])
  $("#" + id).addEventListener("change", () => {
    renderList();
    renderNav();
  });
$("#check-updates").onclick = guard(async () => {
  const button = $("#check-updates");
  button.disabled = true;
  button.textContent = "Checking…";
  try {
    const result = await api("/api/updates", {});
    await load(true);
    toast(
      `Checked ${plural(result.checked, "skill")} in ${result.elapsed_seconds}s: ${plural(result.updates, "update")} available${result.errors ? `; ${result.errors} could not be checked (details in the browser console)` : ""}.`,
      result.errors > 0,
    );
    if (result.warnings.length) console.warn(result.warnings);
  } finally {
    button.disabled = false;
    button.textContent = "Check for updates";
  }
});
$("#edit-locations").onclick = () => {
  clearFormError($("#locations-form"));
  $("#locations-form [name=roots]").value = state.project_roots
    .map(tilde)
    .join("\n");
  $("#locations-found").innerHTML =
    state.projects
      .map(
        (p) =>
          `<li><code>${esc(tilde(p.path))}</code> <span class="muted">${esc(p.sources.join(", "))}</span></li>`,
      )
      .join("") || '<li class="muted">No project skill folders found yet.</li>';
  $("#locations-dialog").showModal();
};
$("#locations-form").onsubmit = guard(async () => {
  const roots = $("#locations-form [name=roots]")
    .value.split("\n")
    .map((line) => line.trim())
    .filter(Boolean);
  const result = await api("/api/locations", { roots });
  await load(true);
  $("#locations-dialog").close();
  toast(
    `Scanned ${plural(result.skills, "skill")} in ${result.elapsed_seconds}s and found ${plural(state.projects.length, "project")} with skills.`,
  );
});
$("#select-visible").onclick = () => {
  for (const s of visibleSkills()) if (!s.external) selected.add(s.id);
  dirty = true;
  renderProfile();
  renderList();
};
$("#clear-visible").onclick = () => {
  for (const s of visibleSkills()) selected.delete(s.id);
  dirty = true;
  renderProfile();
  renderList();
};
$("#rescan").onclick = guard(async () => {
  const button = $("#rescan");
  button.disabled = true;
  button.textContent = "Scanning…";
  try {
    const result = await api("/api/scan", {});
    await load(true);
    toast(
      `Scanned ${result.skills} skills in ${result.elapsed_seconds}s.${result.warnings.length ? " " + result.warnings.length + " warnings; see console." : ""}`,
    );
    if (result.warnings.length) console.warn(result.warnings);
  } finally {
    button.disabled = false;
    button.textContent = "Rescan skills";
  }
});
$("#new-profile").onclick = () => {
  clearFormError($("#profile-form"));
  $("#profile-dialog").showModal();
};
$("#profile-form [name=scope]").onchange = (event) => {
  $("#project-field").hidden = event.target.value !== "project";
  $("#profile-form [name=project_path]").required =
    event.target.value === "project";
  clearFormError($("#profile-form"));
};
$("#profile-form").onsubmit = guard(async (event) => {
  event.preventDefault();
  const data = Object.fromEntries(new FormData(event.target));
  const result = await api("/api/profile", {
    ...data,
    skill_ids: data.copy ? [...selected] : [],
  });
  profileId = result.id;
  await load();
  $("#profile-dialog").close();
  event.target.reset();
  $("#project-field").hidden = true;
  $("#profile-form [name=project_path]").required = false;
  toast("Working set created.");
});
function openGroup(id = null) {
  clearFormError($("#group-form"));
  groupEditing = id;
  const g = state.groups.find((g) => g.id === id);
  const members = id
    ? new Set(
        state.group_skills
          .filter((m) => m.group_id === id)
          .map((m) => m.skill_id),
      )
    : selected;
  $("#group-dialog-title").textContent = id ? "Edit group" : "Create a group";
  $("#group-form [name=name]").value = g?.name || "";
  $("#group-form [name=description]").value = g?.description || "";
  $("#group-members-note").textContent =
    "Choose the skills that belong together. Group membership is separate from activation.";
  $("#group-members").innerHTML = state.skills
    .filter((s) => s.available && !s.external)
    .map(
      (s) =>
        `<label><input type="checkbox" value="${s.id}" ${members.has(s.id) ? "checked" : ""}>${esc(s.name)}</label>`,
    )
    .join("");
  $("#group-dialog").showModal();
}
$("#new-group").onclick = () => openGroup();
$("#edit-group").onclick = () => openGroup(groupId);
$("#group-form").onsubmit = guard(async (event) => {
  event.preventDefault();
  const data = Object.fromEntries(new FormData(event.target));
  const result = await api("/api/group", {
    ...data,
    ...(groupEditing ? { id: groupEditing } : {}),
    skill_ids: [...$("#group-members").querySelectorAll("input:checked")].map(
      (i) => i.value,
    ),
  });
  groupId = result.id;
  filter = "group";
  await load(true);
  $("#group-dialog").close();
  toast("Group saved.");
});
for (const button of document.querySelectorAll("dialog .close"))
  button.onclick = () => button.closest("dialog").close();
$("#plan-dialog").addEventListener("close", () =>
  $("#preview").focus({ preventScroll: true }),
);
$("#preview").onclick = guard(async () => {
  const button = $("#preview"),
    label = button.innerHTML;
  button.disabled = true;
  button.textContent = "Preparing preview…";
  try {
    if (dirty) await saveCurrent();
    plan = await api("/api/plan?profile=" + encodeURIComponent(profileId));
    $("#apply-error").hidden = true;
    $("#apply-result").hidden = true;
    $("#apply-plan").textContent = "Apply profile";
    $("#apply-plan").disabled = !!plan.blockers.length || !plan.change_count;
    $("#plan-title").textContent = plan.profile.name;
    $("#plan-content").innerHTML =
      `<div class="plan-message">${plan.blockers.length ? "Apply blocked · review the items below" : plan.change_count ? `${plan.change_count} file changes ready for review` : "This profile already matches the files on disk"} · ${plan.links.length} new links</div><p class="muted">Apply sets the complete local working set for ${esc(plan.profile.agent)} · ${esc(plan.profile.scope)}. ${plan.settings.filter((s) => s.enabled === false || s.state === "off").length} exposed local skills or paths are set to off; ${plan.settings.filter((s) => s.enabled === true || s.state === "on").length} are set to on. Backups stay in this cabinet for Undo.</p>${plan.blockers.map((b) => `<p class="plan-message blocker">${esc(b)}</p>`).join("")}${plan.warnings.map((w) => `<p class="plan-message warning">${esc(w)}</p>`).join("")}<h3>Proposed skill links</h3>${plan.links.length ? `<div class="plan-links">${plan.links.map((l) => `<div><code>${esc(l.target)}</code><span>↳ ${esc(l.source)}</span></div>`).join("")}</div>` : '<p class="muted">Selected skills already have observed exposure.</p>'}<h3>Settings to merge</h3><p class="muted"><code>${esc(plan.settings_file)}</code></p><pre>${esc(plan.fragment || "No settings changes proposed.")}</pre><h3>Review notes</h3><ul>${plan.notes.map((n) => `<li>${esc(n)}</li>`).join("")}</ul>`;
    $("#plan-dialog").showModal();
  } finally {
    button.disabled = false;
    button.innerHTML = label;
  }
});
$("#plan-dialog").addEventListener("cancel", (event) => {
  if ($("#plan-dialog").getAttribute("aria-busy") === "true")
    event.preventDefault();
});
$("#apply-plan").onclick = async () => {
  if (!plan?.review_id || $("#apply-plan").disabled) return;
  const dialog = $("#plan-dialog"),
    button = $("#apply-plan");
  dialog.setAttribute("aria-busy", "true");
  for (const control of dialog.querySelectorAll("button"))
    control.disabled = true;
  button.textContent = "Applying…";
  $("#apply-error").hidden = true;
  let applied = false;
  try {
    const result = await api("/api/apply", { review_id: plan.review_id });
    applied = true;
    button.textContent =
      result.status === "applied" ? "Applied" : "Already matches";
    const instruction =
      plan.profile.agent === "codex"
        ? "Restart Codex to load the changed settings."
        : "Check /skills in a fresh Claude session.";
    $("#apply-result").textContent =
      result.status === "applied"
        ? `Profile applied. ${instruction} Undo is available under Apply history and undo.`
        : result.message;
    $("#apply-result").hidden = false;
    $("#plan-content .plan-message").textContent =
      result.status === "applied"
        ? "Profile applied"
        : "Profile already matches";
    $("#plan-content ul li").textContent =
      result.status === "applied"
        ? "These reviewed changes have been applied. Undo is available in Apply history."
        : "No file changes were needed.";
    await load(true);
  } catch (error) {
    $("#apply-error").textContent = applied
      ? `Profile applied, but the collection could not refresh. Reload the cabinet to see Apply history. ${error.message}`
      : `${error.message} Close this preview and preview again to retry.`;
    $("#apply-error").hidden = false;
    $("#apply-error").focus();
    button.textContent = applied ? "Applied" : "Preview again to retry";
  } finally {
    plan.review_id = null;
    dialog.setAttribute("aria-busy", "false");
    for (const control of dialog.querySelectorAll("button"))
      control.disabled = false;
    button.disabled = true;
    if (applied && $("#apply-error").hidden) $("#apply-result").focus();
  }
};
async function undoRun(id, button) {
  if (button.disabled) return;
  const message = $("#undo-error");
  message.hidden = true;
  const controls = [...document.querySelectorAll("[data-undo]")];
  for (const control of controls) control.disabled = true;
  button.textContent = "Undoing…";
  let undone = false;
  try {
    await api("/api/undo", { id });
    undone = true;
    await load(true);
    toast(
      "Apply undone. Restart or refresh the agent to load the restored settings.",
    );
    $("#activation-history summary").focus();
  } catch (error) {
    message.textContent = undone
      ? `Apply undone, but the collection could not refresh. Reload the cabinet. ${error.message}`
      : error.message;
    message.hidden = false;
    message.tabIndex = -1;
    message.focus();
    button.textContent = undone ? "Undone" : "Undo";
  } finally {
    for (const control of controls) control.disabled = false;
    if (undone) button.disabled = true;
  }
}
$("#download-plan").onclick = () => {
  const a = document.createElement("a"),
    url = URL.createObjectURL(
      new Blob([JSON.stringify(plan, null, 2)], { type: "application/json" }),
    );
  a.href = url;
  a.download = "skill-profile-plan.json";
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
};
window.addEventListener("beforeunload", (event) => {
  if (dirty) {
    event.preventDefault();
    event.returnValue = "";
  }
});
for (const form of document.querySelectorAll("form"))
  form.addEventListener("input", () => clearFormError(form));
function start(event) {
  const retrying = event?.currentTarget?.id === "retry-load";
  const controls = [
    ...document.querySelectorAll(
      "header button, .sidebar button, main button, main input, main select",
    ),
  ];
  for (const control of controls) control.disabled = true;
  $(".collection").setAttribute("aria-busy", "true");
  $("#skills").innerHTML =
    '<p class="empty">Loading your skill collection…</p>';
  return load()
    .then(() => {
      for (const control of controls) control.disabled = false;
      renderProfile();
      if (retrying) {
        $("#search").focus();
        toast("Skill collection loaded.");
      }
      if (state.warnings.length)
        toast(
          `Scan completed with ${state.warnings.length} warnings. Details are in the browser console.`,
          true,
        );
      if (state.warnings.length) console.warn(state.warnings);
    })
    .catch((error) => {
      $(".collection").setAttribute("aria-busy", "false");
      $("#skills").innerHTML =
        '<div class="empty"><p role="alert">Could not load the skill collection. Check that the local server is running, then try again.</p><button id="retry-load">Try again</button></div>';
      $("#retry-load").onclick = start;
      if (retrying) $("#retry-load").focus();
      toast(error.message, true);
    });
}
start();
