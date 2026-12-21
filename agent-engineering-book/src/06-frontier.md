# Part VI — The frontier {.unnumbered}

# Verified agents: untrusted proposer, trusted checker

**Level 10.** The strongest pattern in this book is also the simplest to
state: **let the model propose, and let something you trust decide.** Chapter 16
used tests and constraints as checkers. This chapter pushes to the limit:
**formal verification**, where a proof checker confirms that code meets its
specification for *every* input, not just the tested ones.

## Why this changes the economics

Without a trusted checker, every line an agent writes needs human review, and
review cost caps how much agent output you can use. With a trusted checker,
the agent can try, fail and retry at machine speed; humans review the
**specification**, which is usually much smaller than the code.

```
human ── writes / approves ──▶ specification
                               (small, readable)
                                      │
                                      ▼
agent ── proposes ──▶ code + proofs ──▶ checker
          ▲                               │
          │                         pass  ▼  fail
          │                        accept    │
          └── failing goal: precise ─────────┘
              feedback, then retry
```

## Case study: a verified money ledger

This book's companion project built a small money ledger in Rattle, a
research-preview, Rust-like language whose contracts and proofs are checked by
a proof assistant. An agent wrote the code, the contracts and the proofs; the
compiler's checker decided.

The properties, stated as contracts:

- a successful transfer keeps the **total of all balances** unchanged, with the
  total defined over unbounded mathematical integers so the specification
  itself cannot overflow;
- a transfer moves exactly the requested amount, and every other account is
  unchanged;
- an over-large withdrawal returns an error, and arithmetic never wraps;
- any operation that returns an error leaves the ledger unchanged;
- and, crucially, **when each operation must succeed**.

That last point is the lesson most people miss. A contract that only says
"*if* it succeeds, the total is preserved" is satisfied by a function that
always fails. The project tested its contracts by **breaking the code on
purpose**, and the checker rejected every broken version with a precise goal:

| Deliberate bug | The checker's failing goal |
|---|---|
| `deposit` always returns an error | `returns-clause-succeeds` |
| Skip the credit to the receiver | `returns-clause-credited`, `returns-clause-conserved` |
| Remove the balance check | `overflow_sub-balances` (the subtraction could underflow) and the `insufficient` clause |
| Debit the sender before an error return | `returns-in-None-clause-unchanged` |

Notice how specific the feedback is. "The subtraction on line 190 can go below
zero" is far more useful to an agent than "a test failed somewhere".

## Lessons for agent engineers

1. **The specification is the new code.** Review effort moves to the spec.
   Keep specs small, readable and in a vocabulary the reviewer understands.
2. **Test the spec, not just the code.** Mutate the code; a strong spec
   rejects each mutation. A spec that accepts a broken program is too weak,
   however green the build.
3. **Never let the agent weaken the spec to pass.** Make the spec a protected
   input the agent can't edit, or diff it in review. Also forbid escape
   hatches: proof holes, added axioms, "unproved" flags.
4. **Know what is still trusted.** The checker, the compiler front end, the
   build system and the machine model are trusted; a verified program can still
   run out of memory. A good verified-agent report lists its trusted base.
5. **Verification is a spectrum.** Types, property-based tests, model
   checking, SMT-backed contracts and full proofs all fit the same
   proposer/checker shape. Use the strongest checker the domain affords.

## Use case beyond code

The same shape works wherever a checker exists: SQL against a schema and
constraints; infrastructure plans against a policy engine; financial
statements against accounting identities; chip designs against equivalence
checkers; mathematical proofs against a proof assistant.

> **Pattern: Untrusted proposer, trusted checker**
> *When to use:* whenever a checker exists or can be built. *Cost:* writing
> the specification. *Failure modes:* weak specs that accept wrong programs;
> an agent allowed to edit the spec; forgetting the trusted base.

# Self-improving agents

**Level 10.** Agents can improve over time without retraining a model by
improving what surrounds it: their **skills, memory, prompts and tools**.

## Skill libraries

