"use strict";

const state = {
  config: null, items: [], item: null, requestId: null, dirty: false, busy: false,
  review: null, reviewOpening: 0, confirmedItems: new Map(), receiptVersion: 0, savingItem: null,
  refreshTimer: null, refreshRunning: false, refreshWanted: false, refreshReady: false, lifecycle: 0, requests: 0,
  capturePayload: null, listVersion: 0, detailVersion: 0, previewVersion: 0, preview: null, delivery: null,
};
const $ = id => document.getElementById(id);
function node(tag, text, className) {
  const element = document.createElement(tag);
  if (text !== undefined && text !== null) element.textContent = String(text);
  if (className) element.className = className;
  return element;
}
function notice(text = "", error = false) {
  $("notice").textContent = text;
  $("notice").hidden = !text;
  $("notice").className = `notice${error ? " error" : ""}`;
}
function connection(online) { $("connection").textContent = online ? "Connected" : "Disconnected"; }
function validLink(url) {
  try { return ["http:", "https:"].includes(new URL(url).protocol); }
  catch (_) { return false; }
}
function links(urls, title = "", notes = "") {
  const group = node("div", null, "links");
  for (const url of urls || []) {
    if (!validLink(url)) continue;
    const card = node("div", null, "link-card");
    if (title) card.append(node("strong", title));
    card.append(node("span", new URL(url).hostname, "link-domain"));
    if (notes) card.append(node("p", notes.slice(0, 180), "link-excerpt"));
    const link = node("a", url);
    link.href = url;
    link.target = "_blank";
    link.rel = "noopener noreferrer";
    card.append(link);
    group.append(card);
  }
  return group;
}
async function request(path, payload, refreshToken = true) {
  ++state.requests;
  clearTimeout(state.refreshTimer);
  try { return await sendRequest(path, payload, refreshToken); }
  finally { --state.requests; scheduleRefresh(); }
}
async function sendRequest(path, payload, refreshToken) {
  let response;
  try {
    response = await fetch(path, {
      cache: "no-store", method: payload === undefined ? "GET" : "POST",
      headers: payload === undefined ? {} : {
        "Content-Type": "application/json", "X-CSRF-Token": state.config?.csrf_token || "",
      },
      body: payload === undefined ? undefined : JSON.stringify(payload),
    });
  } catch (_) {
    connection(false);
    throw new Error("Connection lost. Keep this page open and retry when the Mac is available.");
  }
  let data;
  try { data = await response.json(); }
  catch (_) { throw new Error("Invalid server response; check the receipt before retrying."); }
  // A process restart changes CSRF. This rejection occurs before a mutation.
  if (response.status === 403 && payload !== undefined && refreshToken && data.error === "Request verification failed") {
    await refreshConfig();
    return request(path, payload, false);
  }
  if (!response.ok) {
    const error = new Error(data.error || `Request failed (${response.status})`);
    error.status = response.status;
    throw error;
  }
  connection(true);
  return data;
}
async function refreshConfig(current = () => true) {
  const config = await request("/api/config");
  if (!current()) return;
  state.config = config;
  $("backup").textContent = state.config.last_backup ? `Last backup: ${state.config.last_backup}` : "No successful backup recorded";
}
function button(text, action, secondary = false) {
  const element = node("button", text, secondary ? "secondary" : "");
  element.type = "button";
  element.onclick = action;
  return element;
}
function permitNavigation() {
  if (state.busy) return false;
  return !state.dirty || window.confirm("Discard unsaved changes and leave this draft?");
}
function showDetail() {
  const opening = !$("detail-pane").classList.contains("visible");
  $("detail-pane").classList.add("visible");
  $("list-pane").classList.add("hidden");
  if (opening && window.matchMedia("(max-width:760px)").matches) window.scrollTo(0, 0);
}
function showList() {
  if (state.busy) return;
  $("detail-pane").classList.remove("visible");
  $("list-pane").classList.remove("hidden");
}
function setBusy(value) {
  state.busy = value;
  const fields = $("editor-fields");
  if (fields) fields.disabled = value;
  $("new-item").disabled = value;
  $("review-start").disabled = value;
  scheduleRefresh();
}
// Receipt ordering protects only reads started before a confirmation. Item revisions
// are edit preconditions, not a clock: an operator restore may lower them.
function confirmItem(item) {
  state.confirmedItems.set(item.id, {item, version: ++state.receiptVersion});
  ++state.listVersion;
}
function receiptForRead(item, started) {
  const receipt = state.confirmedItems.get(item.id);
  return receipt && receipt.version > started ? {...item, ...receipt.item} : item;
}
function scheduleRefresh() {
  clearTimeout(state.refreshTimer);
  if (!state.refreshReady || document.hidden || state.requests || state.busy || state.refreshRunning) return;
  state.refreshTimer = setTimeout(refreshVisible, state.refreshWanted ? 0 : 5000);
}
function detailCanRefresh() {
  return state.item && !state.dirty && !state.busy && !state.review?.pending.has(state.item.id)
    && !$("review-dialog").open && !$("preview-dialog").open
    && !$("detail").contains(document.activeElement);
}
async function refreshVisible() {
  if (document.hidden || state.refreshRunning || state.requests || state.busy) { scheduleRefresh(); return; }
  state.refreshRunning = true;
  state.refreshWanted = false;
  const lifecycle = state.lifecycle;
  const current = () => lifecycle === state.lifecycle && !document.hidden && !state.busy && !state.requests;
  try {
    await refreshConfig(current);
    if (!current()) return;
    await loadItems(current);
    if (!current() || !detailCanRefresh()) return;
    const id = state.item.id, version = ++state.detailVersion, receipts = state.receiptVersion;
    const item = await request(`/api/items/${encodeURIComponent(id)}`);
    if (!current() || version !== state.detailVersion || state.item?.id !== id || !detailCanRefresh()
        || receipts !== state.receiptVersion) return;
    if (JSON.stringify(item) !== JSON.stringify(state.item)) {
      state.item = item;
      renderEditor(item, false);
    }
  } catch (error) { if (current()) notice(error.message, true); }
  finally { state.refreshRunning = false; scheduleRefresh(); }
}
function refreshLifecycle() {
  ++state.lifecycle;
  state.refreshWanted = !document.hidden;
  scheduleRefresh();
}
async function loadItems(current = () => true) {
  // Event handlers pass an Event; explicit refreshes pass an ownership check.
  if (typeof current !== "function") current = () => true;
  const version = ++state.listVersion;
  const query = new URLSearchParams({q: $("search").value, state: $("state").value, workflow: $("workflow").value});
  try {
    const data = await request(`/api/items?${query}`);
    if (version !== state.listVersion || !current()) return;
    state.items = data.items;
    renderList();
  } catch (error) {
    if (version === state.listVersion && current()) notice(error.message, true);
  }
}
function renderList() {
  const list = $("items");
  const rows = new Map([...list.children].map(row => [row.dataset.itemId, row]));
  const keep = new Set();
  for (const [index, item] of state.items.entries()) {
    let row = rows.get(item.id);
    if (!row) {
      row = node("li"); row.dataset.itemId = item.id;
      row.append(button("", () => loadItem(item.id)));
    }
    const select = row.firstElementChild;
    select.className = `item-button${state.item?.id === item.id ? " selected" : ""}`;
    const content = JSON.stringify([item.title, item.workflow, item.state, item.labels]);
    if (row.dataset.content !== content) {
      select.replaceChildren(node("strong", item.title), node("span", `${item.workflow} · ${item.state}`, "meta"));
      for (const label of item.labels) select.append(node("span", label, "tag"));
      row.dataset.content = content;
    }
    keep.add(row);
    if (list.children[index] !== row) list.insertBefore(row, list.children[index] || null);
  }
  for (const row of [...list.children]) if (!keep.has(row)) row.remove();
  if (!state.items.length) list.append(node("li", "No items match this view.", "empty"));
}
async function loadItem(id, discardCheck = true) {
  if (discardCheck && !permitNavigation()) return;
  const version = ++state.detailVersion, receipts = state.receiptVersion;
  setBusy(true);
  try {
    let item = await request(`/api/items/${encodeURIComponent(id)}`);
    item = receiptForRead(item, receipts);
    if (version !== state.detailVersion) return;
    state.item = item;
    state.requestId = null;
    state.dirty = false;
    notice();
    renderEditor(item);
    renderList();
  } catch (error) { if (version === state.detailVersion) notice(error.message, true); }
  finally { if (version === state.detailVersion) setBusy(false); }
}
function field(parent, label, id, value, type = "input") {
  const wrap = node("label", null, "field");
  const control = node(type);
  control.id = id;
  control.value = value || "";
  control.autocomplete = "off";
  if (id === "edit-title") control.maxLength = 240;
  if (id === "edit-notes") control.maxLength = 32000;
  control.oninput = () => { state.dirty = true; };
  wrap.append(node("span", label), control);
  parent.append(wrap);
  return control;
}
function newItem() {
  if (!permitNavigation()) return;
  ++state.detailVersion;
  state.item = null;
  state.requestId = crypto.randomUUID();
  state.capturePayload = null;
  state.dirty = false;
  renderEditor({title: "", notes: "", workflow: "inbox", labels: [], urls: []});
}
function renderEditor(item, reveal = true) {
  const root = node("div", null, "detail");
  const back = button("← Back to list", showList, true);
  back.classList.add("back");
  root.append(back, node("h2", item.id ? item.title : "Add item"));
  if (item.id) root.append(node("p", `${item.state} · revision ${item.revision} · ${item.id}`, "meta"));
  const fields = node("fieldset");
  fields.id = "editor-fields";
  fields.disabled = state.busy;
  field(fields, "Title", "edit-title", item.title);
  field(fields, "Notes", "edit-notes", item.notes, "textarea");
  const workflow = field(fields, "Workflow", "edit-workflow", "", "select");
  for (const value of ["inbox", "explore", "implement"]) {
    const option = node("option", value);
    option.value = value;
    option.selected = value === item.workflow;
    workflow.append(option);
  }
  field(fields, "Labels (comma separated)", "edit-labels", item.labels.join(", "));
  field(fields, "HTTP(S) links (one per line)", "edit-urls", item.urls.join("\n"), "textarea");
  const actions = node("div", null, "actions");
  actions.append(button(item.id ? "Save changes" : "Save item", save));
  if (item.id) {
    if (item.state !== "promoted") {
      actions.append(button(item.state === "active" ? "Complete" : "Reopen", () => save(item.state === "active" ? "done" : "active"), true));
      if (item.state !== "archived") actions.append(button("Archive", () => save("archived"), true));
    }
    if (item.state === "active" || item.deliveries?.length) actions.append(button(item.deliveries?.length ? "View promotion" : "Promote", openPromotion));
    actions.append(button("Reload saved item", () => loadItem(item.id), true));
  }
  fields.append(actions);
  root.append(fields);
  if (item.urls.length) root.append(node("h3", "Saved links"), links(item.urls, item.title, item.notes));
  if (item.external_url) root.append(node("h3", "External receipt"), links([item.external_url]));
  for (const delivery of item.deliveries || []) {
    root.append(node("p", `Promotion: ${delivery.repository} · ${delivery.status}`, "meta"));
    if (delivery.external_url) root.append(links([delivery.external_url]));
  }
  $("detail").className = "";
  $("detail").replaceChildren(root);
  if (reveal) showDetail();
}
function values() {
  return {
    title: $("edit-title").value, notes: $("edit-notes").value, workflow: $("edit-workflow").value,
    labels: $("edit-labels").value.split(",").map(value => value.trim()).filter(Boolean),
    urls: $("edit-urls").value.split("\n").map(value => value.trim()).filter(Boolean),
  };
}
async function save(nextState) {
  if (state.busy) return;
  if (state.review?.pending.has(state.item?.id)) {
    notice("Confirm the pending review save before editing this item.", true); return;
  }
  const draft = values();
  if (!draft.title.trim() || draft.urls.some(url => !validLink(url))) {
    notice("Enter a title and use HTTP(S) links.", true);
    return;
  }
  const item = state.item;
  state.savingItem = item?.id || null;
  notice("Saving…");
  setBusy(true);
  try {
    let saved;
    if (item) {
      if (typeof nextState === "string") draft.state = nextState;
      saved = await request(`/api/items/${encodeURIComponent(item.id)}/edit`, {revision: item.revision, changes: draft});
    } else {
      state.capturePayload ||= {request_id: state.requestId, ...draft};
      saved = await request("/api/items", state.capturePayload);
    }
    const changedAfterUncertainCapture = !item && ["title", "notes", "workflow", "labels", "urls"].some(key => JSON.stringify(draft[key]) !== JSON.stringify(saved[key]));
    confirmItem(saved);
    state.capturePayload = null;
    state.requestId = null;
    state.item = {...saved, deliveries: item?.deliveries || []};
    if (changedAfterUncertainCapture) {
      renderEditor({...state.item, ...draft});
      state.dirty = true;
      notice(`Original capture saved · ${saved.id}. Your newer edits remain unsaved; save them when ready.`);
    } else {
      state.dirty = false;
      notice(`Saved · ${saved.id}`);
      renderEditor(state.item);
    }
    await loadItems();
  } catch (error) { notice(`Save failed; your draft remains here. ${error.message}`, true); }
  finally { state.savingItem = null; setBusy(false); }
}
function exactPreview(delivery) {
  return Object.fromEntries(["item_id", "revision", "repository", "title", "body", "labels", "operation_id"].map(key => [key, delivery[key]]));
}
function displayPromotion() {
  const preview = state.preview, delivery = state.delivery;
  $("preview").replaceChildren(node("p", `Repository: ${preview.repository}`), node("p", `Title: ${preview.title}`), node("p", `Labels: ${preview.labels.join(", ")}`), node("pre", preview.body));
  $("delivery-status").replaceChildren();
  $("delivery-status").hidden = !delivery;
  if (delivery) {
    $("delivery-status").append(node("p", `Status: ${delivery.status}${delivery.error_category ? " · " + delivery.error_category : ""}`));
    if (delivery.external_url) $("delivery-status").append(links([delivery.external_url]));
    if (delivery.status === "needs-reconciliation" || delivery.status === "sending") $("delivery-status").append(node("p", "Retry checks GitHub for the operation marker. An unresolved result stays here for operator review."));
  }
  $("publish").hidden = Boolean(delivery);
  $("publish").disabled = false;
  $("retry").hidden = !delivery || delivery.status === "succeeded";
  $("retry").disabled = false;
}
async function loadPreview() {
  const version = ++state.previewVersion;
  state.preview = null;
  state.delivery = null;
  $("confirm-publish").checked = false;
  $("publish").disabled = true;
  $("retry").hidden = true;
  $("preview-error").hidden = true;
  $("preview").replaceChildren(node("p", "Loading exact draft…"));
  $("delivery-status").hidden = true;
  const repository = $("preview-repository").value;
  try {
    const existing = state.item.deliveries?.find(delivery => delivery.repository === repository);
    const preview = existing ? exactPreview(existing) : await request(`/api/items/${encodeURIComponent(state.item.id)}/preview`, {revision: state.item.revision, repository});
    if (version !== state.previewVersion) return;
    state.preview = preview;
    state.delivery = existing || null;
    displayPromotion();
  } catch (error) {
    if (version === state.previewVersion) {
      $("preview-error").textContent = error.message;
      $("preview-error").hidden = false;
    }
  }
}
async function openPromotion() {
  if (state.busy) return;
  if (state.dirty) { notice("Save or reload your edits before reviewing a promotion.", true); return; }
  const repositories = [...new Set([...(state.item.deliveries || []).map(value => value.repository), ...(state.config.repositories || [])])];
  if (!repositories.length) { notice("Promotion is disabled. Configure and verify a repository first.", true); return; }
  const selector = $("preview-repository");
  selector.replaceChildren();
  for (const repo of repositories) { const option = node("option", repo); option.value = repo; selector.append(option); }
  $("preview-dialog").showModal();
  await loadPreview();
}
async function publish(retry = false) {
  if (state.busy || !state.preview) return;
  if (!$("confirm-publish").checked) {
    $("preview-error").textContent = "Review the exact draft and check the publication confirmation.";
    $("preview-error").hidden = false;
    return;
  }
  setBusy(true);
  $("publish").disabled = true;
  $("retry").disabled = true;
  $("preview-repository").disabled = true;
  try {
    const delivery = retry
      ? await request(`/api/promotions/${encodeURIComponent(state.delivery.operation_id)}/retry`, {confirmed: true})
      : await request("/api/promotions", {confirmed: true, preview: state.preview});
    state.delivery = delivery;
    $("confirm-publish").checked = false;
    displayPromotion();
    state.item = await request(`/api/items/${encodeURIComponent(state.item.id)}`);
    renderEditor(state.item);
    await loadItems();
    notice(delivery.status === "succeeded" ? "Published; external receipt saved." : `Promotion: ${delivery.status}`);
  } catch (error) {
    $("preview-error").textContent = error.message;
    $("preview-error").hidden = false;
  } finally {
    setBusy(false);
    $("publish").disabled = false;
    $("retry").disabled = false;
    $("preview-repository").disabled = false;
  }
}
async function openReview(fresh = false) {
  if (!permitNavigation()) return;
  if (fresh && state.review?.pending.size) return;
  const dialog = $("review-dialog");
  if (!dialog.open) dialog.showModal();
  if (state.review && !fresh) { renderReview(); return; }
  const version = ++state.reviewOpening;
  $("review-content").replaceChildren(node("p", "Finding the ten oldest inbox items…"));
  $("review-status").textContent = "Loading review";
  try {
    const data = await request("/api/items?state=active&workflow=inbox");
    if (version !== state.reviewOpening) return;
    state.review = new InboxReview(data.items);
    renderReview();
  } catch (error) { $("review-status").textContent = error.message; }
}

