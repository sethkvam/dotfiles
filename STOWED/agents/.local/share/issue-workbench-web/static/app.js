"use strict";

const state = { csrf: "", view: "all", issueState: "open", query: "", selected: null, syncId: null, stale: true, dispatchEnabled: false, preview: null };
const byId = (id) => document.getElementById(id);

function element(tag, text, className) {
  const node = document.createElement(tag);
  if (text !== undefined && text !== null) node.textContent = String(text);
  if (className) node.className = className;
  return node;
}

function externalLink(label, url, className = "") {
  const node = element("a", label, className);
  node.href = url;
  node.rel = "noreferrer";
  return node;
}

async function request(path, options = {}) {
  const response = await fetch(path, options);
  const payload = await response.json();
  if (!response.ok) throw new Error(payload.error || `Request failed (${response.status})`);
  return payload;
}

function showError(message) {
  const banner = byId("banner");
  banner.textContent = message;
  banner.hidden = false;
}

function clearError() { byId("banner").hidden = true; }

async function loadState() {
  clearError();
  const params = new URLSearchParams({ view: state.view, issue_state: state.issueState, q: state.query });
  const payload = await request(`/api/state?${params}`);
  state.syncId = payload.current_sync_run_id;
  state.stale = payload.stale;
  state.dispatchEnabled = payload.dispatch_enabled;
  byId("github-issues").href = payload.repository_url;
  const latest = payload.latest_sync;
  byId("freshness").textContent = latest ? `Last sync: ${latest.status} · ${latest.finished_at || latest.started_at}` : "Not synced";
  if (payload.stale) showError(latest?.error_text ? `Cached snapshot is stale: ${latest.error_text}` : "No successful snapshot. Sync before review or dispatch.");
  renderIssues(payload.issues);
  if (state.selected && payload.issues.some((item) => item.number === state.selected)) await loadIssue(state.selected);
}

function renderIssues(issues) {
  const list = byId("issues");
  list.replaceChildren();
  for (const issue of issues) {
    const item = element("li");
    const button = element("button", null, `issue-card${state.selected === issue.number ? " selected" : ""}`);
    button.type = "button";
    button.append(element("strong", `#${issue.number} ${issue.title}`));
    const meta = element("div");
    if (issue.canonical_label) meta.append(element("span", issue.canonical_label, "pill"));
    if (issue.label_warning) meta.append(element("span", "label warning", "pill warning"));
    if (issue.has_open_pr) meta.append(element("span", "open PR", "pill"));
    meta.append(element("small", ` ${issue.state.toLowerCase()} · ${issue.updated_at}`));
    button.append(meta);
    button.addEventListener("click", () => loadIssue(issue.number));
    item.append(button);
    list.append(item);
  }
  if (!issues.length) list.append(element("li", "No issues match this view.", "empty-state"));
}

function metadata(entries) {
  const list = element("dl", null, "metadata");
  for (const [label, value] of entries) {
    const group = element("div");
    group.append(element("dt", label), element("dd", value || "—"));
    list.append(group);
  }
  return list;
}

