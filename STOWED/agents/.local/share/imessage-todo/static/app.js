"use strict";

const state = {
  config: null, items: [], item: null, requestId: null, dirty: false, busy: false,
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
function links(urls) {
  const group = node("div", null, "links");
  for (const url of urls || []) {
    if (!validLink(url)) continue;
    const link = node("a", url);
    link.href = url;
    link.target = "_blank";
    link.rel = "noopener noreferrer";
    group.append(link);
  }
  return group;
}
async function request(path, payload, refreshToken = true) {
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
  if (!response.ok) throw new Error(data.error || `Request failed (${response.status})`);
  connection(true);
  return data;
}
async function refreshConfig() {
  state.config = await request("/api/config");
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
}
async function loadItems() {
  const version = ++state.listVersion;
  const query = new URLSearchParams({q: $("search").value, state: $("state").value, workflow: $("workflow").value});
  try {
    const data = await request(`/api/items?${query}`);
    if (version !== state.listVersion) return;
    state.items = data.items;
    renderList();
  } catch (error) {
    if (version === state.listVersion) notice(error.message, true);
  }
}
function renderList() {
  const list = $("items");
  list.replaceChildren();
  if (!state.items.length) list.append(node("li", "No items match this view.", "empty"));
  for (const item of state.items) {
    const row = node("li");
    const select = button("", () => loadItem(item.id));
    select.className = `item-button${state.item?.id === item.id ? " selected" : ""}`;
    select.append(node("strong", item.title), node("span", `${item.workflow} · ${item.state}`, "meta"));
    for (const label of item.labels) select.append(node("span", label, "tag"));
    row.append(select);
    list.append(row);
  }
}
async function loadItem(id, discardCheck = true) {
  if (discardCheck && !permitNavigation()) return;
  const version = ++state.detailVersion;
  setBusy(true);
  try {
    const item = await request(`/api/items/${encodeURIComponent(id)}`);
    if (version !== state.detailVersion) return;
    state.item = item;
    state.requestId = null;
    state.dirty = false;
    notice();
    renderEditor(item);
    renderList();
  } catch (error) { notice(error.message, true); }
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
function renderEditor(item) {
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
  if (item.urls.length) root.append(node("h3", "Saved links"), links(item.urls));
  if (item.external_url) root.append(node("h3", "External receipt"), links([item.external_url]));
  for (const delivery of item.deliveries || []) {
    root.append(node("p", `Promotion: ${delivery.repository} · ${delivery.status}`, "meta"));
    if (delivery.external_url) root.append(links([delivery.external_url]));
  }
  $("detail").className = "";
  $("detail").replaceChildren(root);
  showDetail();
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
  const draft = values();
  if (!draft.title.trim() || draft.urls.some(url => !validLink(url))) {
    notice("Enter a title and use HTTP(S) links.", true);
    return;
  }
  const item = state.item;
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
  finally { setBusy(false); }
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
async function initialize() {
  $("new-item").onclick = newItem;
  $("publish").onclick = () => publish(false);
  $("retry").onclick = () => publish(true);
  $("preview-repository").onchange = loadPreview;
  $("preview-dialog").addEventListener("cancel", event => { if (state.busy) event.preventDefault(); });
  $("preview-dialog").querySelector("form").onsubmit = event => { if (state.busy) event.preventDefault(); };
  for (const id of ["state", "workflow"]) $(id).onchange = loadItems;
  let timer;
  $("search").oninput = () => { clearTimeout(timer); timer = setTimeout(loadItems, 180); };
  window.addEventListener("beforeunload", event => { if (state.dirty) { event.preventDefault(); event.returnValue = ""; } });
  try { await refreshConfig(); await loadItems(); }
  catch (error) { connection(false); notice(error.message, true); }
  setInterval(() => refreshConfig().catch(() => connection(false)), 20000);
}
initialize();
