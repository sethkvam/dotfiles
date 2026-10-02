#!/usr/bin/env bun
/** Refresh the standalone guide using the repository's pinned Bun Markdown parser.
 * Parser documentation: https://bun.com/docs/runtime/markdown
 */
import { readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { createHash } from "node:crypto";

const root = resolve(import.meta.dir, "..");
const output = resolve(root, "_docs/hetzner-vps.html");
const start = "<!-- hetzner-guides:start -->";
const end = "<!-- hetzner-guides:end -->";
const documents = [
  { id: "plan", file: "hetzner-vps-agent-coding-plan.md", label: "Design & development", number: "01" },
  { id: "hardening", file: "hetzner-vps-hardening-checklist.md", label: "Operator runbook", number: "02" },
];
const args = process.argv.slice(2);
if (args.some(arg => arg !== "--check") || args.length > 1) {
  throw new Error("Usage: bun _scripts/render-hetzner-vps.ts [--check]");
}
let sectionCount = 0;
const rendered = documents.map(doc => {
  const source = readFileSync(resolve(root, "_docs", doc.file), "utf8");
  const hash = createHash("sha256").update(source).digest("hex");
  let html = Bun.markdown.html(source, {
    headings: { ids: true }, noHtmlBlocks: true, noHtmlSpans: true,
  });
  const titleMatch = html.match(/^<h1 id="[^"]*">([^]*?)<\/h1>\n/);
  if (!titleMatch) throw new Error(`Missing document title: ${doc.file}`);
  const title = titleMatch[1];
  html = html.slice(titleMatch[0].length);
  // Prefix IDs so the two documents can share one page without collisions.
  html = html.replace(/id="([^"]+)"/g, (_, id) => `id="${doc.id}--${id}"`);
  html = html.replace(/href="#([^"]+)"/g, (_, id) => `href="#${doc.id}--${id}"`);
  html = html.replace(/<table>/g, '<div class="table-scroll" tabindex="0" role="region" aria-label="Scrollable table"><table>')
    .replace(/<\/table>/g, "</table></div>");
  const parts = html.split(/<h2 id="([^"]+)">([^]*?)<\/h2>\n/);
  const introduction = parts.shift()!.trim();
  const sections = [];
  for (let i = 0; i < parts.length; i += 3) {
    const [id, heading, body] = parts.slice(i, i + 3);
    const number = String(sections.length + 1).padStart(2, "0");
    sections.push(`<details class="guide-section" id="${id}"${i === 0 ? " open" : ""}>
<summary><span class="section-number">${number}</span><h2>${heading}</h2><span class="section-toggle" aria-hidden="true"></span></summary>
<div class="section-body prose">${body.trim()}</div>
</details>`);
  }
  if (!sections.length) throw new Error(`No sections found: ${doc.file}`);
  sectionCount += sections.length;
  const minutes = Math.max(1, Math.round(source.split(/\s+/).length / 220));
  return `<article class="guide" id="${doc.id}" data-label="${doc.label}" data-source="${doc.file}" data-sha256="${hash}" aria-labelledby="${doc.id}-title">
<header class="guide-header">
  <div class="guide-meta"><span class="eyebrow">GUIDE ${doc.number} <span aria-hidden="true">/</span> ${doc.label}</span><a class="source-link" href="data:text/markdown;charset=utf-8,${encodeURIComponent(source)}" download="${doc.file}" aria-label="Download ${doc.file}">Markdown <span aria-hidden="true">↗</span></a></div>
  <h1 id="${doc.id}-title">${title}</h1>
  <div class="guide-facts"><span>${sections.length} sections</span><span>${minutes} min read</span><span class="browser-tag">Headless browser guidance included</span></div>
</header>
${introduction ? `<details class="guide-intro" id="${doc.id}--about-this-runbook"><summary>About this runbook</summary><div class="prose">${introduction}</div></details>` : ""}
<div class="section-tools"><span class="eyebrow">THE GUIDE</span><div class="js-only"><button type="button" data-action="expand">Expand all</button><span aria-hidden="true">/</span><button type="button" data-action="collapse">Collapse all</button></div></div>
${sections.join("\n")}
<footer class="guide-footer"><span>Source: <code>${doc.file}</code></span><a href="#${doc.id}">Back to top ↑</a></footer>
</article>`;
}).join("\n\n");

const template = readFileSync(output, "utf8");
if (template.split(start).length !== 2 || template.split(end).length !== 2) {
  throw new Error("Missing or duplicate document markers in HTML");
}
const before = template.slice(0, template.indexOf(start) + start.length);
const after = template.slice(template.indexOf(end));
const next = `${before}\n${rendered}\n${after}`;
if (args.includes("--check")) {
  if (next !== template) throw new Error("HTML is stale; run bun _scripts/render-hetzner-vps.ts");
} else {
  writeFileSync(output, next);
}
console.log(`${documents.length} guides, ${sectionCount} sections; HTML ${args.includes("--check") ? "is current" : "updated"}.`);
