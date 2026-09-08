#!/usr/bin/env python3
"""Validate the workflow atlas and embed its JSON into the standalone HTML."""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
JSON_FILE = ROOT / "_docs/architecture/inbox-workflows.json"
HTML_FILE = ROOT / "_docs/architecture/inbox-workflows.html"
START = '<script id="workflow-data" type="application/json">\n'
END = '\n</script><!-- /workflow-data -->'


def render(check=False):
    data = json.loads(JSON_FILE.read_text())
    assert data["schemaVersion"] == 1, "Unsupported schema version"
    lanes = {row["id"] for row in data["lanes"]}
    assert len(lanes) == len(data["lanes"]), "Duplicate lane ID"
    nodes = {row["id"] for row in data["components"]}
    assert len(nodes) == len(data["components"]), "Duplicate component ID"
    flows = {row["id"] for row in data["flows"]}
    assert len(flows) == len(data["flows"]), "Duplicate workflow ID"
    for row in data["components"]:
        assert row["lane"] in lanes, f"Unknown lane: {row['id']}"
        assert row["sources"], f"Missing source: {row['id']}"
        for source in row["sources"]:
            path = (ROOT / source).resolve()
            assert path.is_relative_to(ROOT) and path.is_file(), f"Missing source: {source}"
    for flow in data["flows"]:
        assert flow["steps"], f"Empty workflow: {flow['id']}"
        for step in flow["steps"]:
            assert step["from"] in nodes and step["to"] in nodes, f"Unknown component: {flow['id']}"
            assert all(isinstance(step[key], str) and step[key] for key in ("title", "payload", "detail")), flow["id"]
    html = HTML_FILE.read_text()
    assert html.count(START) == html.count(END) == 1, "Missing or duplicate data markers"
    before, remaining = html.split(START)
    _, after = remaining.split(END)
    payload = json.dumps(data, ensure_ascii=False, indent=2).replace("<", "\\u003c")
    rendered = before + START + payload + END + after
    if check:
        assert rendered == html, "Embedded JSON is stale; run this script without --check"
    else:
        HTML_FILE.write_text(rendered)
    print(f"Validated {len(nodes)} components and {len(flows)} workflows; " + ("HTML is current" if check else "HTML updated"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Validate without writing")
    render(parser.parse_args().check)
