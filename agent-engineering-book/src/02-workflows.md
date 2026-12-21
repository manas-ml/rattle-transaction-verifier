# Part II — Workflows {.unnumbered}

A **workflow** is a system where *your code* decides the sequence of steps and
models fill in each step. An **agent** (Part III) is a system where *the model*
decides the sequence. Workflows are predictable, cheap and easy to test, so
most production systems are workflows, with an agent only where open-ended
judgement is truly needed.

# Prompt chaining and gates

**Level 3.**

## Prompt chaining

Split a task into fixed steps, each a model call whose output feeds the next.
Insert **gates**, which are checks in code, between steps.

```
input
  ▼
[outline] ◀── retry with feedback ──┐
  ▼                                 │
gate: 3–7 sections? ──── no ────────┘
  ▼ yes
[draft]
  ▼
[tone pass]
  ▼
output
```

Each call gets a smaller, clearer job, so each is more accurate. You trade
latency for quality.

## Gates that aren't models

The best gates are deterministic: schema validation, regexes, unit tests,
compilers, a diff that must apply cleanly, a total that must balance. Use a
model as a gate only when no code can check the property.

## Use case: release notes from merged pull requests

1. **Collect** (code): PR titles, labels, linked issues since the last tag.
2. **Classify** (model, structured): feature / fix / internal, with a one-line
   user-facing summary per PR.
3. **Gate** (code): drop `internal`; fail if any `breaking` label lacks a
   migration note.
4. **Write** (model): group into sections, in the house style.
5. **Check** (model, cheap): "Does any line mention an internal codename from
   this list?"

> **Pattern: Chain + gate**
> *When to use:* the task decomposes into steps you can write down in advance.
> *Cost:* one call per step. *Failure modes:* errors compound along a chain
> (gate early and often).

# Routing

**Level 3.** Classify the input, then send it to a specialised path: a
different prompt, toolset or model.

```python
route = llm(classify_prompt(ticket),
            output_schema=Route)        # an enum
handler = {
    "billing": billing_flow,
    "bug": bug_flow,
    "how_to": docs_flow,
    "other": human_queue,
}[route.category]
return handler(ticket)
```

Routing pays off twice: specialised prompts are better than one prompt that
tries to do everything, and **easy cases can go to a smaller, cheaper, faster
model** while hard ones go to a large one.

Design notes:

- Always include an **"other" exit**, usually to a person. A router forced to
  choose among bad options will choose one.
- Let the router return a **confidence** and send low-confidence cases down
  the safest path.
- Routing can also pick a **reasoning-effort level** for the same model:
  low for simple lookups, high for hard analysis.

## Use case: support ticket triage

- A small model classifies category, urgency and language.
- `how_to` goes to retrieval over the docs (Chapter 1); `billing` goes to a
  flow with read-only billing tools; `bug` drafts a reproduction template;
  anything with legal or safety words goes straight to a person.
- Measure the router separately: a confusion matrix over 500 labelled tickets
  tells you where misroutes happen.

> **Pattern: Router**
> *When to use:* inputs fall into known classes that deserve different
> handling. *Cost:* one extra (cheap) call. *Failure modes:* a router with no
> "other" exit forces bad matches; misroutes nobody measures.

# Parallelisation: sectioning and voting

**Level 3.** Two shapes, one idea: run several model calls at once.

## Sectioning

Split independent sub-tasks and run them concurrently, then merge.

```
        ┌─▶ [security]      ─┐
diff ───┼─▶ [performance]   ─┼─▶ merge & dedupe
        └─▶ [API compat.]   ─┘         │
                                       ▼
                                    review
```

Each call has a narrow focus, which raises recall: a reviewer looking only for
injection bugs finds more of them than one asked to "review everything".

## Voting

Run the *same* task several times (or with different prompts or models) and
aggregate. Majority vote for classification; "flag if any of N flags" when
misses are expensive; "act only if all agree" when false positives are
expensive.

```python
votes = parallel(
    [llm(moderation_prompt(post)) for _ in range(5)])
flagged = sum(v.violates for v in votes)
decision = "remove" if flagged >= 3 else "keep"
```

Voting works because errors are partly independent. It does **not** fix errors
that are systematic (the same blind spot every time); for those, vary the
prompt or the model, or use a real checker.

## Use case: pull-request review with lenses