function reviewMessage(session, message, error = false) {
  session.message = message; session.error = error;
  if (state.review === session) renderReview();
}

function renderReview() {
  const session = state.review;
  if (!session || !$("review-dialog").open) return;
  const root = $("review-content");
  root.replaceChildren();
  const status = $("review-status");
  status.textContent = session.message;
  status.className = session.error ? "error" : "muted";
  const progress = node("p", `${session.results.size} of ${session.ids.length} reviewed · ${session.savedCount} saved · ${session.skippedCount} skipped`, "review-progress");
  progress.id = "review-progress";
  root.append(progress);
  const meter = node("progress");
  meter.max = Math.max(1, session.ids.length); meter.value = session.results.size;
  meter.setAttribute("aria-label", "Review progress");
  root.append(meter);
  const item = session.current;
  if (item) {
    const content = node("section", null, "review-item");
    content.dataset.itemId = item.id;
    content.setAttribute("aria-busy", String(Boolean(session.pending.get(item.id)?.active)));
    content.append(node("p", `Item ${session.position + 1} of ${session.ids.length}`, "eyebrow"), node("h3", item.title));
    content.append(node("p", `${item.workflow} · ${item.state}`, "meta"));
    if (item.notes) content.append(node("p", item.notes, "review-notes"));
    for (const label of item.labels) content.append(node("span", label, "tag"));
    if (item.urls.length) content.append(links(item.urls, item.title, item.notes));
    const actions = node("div", null, "actions");
    for (const [label, outcome, key] of [["Explore", "explore", "E"], ["Implement", "implement", "I"], ["Archive", "archive", "A"]]) {
      const control = button(label, () => sendReview(session, session.begin(item.id, outcome)));
      control.title = `${label} (${key})`;
      control.disabled = session.pending.has(item.id) || session.reloadRequired.has(item.id) || item.state !== "active"
        || (outcome !== "archive" && item.workflow === outcome);
      actions.append(control);
    }
    const skip = button("Skip", () => { session.skip(item.id); renderReview(); }, true);
    skip.title = "Leave this item unchanged (S)";
    skip.disabled = session.pending.has(item.id);
    actions.append(skip);
    content.append(actions);
    if (session.reloadRequired.has(item.id)) content.append(button("Reload item", () => reloadReviewItem(session, item.id), true));
    root.append(content);
  } else {
    root.append(node("h3", session.complete ? (session.ids.length ? "Review complete" : "Your inbox is clear") : "End of this queue"));
    if (!session.complete) root.append(button("Return to remaining items", () => { session.remaining(); renderReview(); }, true));
    const restart = button("Start a new review", () => openReview(true), true);
    restart.disabled = session.pending.size > 0;
    root.append(restart);
  }
  const navigation = node("div", null, "review-navigation");
  const previous = button("Previous", () => { session.move(-1); renderReview(); }, true);
  previous.disabled = session.position <= 0;
  const next = button("Next", () => { session.move(1); renderReview(); }, true);
  next.disabled = session.position >= session.ids.length - 1;
  navigation.append(previous, next);
  root.append(navigation);
  if (session.undo) {
    const undo = button(`Undo: ${session.undo.title}`, () => sendReview(session, session.beginUndo()), true);
    undo.id = "review-undo";
    undo.disabled = session.undo.blocked || session.pending.has(session.undo.id);
    root.append(undo);
  }
  for (const operation of session.pending.values()) {
    const row = node("div", null, "review-pending");
    row.append(node("p", `${session.items.get(operation.id)?.title}: ${operation.active ? "Saving…" : "Awaiting confirmation"}`));
    if (!operation.active) row.append(button("Retry save", () => sendReview(session, operation), true));
    root.append(row);
  }
  root.append(node("p", "E Explore · I Implement · A Archive · S Skip · U Undo · ← → Navigate. Implement only classifies the item.", "review-help"));
}

