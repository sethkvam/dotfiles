"use strict";

// A review owns a fixed set of item IDs. The inbox API remains the write owner.
class InboxReview {
  constructor(items) {
    const unique = new Map(items.filter(item => item.state === "active" && item.workflow === "inbox")
      .map(item => [item.id, item]));
    this.items = new Map([...unique.values()].sort((a, b) =>
      a.captured_at.localeCompare(b.captured_at) || a.id.localeCompare(b.id))
      .slice(0, 10).map(item => [item.id, item]));
    this.ids = [...this.items.keys()];
    this.position = 0;
    this.navigation = 0;
    this.results = new Map();
    this.pending = new Map();
    this.reloadRequired = new Set();
    this.undo = null;
    this.message = "";
    this.error = false;
  }

  get current() { return this.items.get(this.ids[this.position]) || null; }
  get complete() { return this.results.size === this.ids.length; }
  get savedCount() { return [...this.results.values()].filter(value => value === "saved").length; }
  get skippedCount() { return [...this.results.values()].filter(value => value === "skipped").length; }

  move(delta) {
    this.navigation++;
    this.position = Math.max(0, Math.min(this.ids.length - 1, this.position + delta));
  }

  remaining() {
    const position = this.ids.findIndex(id => !this.results.has(id));
    if (position >= 0) { this.navigation++; this.position = position; }
  }

  advance(id, navigation) {
    if (this.current?.id === id && this.navigation === navigation) this.position++;
  }

  skip(id) {
    if (this.current?.id !== id || this.pending.has(id)) return;
    // Revisiting a confirmed item does not reclassify its outcome as skipped.
    if (!this.results.has(id)) this.results.set(id, "skipped");
    this.message = "Skipped. The saved item is unchanged.";
    this.error = false;
    this.advance(id, this.navigation);
  }

  begin(id, outcome) {
    const item = this.items.get(id);
    if (!item || this.pending.has(id) || this.reloadRequired.has(id)) return null;
    if (item.state !== "active" || !["explore", "implement", "archive"].includes(outcome)) return null;
    const changes = outcome === "archive" ? {state: "archived"} : {workflow: outcome};
    if (Object.entries(changes).every(([key, value]) => item[key] === value)) return null;
    const operation = {
      id, request_id: crypto.randomUUID(), revision: item.revision, changes,
      before: Object.fromEntries(Object.keys(changes).map(key => [key, item[key]])),
      previousResult: this.results.get(id), navigation: this.navigation, kind: "review", active: false,
    };
    this.pending.set(id, operation);
    return operation;
  }

  beginUndo() {
    const undo = this.undo;
    if (!undo || undo.blocked || this.pending.has(undo.id)) return null;
    const operation = {
      id: undo.id, request_id: crypto.randomUUID(), revision: undo.revision,
      changes: undo.before, kind: "undo", undo, active: false,
    };
    this.pending.set(undo.id, operation);
    return operation;
  }

  confirm(operation, item) {
    if (item.id !== operation.id || !Number.isInteger(item.revision) || item.revision <= operation.revision) {
      throw new Error("The save receipt did not match this item. Retry to check the original request.");
    }
    if (this.pending.get(operation.id) !== operation) return;
    this.replace(item);
    this.pending.delete(operation.id);
    this.error = false;
    if (operation.kind === "undo") {
      const previous = operation.undo.previousResult;
      if (previous) this.results.set(operation.id, previous); else this.results.delete(operation.id);
      if (this.undo === operation.undo) this.undo = null;
      this.message = "Previous classification restored. Your place is unchanged.";
    } else {
      this.results.set(operation.id, "saved");
      this.undo = {...operation, revision: item.revision, title: item.title};
      this.message = `Saved: ${item.title}.`;
      this.advance(operation.id, operation.navigation);
    }
  }

  replace(item) {
    const current = this.items.get(item.id);
    if (current && item.revision >= current.revision) this.items.set(item.id, item);
  }

  fail(operation, error) {
    operation.active = false;
    this.error = true;
    const rejected = [400, 404, 409].includes(error.status);
    if (rejected) {
      this.pending.delete(operation.id);
      this.reloadRequired.add(operation.id);
      if (operation.kind === "undo" && this.undo === operation.undo) this.undo.blocked = true;
    }
    this.message = rejected
      ? `${error.message} Reload the item to review its latest saved version.`
      : `${error.message} The result is unconfirmed. Retry the same request before changing this item again.`;
  }
}