Three parallel reviewers (security, correctness, API compatibility), each
told to report only findings it is confident in, with a file and line. A
merge step drops duplicates. A **verification step** (Chapter 16) asks a
fresh call to confirm each finding against the code before it is posted,
which removes most false alarms.

> **Pattern: Parallelisation**
> *When to use:* independent sub-tasks (sectioning), or a decision whose
> errors are partly random (voting). *Cost:* N× tokens, ~1× latency.
> *Failure modes:* correlated errors that voting can't fix; merges that lose
> nuance.

# Orchestrator–workers

**Level 4.** In a chain, *you* know the steps in advance. Often you don't: how
many files does this change touch? Which sources answer this question? In
**orchestrator–workers**, a model plans the sub-tasks at run time, workers
execute them (often in parallel), and the orchestrator integrates the results.

```
task
  ▼
┌──────────────────────┐
│ orchestrator (model) │ ── plan: [t1, t2, t3]
└──────────────────────┘
    │       │       │
    ▼       ▼       ▼
 worker  worker  worker   (fixed prompt,
    │       │       │      scoped tools)
    └───────┼───────┘
            ▼
    integrate & check
```

This is still a workflow if the orchestrator plans **once** and your code runs
the plan. It becomes an agent (Chapter 13) when the orchestrator loops:
reading results and deciding what to do next.

## Designing the hand-off

The orchestrator's plan is a contract. Make it structured:

```json
{"tasks": [
  {"id": "t1",
   "goal": "Rename OrderId to OrderKey in billing/",
   "files": ["billing/**"],
   "done_when": "billing tests pass",
   "must_not": ["edit files outside billing/"]}
]}
```

Workers do better with a **goal, the boundaries, and a definition of done**
than with step-by-step instructions.

## Use case: a multi-file refactor

"Replace our homegrown retry helper with the standard library's, everywhere."
The orchestrator greps for call sites, groups them by package, and emits one
task per package. Workers edit and run that package's tests. Integration runs
the full suite and resolves conflicts. Because tasks are scoped by directory,
workers can't trample each other.

> **Pattern: Orchestrator–workers**
> *When to use:* the sub-tasks can't be known until you look at the input.
> *Cost:* planner + N workers + integration. *Failure modes:* overlapping tasks
> (scope by disjoint resources); vague tasks (require `done_when`).

# Evaluator–optimiser

**Level 4.** One call produces, another evaluates against explicit criteria,
and the loop repeats until the evaluator passes it or a budget runs out.

```python
draft = llm(generate(task))
for round in range(4):
    review = llm(evaluate(task, draft, RUBRIC),
                 output_schema=Review)
    if review.passes:
        break
    draft = llm(revise(task, draft, review.issues))
```

It works when two things are true: **the criteria are articulable**, and
**feedback demonstrably improves the output** (a human editor's notes would
help too).

Keys to making it work:

- A **rubric of separate, checkable criteria** ("every defined term is used
  consistently", "no clause exceeds 60 words") rather than "is it good?".
- The evaluator should not see the generator's reasoning, only the output.
  Otherwise it tends to agree with it.
- Prefer **code checks** for anything code can check, and keep the model
  evaluator for judgement.
- Cap the rounds. Quality usually plateaus after two or three.

## Use case: contract clause redlining

A legal team has a playbook: liability caps, governing law, data-processing
terms. The generator redlines the counterparty's clause toward the playbook;
the evaluator checks each playbook rule and quotes the offending text. After at
most three rounds, the result goes to a lawyer with the evaluator's final
report attached, so the human reviews a short list, not the whole contract.

## Workflow or agent? A decision table

| Question | If yes |
|---|---|
| Can you write the steps down in advance? | Chain |
| Do inputs fall into a few known kinds? | Router |
| Are there independent parts, or is the decision noisy? | Parallelise |
| Are the sub-tasks only knowable at run time? | Orchestrator–workers |
| Is there a rubric that feedback can satisfy? | Evaluator–optimiser |
| Must the system decide its own next step, many times, from what it observes? | **Agent** (Part III) |

> **Pattern: Evaluator–optimiser**
> *When to use:* clear criteria and iterative improvement. *Cost:* 2× per
> round. *Failure modes:* vague rubrics (endless loops); an evaluator that
> rubber-stamps (separate it from the generator's reasoning; spot-check it).