When an agent solves a task in a reusable way, it saves the solution as a
named, documented skill: a script plus instructions. Later tasks discover and
reuse it (Chapter 12's progressive disclosure). Research on game-playing agents
(for example, Voyager in Minecraft) showed that a growing library of verified
skills lets an agent tackle progressively harder tasks.

Rules that make skill libraries work in production:

- **Only save verified skills**: ones that ran and passed a check.
- **Review new skills** like code; they will run with the agent's
  permissions.
- **Version and retire.** Skills rot when the systems they touch change.

## Reflection memory

After a failure, the agent writes a short lesson ("the staging deploy needs
`--region eu-west-1`; it fails silently otherwise") into memory, and rereads
relevant lessons before similar tasks. Research such as Reflexion showed this
improves success across repeated attempts. The write policy of Chapter 11
applies: lessons must be specific, dated and correctable.

## Optimising the harness against evals

The prompt, tool descriptions and context strategy can be tuned
automatically: propose a change, run the eval, keep it if the score improves
on a validation split, and report on a held-out test split. Models are good
at proposing harness changes when shown failing transcripts. The guard rails
are the ones from any optimisation: a held-out set, a budget, and a person who
reads the final diff.

## What must not self-modify

An agent must never be able to change its **own permissions, its evals, its
safety checks, or its specification**. Self-improvement operates inside a
fixed frame that people own.

## Use case: a support agent that writes its own runbooks

Each time a support agent resolves a novel issue with a human's help, it
drafts a runbook. A support lead approves or edits it, and it joins the skill
library. Monthly, an optimisation job proposes tool-description changes from
the month's failed transcripts and keeps only those that improve the held-out
eval. Escalation rate falls steadily, and every change is in version control
with a person's approval.

> **Pattern: Improve the scaffolding, not the weights**
> *When to use:* recurring task families. *Failure modes:* unverified skills;
> overfitting to the eval; self-modification of the frame.

# Agent fleets

**Level 10.** Some jobs are too big for one agent even with sub-agents: change
400 services, triage 50,000 support tickets, review every contract in a
portfolio. A **fleet** is many independent agent sessions working through a
queue, each with its own sandbox, coordinated by code and a supervisor.

## Architecture

```
work queue (one item per service)
   │            │            │
   ▼            ▼            ▼
session 1    session 2 ... session N
   │            │            │   (each in its own
   │            │            │    sandbox)
   └────────────┼────────────┘
                ▼
 results: branch + report + status
                ▼
 supervisor: verify, retry, escalate
                ▼
           merge queue
```

## Engineering rules for fleets

- **Items must be independent.** If two items touch the same file or record,
  order them or merge them into one item.
- **Claim work atomically** (lease with expiry), so a crashed session's item
  returns to the queue.
- **Every result is verified by code** before it counts: tests pass, the
  migration applies, the diff is within the allowed paths.
- **Standardise the brief and the report** so the supervisor and humans can
  process hundreds of results.
- **Govern cost**: per-session budgets, a fleet budget, and a canary batch
  (run 10 items, read the transcripts, fix the harness, then run the rest).
- **Merge through a queue** that rebases and re-tests each change, rather than
  merging hundreds of branches at once.

## Use case: a monorepo-wide dependency migration

An organisation moves 400 services from a deprecated internal HTTP client to a
new one. A planner session generates one work item per service with the
migration guide as a skill. A canary batch of 10 reveals two common
stumbling blocks; the guide is updated. The fleet then runs 30 sessions at a
time. 362 services migrate with green tests and enter the merge queue; 31
produce partial changes with a written diagnosis for their owning teams; 7
are flagged "not safe to automate". Humans review diffs per service, with the
per-service report as the summary.

> **Pattern: Fleet over a work queue**
> *When to use:* many independent, similar items. *Cost:* high in total, low
> per item. *Failure modes:* hidden coupling between items; no canary; results
> nobody verifies.

# Computer use and other interfaces

**Level 10.** Not every system has an API. **Computer-use** agents operate a
graphical interface the way a person does: take a screenshot, decide where to
click or what to type, act, take another screenshot.

## When to use it

Use computer use as a **last resort**, for legacy desktop applications,
websites without APIs, or end-to-end testing of a UI. Where an API or a
command line exists, use it: it is faster, cheaper, more reliable and easier
to secure.

## Making it reliable

- Prefer **structured views** when available (an accessibility tree or the
  page's DOM) over raw pixels.
- **Verify each step** by looking for an expected change ("the dialog
  closed", "row count went from 41 to 42") before moving on.
- Keep each session **short and scoped**; long UI sessions drift.
- Record screenshots for audit and debugging.

## Safety

The screen is untrusted content: a web page can display instructions. All of
Chapter 18 applies, plus: run the agent in a **dedicated virtual machine or
browser profile** with no access to the user's other sessions, and gate any
purchase, submission or message.

## Use case: data entry into a legacy desktop system

An insurer's claims system from 2004 has no API. A computer-use agent in an
isolated VM enters structured claims (already extracted and validated by a
Level 1 pipeline) into its forms, verifies each saved record by reading it
back from the screen, and stops for a person on any unexpected dialog. It is
slow compared with an API, but it runs unattended overnight, and the
validation upstream means the agent only has to *type*, not *decide*.

> **Pattern: GUI as a last-resort tool**
> *When to use:* no API exists. *Failure modes:* drifting long sessions;
> injection from on-screen text; acting without verifying the screen changed.

# Open problems and how to keep up

Agent engineering is young. Some problems are open as of this edition:

- **Reliability at length.** Success rates still fall as tasks get longer.
  Better context management, verification and decomposition help; nothing yet
  removes the effect.
- **Specification.** As checkers improve, the bottleneck becomes saying
  precisely what we want. Tools for writing, reviewing and testing
  specifications lag behind tools for writing code.
- **Injection-proof architectures.** Capability-based designs are promising
  but restrict what agents can do. Making them practical is ongoing work.
- **Evaluation of open-ended work.** Grading research reports or design docs
  still leans on model graders that need constant calibration.
- **Multi-agent economics.** Knowing in advance when more agents will pay for
  themselves remains largely empirical.

## How to keep learning

1. **Build the ledger.** Take one small task you understand fully and take it
   up the ladder: augmented model, workflow, agent, verified agent. You'll
   learn more from the jumps than from any book.
2. **Read transcripts weekly.** The best harness ideas come from watching
   agents stumble.
3. **Keep an eval for everything you ship,** and rerun it on every new model.
   Each new generation changes what is worth building yourself.
4. **Delete scaffolding.** Every model generation makes some harness tricks
   unnecessary. Re-measure, and remove what no longer earns its keep.

# Appendix A — Pattern catalog {.unnumbered}

| Pattern | Level | Use when | Main cost | Main risk |
|---|---|---|---|---|
| Augmented model + retrieval | 1 | One question, facts exist | 1 call | Retrieval misses |
| Structured output + validation | 1 | Code consumes the answer | Small | Trusting uncheckable values |
| Tool use | 2 | Live data or one action | Round trips | Vague tools; big results |
| Chain + gate | 3 | Known fixed steps | Latency | Compounding errors |
| Router | 3 | Known input classes | 1 extra call | Misroutes; no "other" |
| Parallel: sectioning | 3 | Independent aspects | N× tokens | Lossy merge |
| Parallel: voting | 3 | Noisy decisions | N× tokens | Correlated errors |
| Orchestrator–workers | 4 | Sub-tasks known at run time | Planner + N | Overlapping scopes |
| Evaluator–optimiser | 4 | Articulable rubric | 2× per round | Rubber-stamp evaluator |
| Agent loop | 5 | Next step depends on observation | Many calls | Wandering; runaway cost |
| Plan + replan | 5 | Long tasks; approval wanted | Small | Stale plan |
| Memory | 6 | Work across sessions | Storage | Hoarding; poisoning |
| Context management | 6 | Long runs | Engineering | Lossy summaries; cache breaks |
| Sub-agents | 7 | Reading-heavy separable work | More tokens | Bad briefs |
| Topologies | 7 | Specific coordination needs | Coordination | Shared-write chaos |
| Protocols (MCP, A2A) | 8 | Cross-team capabilities | Integration | Trusting remote output |
| Verification ensemble | 8 | Costly errors, checkable parts | Extra calls | Weak verifiers |
| Evals | 9 | Always | Task set + runs | Synthetic, uncalibrated |
| Blast-radius containment | 9 | Any tool use | Friction | Prompt as security boundary |
| Durable runs | 9 | Long runs; human waits | Infrastructure | Duplicate side effects |
| Observability + tuning | 9 | Production | Tracing | Per-call optimisation |
| Proposer + trusted checker | 10 | A checker exists | Writing the spec | Weak spec |
| Self-improvement | 10 | Recurring task families | Review | Overfitting; frame changes |
| Fleets | 10 | Many independent items | Total spend | Hidden coupling |
| Computer use | 10 | No API | Slow, costly | Drift; on-screen injection |

# Appendix B — Production readiness checklist {.unnumbered}

**Task and design**

- [ ] The task passes the four tests: complex, valuable, viable, recoverable.
- [ ] We chose the lowest ladder level that works, and wrote down why.
- [ ] "Done" is defined and checkable.

**Tools**

- [ ] Each tool has a clear description, strict schema and helpful errors.
- [ ] Results are short, paginated and free of unusable IDs.
- [ ] Side-effecting tools are idempotent and tagged.

**Safety**

- [ ] Least privilege per agent and sub-agent; read-only by default.
- [ ] No agent holds all three legs of the lethal trifecta unchecked.
- [ ] Irreversible actions need approval or a non-negotiable policy check.
- [ ] Code runs sandboxed; secrets are injected outside the model's reach.
- [ ] A red-team eval of injection attempts runs on every change.

**Reliability**

- [ ] Budgets on turns, tokens, time and money, with graceful wrap-up.
- [ ] Transcripts persisted; runs resumable; effects exactly-once.
- [ ] Context management for long runs; cache-stable prefix.

**Quality**

- [ ] An eval from real tasks, with outcome graders and a held-out set.
- [ ] We report pass^k for user-facing paths.
- [ ] Someone reads a sample of transcripts every week.

**Operations**

- [ ] Tracing with cost per completed task and escalation rate.
- [ ] A kill switch, and the ability to interrupt and redirect a run.
- [ ] An owner for every waiting approval.

# Appendix C — Anti-patterns {.unnumbered}

- **The agent-shaped hammer.** Building an agent for a task a single call or a
  chain would solve.
- **The prompt as the firewall.** "Never reveal secrets" in the system prompt,
  with the secrets in context.
- **Kitchen-sink tools.** Forty thin wrappers around an internal API, each a
  near-duplicate of another.
- **Silent tool errors.** Returning an empty result instead of an explanation.
- **The infinite loop with a credit card.** No turn, time or money budget.
- **Self-certification.** Trusting "all tests pass" from an agent that didn't
  run the tests, or that edited them.
- **The leaky brief.** A sub-agent prompt that refers to "the issue we
  discussed".
- **Editing the past.** Rewriting earlier turns, breaking caching and
  confusing the model.
- **Memory hoarding.** Saving everything; recalling noise.
- **Vibes-based evaluation.** Shipping because three demos looked good.
- **The weak contract.** A specification that a function which always fails
  would satisfy.

# Appendix D — Glossary {.unnumbered}

| Term | Meaning |
|---|---|
| Agent | A model that uses tools in a loop, choosing its own next step. |
| Augmented model | A model plus retrieval, tools and structured output. |
| Compaction | Summarising a long history into a dense state to continue from. |
| Context editing | Removing stale tool results or reasoning from the history. |
| Context engineering | Deciding what the model sees on each call, and in what order. |
| Dual-LLM pattern | A privileged planner that never reads untrusted text, plus a quarantined reader. |
| Eval | A set of tasks plus graders, run on every change. |
| Gate | A check between workflow steps, ideally in code. |
| Harness | The code around the model: loop, tools, context, policy. |
| Idempotency key | An ID that makes a repeated action a no-op. |
| Lethal trifecta | Private data + untrusted content + an outbound channel. |
| MCP | Model Context Protocol: a standard for exposing tools, resources and prompts. |
| pass@k / pass^k | At least one of k attempts succeeds / all k succeed. |
| Progressive disclosure | Keeping short descriptions in context and loading details on demand. |
| Programmatic tool calling | The model writes code that calls tools; only final output returns. |
| Skill | A folder of instructions and scripts an agent loads when relevant. |
| Sub-agent | An agent started by another, with a fresh context and a brief. |
| Trajectory | The sequence of turns and tool calls for one task. |
| Trusted checker | A component whose verdict you accept: tests, compiler, proof checker. |
| Workflow | Code decides the steps; models fill them in. |

# Appendix E — Further reading {.unnumbered}

These are works and ideas referred to in the text, listed by name so you can
find them when you're back online.

- *Building effective agents*: Anthropic's engineering guide to workflows
  versus agents (2024), the source of the workflow taxonomy in Part II.
- *ReAct: Synergizing Reasoning and Acting in Language Models*: Yao et al.,
  2022.
- *Self-Consistency Improves Chain of Thought Reasoning*: Wang et al., 2022.
- *Tree of Thoughts*: Yao et al., 2023.
- *Reflexion: Language Agents with Verbal Reinforcement Learning*: Shinn et
  al., 2023.
- *Voyager: An Open-Ended Embodied Agent with Large Language Models*: Wang et
  al., 2023.
- *Model Context Protocol* specification (2024 onward).
- *Agent2Agent (A2A)* protocol (2025 onward).
- Simon Willison's writing on prompt injection, the dual-LLM pattern and the
  "lethal trifecta".
- *Defeating Prompt Injections by Design* (CaMeL): Google DeepMind, 2025.
- *τ-bench*: Sierra, 2024, which popularised pass^k for agent reliability.
- *SWE-bench*: Jimenez et al., 2023, a benchmark of real GitHub issues for
  coding agents.
- The Rattle repository's guide and threat model, for the verified-ledger case
  study in Chapter 21.
