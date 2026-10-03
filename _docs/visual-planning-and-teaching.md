# Visual planning and teaching

Use the existing skills for one decision or one short lesson.

## Make one decision: show-me + grilling

Start with a real choice, its constraints, and available evidence. Show the
smallest useful diagram, then ask only questions whose prerequisites are settled.
Keep recommendations distinct from the user's decisions. Update the diagram after
the answers; finish with the chosen option, reason, and evidence that would change
it. Confirm shared understanding before implementing the resulting design.

Copy this into a task with the relevant project context:

```text
Use $show-me and $grilling to help me decide: [one concrete decision].
Read the relevant project evidence first. Show a small decision tree with
settled facts, open choices, and your recommendation. Ask the current
round of independent questions together. Keep the discussion within this
one decision. Once we agree, record the decision and its revisit condition.
```

## Learn one thing: teach + the existing plan

Use the [Production AI Engineering Learning Plan](ai-engineering-learning-plan.md)
as the curriculum. Begin with Module 1 unless prior learning records establish a
later starting point. Its purpose is already explicit: build the ability to
design, operate, and debug reliable production AI systems.

Copy this into the learning workspace:

```text
Use $teach with my existing Production AI Engineering Learning Plan.
For this session, teach one Module 1 concept: which responsibilities belong
in prompts, context assembly, validation, and ordinary application code.
Ground it in one tool-using application. Check existing learning records
before choosing difficulty. Use a short visual explanation, then give me
one scenario to classify before revealing the answer. Provide feedback
and record only demonstrated understanding, not assumed mastery.
Keep this first lesson local and conceptual; model calls are unnecessary.
```

Pass the plan's path or attach its contents when using a different workspace.
Keep course artifacts in that learning workspace, using the existing `teach`
conventions: mission, cited resources, short HTML lessons, reference material,
and learning records. Reuse an existing course folder when available. Do not turn
the dotfiles repository root into a course workspace merely because the plan
lives here.

A useful first-session result is a correct explanation of where one validation
rule belongs, including why a prompt alone is insufficient. An incorrect answer
should produce targeted feedback and another example; it should not produce a
record claiming mastery. No lesson or learning progress is claimed by this guide.

## Existing entrypoints

- [show-me](../STOWED/agents/.agents/skills/show-me/SKILL.md): the visual explanation.
- [grilling](../STOWED/agents/.agents/skills/grilling/SKILL.md): the decision questions.
- [teach](../STOWED/agents/.agents/skills/teach/SKILL.md): the lesson and learning records.