async function sendReview(session, operation) {
  if (!operation || operation.active) return;
  if (state.savingItem === operation.id) {
    session.pending.delete(operation.id);
    reviewMessage(session, "Wait for the editor save to finish before reviewing this item.", true);
    return;
  }
  if (!(state.config?.capabilities || []).includes("edit-receipts-v1")) {
    session.pending.delete(operation.id);
    reviewMessage(session, "Update the Mac inbox service to support confirmed review saves.", true);
    return;
  }
  operation.active = true;
  reviewMessage(session, "Saving…");
  try {
    const saved = await request(`/api/items/${encodeURIComponent(operation.id)}/edit`, {
      request_id: operation.request_id, revision: operation.revision, changes: operation.changes,
    });
    session.confirm(operation, saved);
    confirmItem(saved);
    if (state.item?.id === saved.id && !state.dirty && !$("preview-dialog").open
        && !$("detail").contains(document.activeElement)) {
      state.item = {...state.item, ...saved};
      renderEditor(state.item);
    }
    await loadItems();
  } catch (error) { session.fail(operation, error); }
  finally { if (state.review === session) renderReview(); }
}

async function reloadReviewItem(session, id) {
  if (session.pending.has(id)) return;
  try {
    const item = await request(`/api/items/${encodeURIComponent(id)}`);
    if (session.pending.has(id)) return;
    session.replace(item);
    session.reloadRequired.delete(id);
    reviewMessage(session, "Latest saved item loaded. Review it before choosing again.");
  } catch (error) { reviewMessage(session, error.message, true); }
}

