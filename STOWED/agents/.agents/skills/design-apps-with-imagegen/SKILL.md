---
name: design-apps-with-imagegen
description: Design pass on a running app. Captures its real screens, critiques hierarchy and use of space, studies 2–3 best-in-class reference apps, then generates four distinct mockup directions with image generation, grounded in the captured screenshots, and turns the chosen one into an implementable plan. Use when asked for a "design pass", "Design Apps with ImageGen pass", to visually inspect and critique an app, propose upgrades, polish or customization, or to see redesign directions before building. Not for a final pre-ship checklist (design-polish) or for code-level audits (design-audit).
---

# Design Apps with ImageGen

Make real, working software look better, not produce flashy designer demos.
The mockups help the owner choose a direction; the real deliverable is a set of
changes the code can carry. Every concept starts from screenshots of the app as it
runs, keeps its behavior, and has to survive the question "could we ship this
next week with the components we have?"

## 0. Ground rules

- **Real screens only.** Capture the running app first. Never critique or redesign
  from memory, code reading or a description alone.
- **Behavior is invariant.** Before any concept, write down what must not change:
  keyboard flows, paste and selection behavior, consent prompts, privacy
  boundaries, data shown. Every image prompt repeats these.
- **Real content.** Use the app's actual labels, item names and data shapes, not
  lorem ipsum or invented features.
- **Native size.** Mockups match the app's real window or viewport size and density,
  so a 640-pt launcher never turns into a 1440-px landing page.

## 1. Capture (measured)

1. Launch the app the way the project already does (its run skill, `build.sh`,
   dev server, simulator). Read the project's AGENTS.md or CLAUDE.md for the
   command.
2. Pick the surfaces in scope: the user's list, or else the 3–5 most used screens
   plus settings.
3. Screenshot each one at its real size, using the browser or preview tool for web,
   `screencapture -l <windowid>` or the app's own snapshot path for Mac, and the
   device tools for iOS/Android. Record the exact pixel size and scale factor of
   each capture, because the image prompts need them.
4. Capture the states that matter: empty, populated, long content, focused or
   selected, and any consent or error state on the path.
5. Save the captures under `design-pass/<date>/current/` in the workspace or
   `$TMPDIR`. Never commit them unless asked.

## 2. Critique (look, don't guess)

View every capture and write a short critique, most important issue first. Check:

- **Hierarchy:** what the eye hits first versus what the user came for. Look for
  repeated titles, chrome that competes with content, and primary actions buried
  below secondary ones.
- **Space:** where most of the window goes. Wide fields for short values, dead
  gutters and cramped lists are signs.
- **Scanning:** whether a list or settings page can be scanned in one pass. Check
  alignment, label length, and whether a table or a row is the better shape.
- **Identity:** generic or repeated icons, and missing previews where content could
  show itself.
- **Mode leaks:** controls for one context that appear in another, such as an
  account picker during local search.
- **Small polish:** wrong empty-state copy, truncation, focus rings, and
  inconsistent radii, spacing or type sizes.

Lead with one sentence naming the biggest opportunity, as in "The main issue is
hierarchy: …", then list the concrete findings, each tied to a screenshot.

## 3. Reference review

Pick 2–3 best-in-class apps in the same category (for a launcher: Raycast, Alfred;
for quiet metadata: Linear). Search the web and view their real screenshots. From
each, extract one **principle**, not a look:

> Raycast: search-first hierarchy. Alfred: list plus preview for clipboard.
> Linear: quiet metadata.

Never copy their branding, icons or trade dress into the concepts.

## 4. Four directions

Write four directions that differ along real axes, such as density, layout model,
how prominent customization is, and personality. Name each with a letter and two
words:

```
A  QUIET NATIVE    platform-native, minimal chrome, system materials
B  WORKBENCH       power-user density, inspector pane, everything visible
C  FOCUS STRIP     smallest footprint, single line, progressive disclosure
D  PERSONAL DECK   customization-forward: themes, density, pinned items
```

For each one, write a one-line thesis, the 3–5 concrete changes against the
critique, and what it costs to build (new components, or only re-arranged ones).
Then state a **leading recommendation**. It is often a blend, such as "A's compact
launcher with B's clipboard preview, plus theme and density presets that keep the
keyboard behavior the same."

## 5. Generate the mockups

Make one image call per direction per surface, so four calls for one surface.
Attach the captured screenshot as a **reference image**, so the model keeps the
real content, proportions and platform. Use this spec:

```text
Use case: ui-mockup
Asset type: <platform> app screen, <surface name>, redesign concept "<letter> <NAME>"
Input images: Image 1: current screen (reference for content, size and platform; do not copy its layout)
Primary request: <thesis + the 3–5 concrete changes>
Style/medium: realistic shippable product UI screenshot, not concept art, no device frame, no perspective
Composition/framing: exactly <W>x<H> <pt|px> window at <scale>x, same aspect as Image 1
Subject: <real rows/labels/items from the capture, verbatim>
Text (verbatim): "<every visible label that must be spelled exactly>"
Color palette: <platform materials / the app's existing tokens / the direction's palette>
Constraints: keep <behavior invariants>; keep all existing features reachable; use only components that exist on <platform>
Avoid: lorem ipsum, invented features, marketing hero layouts, logos of other products, watermark
```

Choose the image tool in this order:

1. **Built-in `image_gen`** (Codex): one call per direction, using the `imagegen`
   skill's built-in mode. View each local capture first so it can be used as a
   reference.
2. **No built-in tool, inside T3 Code:** delegate the four generations to a Codex
   child with `delegate_task`. Give it the specs, the capture paths and an output
   directory, and ask it to use built-in `image_gen` and return the file paths.
3. **CLI**, only when the owner confirms it and `OPENAI_API_KEY` is set: the
   `imagegen` skill's `scripts/image_gen.py edit` with the capture as input and
   `--model gpt-image-2`.
4. **Nothing available:** build the four directions as static HTML/CSS at the
   captured size and screenshot them. Say that you substituted.

Copy the finals to `design-pass/<date>/<letter>-<slug>.png`.

## 6. Check what came back

View every generated image before showing it. Reject and regenerate, changing one
thing at a time, if it:

- misspells or invents labels or features,
- drops a behavior invariant or a reachable feature,
- changes the window size or platform,
- shows something the platform cannot build cheaply, such as custom blur stacks
  or 3-D, unless that is the point of the direction.

While you look, note the smaller polish issues the mockups expose in the *current*
app, such as an empty Quick AI that says "Ask a follow-up". Those are free wins
whichever direction is chosen.

## 7. Present

Show the four mockups side by side in one view. In T3 Code, use an HTML page with
a 2×2 grid passed to `html_preview` and `html_render`; otherwise use inline
images. Label them A–D and put the current screen next to them. Then give:

1. The biggest issue, in one sentence.
2. The four directions, one line each.
3. The recommendation and why.
4. Polish fixes worth making now, regardless of direction.
5. Customization options, such as theme and density presets, with what each
   changes and what stays fixed.

Ask the owner to pick or blend. Do not start implementing before they choose.

## 8. Hand off to code

For the chosen direction, write the plan as file-level changes: tokens to add or
change (spacing, radii, type and color), components to re-arrange or add, and copy
fixes. Map each change back to a critique finding. Implement the plan only when
asked, then capture the same screens at the same size and show before and after.