async function loadIssue(number) {
  const issue = await request(`/api/issues/${number}`);
  state.selected = number;
  const root = element("div", null, "detail-inner");
  const heading = element("div", null, "detail-heading");
  const title = element("div");
  title.append(element("p", `Issue #${issue.number}`, "eyebrow"), element("h2", issue.title));
  heading.append(title, externalLink("Open issue", issue.issue_url, "button secondary"));
  root.append(heading);
  root.append(metadata([["State", issue.state], ["Author", issue.author_login], ["Updated", issue.updated_at], ["Canonical label", issue.canonical_label || "warning"]]));
  const labels = element("p");
  for (const label of issue.labels) labels.append(element("span", label, "pill"));
  root.append(labels);
  if (issue.label_warning) root.append(element("p", issue.label_warning, "banner warning"));
  root.append(element("h3", "Issue body"), element("pre", issue.body_markdown || "(empty)", "content"));
  root.append(element("h3", `Comments (${issue.comments.length})`));
  for (const comment of issue.comments) {
    const card = element("article", null, "comment");
    const header = element("header");
    header.append(element("strong", `${comment.author_login} · ${comment.created_at}`), externalLink("Open comment", comment.comment_url));
    card.append(header, element("pre", comment.body_markdown || "(empty)", "content"));
    root.append(card);
  }
  const implementation = element("section", null, "implementation");
  implementation.append(element("h3", "Implementation state"));
  if (issue.pull_requests.length) {
    for (const pr of issue.pull_requests) implementation.append(externalLink(`#${pr.number} ${pr.is_draft ? "draft" : "open"}: ${pr.title}`, pr.url));
  } else implementation.append(element("p", "No linked open PR observed."));
  if (issue.dispatch) {
    implementation.append(metadata([["Handoff", issue.dispatch.status], ["Branch", issue.dispatch.branch_name], ["Worktree", issue.dispatch.worktree_path], ["Prompt packet", issue.dispatch.prompt_path]]));
    if (issue.dispatch.error_text) implementation.append(element("p", issue.dispatch.error_text, "error"));
  } else implementation.append(element("p", "No local handoff recorded."));
  const preview = element("button", "Preview operator handoff");
  preview.type = "button";
  preview.disabled = !state.dispatchEnabled || !state.syncId || state.stale || Boolean(issue.label_warning) || issue.canonical_label !== "ready-for-agent" || issue.state !== "OPEN" || issue.pull_requests.length > 0 || ["preflighting", "awaiting_operator"].includes(issue.dispatch?.status);
  preview.addEventListener("click", openPreview);
  implementation.append(preview);
  if (!state.dispatchEnabled) implementation.append(element("p", "Dispatch is disabled. Restart with --enable-dispatch to allow local handoff creation.", "fine-print"));
  root.append(implementation);
  byId("detail").replaceChildren(root);
  await loadStateListOnly();
}

async function loadStateListOnly() {
  const params = new URLSearchParams({ view: state.view, issue_state: state.issueState, q: state.query });
  const payload = await request(`/api/state?${params}`);
  renderIssues(payload.issues);
}

async function openPreview() {
  state.preview = await request(`/api/issues/${state.selected}/dispatch-preview`);
  byId("preview-branch").textContent = state.preview.branch_name;
  byId("preview-prompt").textContent = state.preview.prompt;
  byId("confirmation-label").textContent = `Type ${state.preview.confirmation_text}`;
  byId("confirmation").value = "";
  byId("confirmed").checked = false;
  const reason = byId("preview-reason");
  reason.hidden = state.preview.eligible;
  reason.textContent = state.preview.reason || "";
  byId("dispatch").disabled = !state.preview.eligible;
  byId("dispatch-dialog").showModal();
}

async function createHandoff() {
  if (!state.preview) return;
  const button = byId("dispatch");
  button.disabled = true;
  try {
    const payload = await request("/api/dispatches", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-CSRF-Token": state.csrf },
      body: JSON.stringify({
        issue_number: state.preview.issue_number,
        expected_sync_run_id: state.syncId,
        confirmed: byId("confirmed").checked,
        confirmation: byId("confirmation").value,
      }),
    });
    byId("dispatch-dialog").close();
    window.alert(`${payload.operator_action}\n\nWorktree: ${payload.worktree_path}\nPrompt: ${payload.prompt_path}`);
    await loadIssue(state.selected);
  } catch (error) {
    showError(error.message);
    button.disabled = false;
  }
}

async function sync() {
  const button = byId("sync");
  button.disabled = true;
  try {
    await request("/api/sync", { method: "POST", headers: { "Content-Type": "application/json", "X-CSRF-Token": state.csrf }, body: "{}" });
    await loadState();
  } catch (error) { showError(error.message); }
  finally { button.disabled = false; }
}

async function initialize() {
  try {
    const config = await request("/api/config");
    state.csrf = config.csrf_token;
    state.dispatchEnabled = config.dispatch_enabled;
    byId("github-issues").href = config.repository_url;
    byId("sync").addEventListener("click", sync);
    byId("dispatch").addEventListener("click", createHandoff);
    byId("issue-state").addEventListener("change", async () => {
      state.issueState = byId("issue-state").value;
      await loadState();
    });
    for (const button of document.querySelectorAll("[data-view]")) button.addEventListener("click", async () => {
      state.view = button.dataset.view;
      document.querySelectorAll("[data-view]").forEach((item) => item.classList.toggle("active", item === button));
      await loadState();
    });
    let timer;
    byId("search").addEventListener("input", () => {
      clearTimeout(timer);
      timer = setTimeout(async () => { state.query = byId("search").value; await loadState(); }, 180);
    });
    await loadState();
  } catch (error) { showError(error.message); }
}

initialize();