function reviewKeyboard(event) {
  if (!$("review-dialog").open || !state.review || event.defaultPrevented || event.repeat
      || event.metaKey || event.ctrlKey || event.altKey || event.shiftKey
      || event.target.closest("input, textarea, select, [contenteditable=true]")) return;
  const session = state.review;
  const key = event.key.toLowerCase();
  if (["arrowleft", "arrowright"].includes(key)) {
    event.preventDefault(); session.move(key === "arrowleft" ? -1 : 1); renderReview();
  } else if (key === "u") {
    event.preventDefault(); sendReview(session, session.beginUndo());
  } else if (key === "s" && session.current) {
    event.preventDefault(); session.skip(session.current.id); renderReview();
  } else {
    const outcome = {e: "explore", i: "implement", a: "archive"}[key];
    if (outcome && session.current) { event.preventDefault(); sendReview(session, session.begin(session.current.id, outcome)); }
  }
}

async function initialize() {
  $("new-item").onclick = newItem;
  $("review-start").onclick = () => openReview();
  $("review-close").onclick = () => $("review-dialog").close();
  document.addEventListener("keydown", reviewKeyboard);
  $("publish").onclick = () => publish(false);
  $("retry").onclick = () => publish(true);
  $("preview-repository").onchange = loadPreview;
  $("preview-dialog").addEventListener("cancel", event => { if (state.busy) event.preventDefault(); });
  $("preview-dialog").querySelector("form").onsubmit = event => { if (state.busy) event.preventDefault(); };
  for (const id of ["state", "workflow"]) $(id).onchange = loadItems;
  let timer;
  $("search").oninput = () => { clearTimeout(timer); timer = setTimeout(loadItems, 180); };
  window.addEventListener("beforeunload", event => { if (state.dirty || state.review?.pending.size) { event.preventDefault(); event.returnValue = ""; } });
  document.addEventListener("visibilitychange", refreshLifecycle);
  window.addEventListener("pageshow", refreshLifecycle);
  state.refreshReady = true;
  await refreshVisible();
}
initialize();
