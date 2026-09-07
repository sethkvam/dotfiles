---
name: find-skills
description: "Find and assess installable agent skills when the user asks to discover skills or extend agent capabilities. Use existing capabilities for ordinary implementation and how-to requests."
---

# Find Skills

Find a skill for a requested capability. Start with the skills already available
and the concrete workflow gap; ordinary requests to build, explain, or fix
something should proceed with the existing tools.

## Discover and assess

1. Identify the requested capability and any destination or source constraints.
2. Check whether an installed skill already covers it. If so, use or explain that
   capability instead of recommending a duplicate installation.
3. Search a requested or suitable source using the available discovery tool or
   `npx skills find <specific-query>`. Inspect the candidate's actual `SKILL.md`
   and relevant scripts before recommending it.
4. Assess scope, maintenance, tool dependencies, execution permissions, and overlap
   with the user's existing setup. Popularity is background context, not proof of
   correctness or safety.
5. Present the best relevant choices, their source links, and the concrete gap
   each fills. State any uninspected dependencies or uncertainty.

## Install only within the request

A discovery request produces recommendations. When installation is already
authorized, install the selected skill in the requested or established location
and verify that its files and discovery metadata are present.

For this user's dotfiles-managed skills, follow
[the tracked installation convention](../../skills-readme.md). Preserve copied
files and updater ownership; use an explicit global destination only when the
user requests it. A skill install does not authorize changing other skills,
credentials, permissions, or repository workflow.

Finish once the requested candidate assessment or authorized installation is
complete. If no candidate fits, state the gap and continue any already-authorized
work that the current capabilities can perform.
