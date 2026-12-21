# Part III — Autonomous agents {.unnumbered}

# The agent loop

**Level 5.** An agent is a model using tools **in a loop**, choosing each next
action from what it observed, until it decides the task is done. The code is
short. The engineering is in everything around it.

```python
def run_agent(task, tools, budget):
    messages = [system(SYSTEM_PROMPT), user(task)]
    while True:
        reply = llm(messages, tools=tools)
        messages.append(reply)       # append-only
        if reply.stop_reason == "end_turn":
            return reply.text
        if budget.exhausted():
            # ask for a final report, don't just stop
            return wrap_up(messages)
        # run calls, in parallel where safe
        results = execute_all(reply.tool_calls)
        # all results go back in one message
        messages.append(tool_results(results))
```

This is the same shape as the ReAct pattern from the research literature
(reason, act, observe, repeat). Current models interleave reasoning between
tool calls by themselves, so you rarely need to prompt for "Thought:" lines.

## The six things a real loop needs

1. **A clear stopping condition.** "Done" should be checkable: tests pass, the
   file exists, the form is submitted. Say in the task what done means.
2. **Budgets.** Hard limits on turns, tokens, wall-clock time and money. When
   one runs out, ask the model for a final report rather than cutting it off,
   so you know where it got to. Some platforms let you tell the model its
   remaining budget so it can pace itself.
3. **Error handling as observation.** A failed tool call is information.
   Return it as a tool result marked as an error, with a helpful message, and
   let the model adapt. Raise exceptions only for harness failures.
4. **Parallel tool calls.** Run independent calls concurrently and return all
   results together. Serialise calls the harness can't prove are safe to run
   together.
5. **Permission checks.** Before executing, the harness checks each call
   against policy: allow, deny, or ask a human (Chapter 18).
6. **Append-only history.** Don't rewrite earlier turns. It keeps caching
   effective, keeps the model's own earlier reasoning consistent, and gives you
   an audit log. Manage size with the techniques in Chapter 12.

## Ground truth inside the loop

An agent is only as good as its feedback. The single most effective thing you
can do for a coding agent is give it a way to **check its own work**: run
tests, type-check, lint, render the page and look at it. Agents with a ground
truth converge; agents without one wander and then confidently report success.

## Use case: fix the failing build

Task: "CI is red on `main`. Find out why and fix it."

- Tools: read file, search code, edit file, run command (sandboxed, no
  network), and git status/diff.
- Done when: the test command exits 0, and the diff touches no test
  expectations (unless the task says otherwise).
- Budget: 60 turns, 30 minutes.
- Guardrails: no `git push`; edits outside the repo are denied.
- What you watch for in transcripts (Chapter 17): did it reproduce the failure
  before changing code? Did it run the tests after? Did it "fix" a test by
  deleting the assertion? The last is why "done" includes "no test
  expectations changed".

> **Pattern: Agent loop**
> *When to use:* the next step depends on what the last step revealed, many
> times over. *Cost:* many calls; costs grow with context length. *Failure
> modes:* no ground truth (wandering); no budget (runaway cost); claiming
> success without checking.

# Planning

**Level 5.** Long tasks need a plan the agent can follow, show and revise.

## Plan, act, replan

```
task
  ▼
plan (ordered steps, each with done_when)
  ▼
execute step k ◀──────────────────────┐
  ▼                                   │
observe                               │
  ▼                                   │
still on track? ── yes: step k+1 ─────┤
  │ no                                │
  ▼                                   │
revise the remaining plan ────────────┘
```

Rules of thumb:

- **Keep the plan as state, not as prose.** A to-do list the agent updates
  with a tool (`todo_write`) or in a file is visible to people, survives
  context compaction, and helps the agent itself to stay on course.
- **Plan coarse, act fine.** Five to ten steps with clear outcomes beat fifty
  micro-steps that are out of date after the first surprise.
- **Replanning is normal.** Prompt for it explicitly: "If what you learn
  invalidates the plan, update the plan before continuing."
- **Make checkpoints where a human can steer.** For costly or risky work,
  have the agent produce the plan, stop, and continue after approval.

## Search-based planning

Some research systems explore several candidate plans or partial solutions and
pick the best (tree search over "thoughts", self-consistency across sampled
reasoning paths). They help where a candidate can be **scored** cheaply: a
test suite, a game state, a proof checker. Without a scorer they only multiply
cost. In practice, most production agents use one plan plus replanning, and
use sampling or search only at specific hard steps.

## Use case: migrating a database schema

Task: "Move `orders.customer_name` into a separate `customers` table without
downtime."

The agent first writes a plan: add the table, dual-write, backfill in batches,
switch reads, verify counts, remove the old column. It stops for approval
because the steps are irreversible in production. After approval it executes
step by step, ticking items off. When the backfill finds 312 orders with no
matching customer, it **revises the plan**, adding a step to create
placeholder customers and flag them for review, rather than pressing on.

> **Pattern: Plan-and-execute with replanning**
> *When to use:* tasks of more than a handful of steps, or where a person
> wants to approve the approach. *Cost:* small. *Failure modes:* stale plans
> nobody updates; plans so detailed they break on first contact.

# Memory

**Level 6.** The model is stateless, so memory is something you **build**:
decide what to keep, where, and when to bring it back.

## Four kinds of memory

| Kind | Holds | Lives in | Example |
|---|---|---|---|
| Working | The current task | The context window | The last 30 tool results |
| Scratchpad | Notes for this task | Files or a notes tool | `progress.md`, the to-do list |
| Long-term: episodic | What happened before | A store with search | "Last week's deploy failed on the cache step" |
| Long-term: semantic and procedural | Facts and how-tos | Files, a database, skills | "Use `make ci`, not `npm test`"; a runbook |

## Writing memory: the hard part

Reading memory is just retrieval. **Writing** is where systems go wrong: they
save too much (noise drowns signal), save guesses as facts, or save things that
go stale.

A workable write policy:

- **Save decisions and lessons, not transcripts.** "The staging DB needs the
  VPN" is worth saving; the 40 tool calls that discovered it are not.
- **Record provenance and date.** "(learned 2026-11-03 from a failed run)"
  lets later readers judge staleness.
- **Prefer updating to appending.** One correct line beats five
  contradictory ones.
- **Let people see and edit memory.** A plain-text memory directory that a
  person can read is a feature: it is debuggable and correctable.
- **Treat memory as untrusted input** if anything untrusted could have written
  to it (Chapter 18). Memory poisoning is a real attack.

## Use case: a personal operations assistant

An assistant for an engineering manager handles calendar, status reports and
reminders over months.

- **Working memory:** the current request.
- **Scratchpad:** a per-task notes file it writes as it goes.
- **Semantic memory:** `memory/people.md` (who owns what), `memory/prefs.md`
  ("no meetings before 10:00", "weekly report goes to #eng-leads on Fridays").
- **Episodic memory:** a searchable log of past reports, so "how did we
  describe the outage last month?" works.
- At the end of each task the assistant proposes memory updates, and they are
  shown to the user. Six months in, its memory is a document the manager
  trusts, because they can read it.

> **Pattern: Agent memory**
> *When to use:* work spans sessions, or the agent should learn preferences.
> *Cost:* storage plus retrieval. *Failure modes:* hoarding; stale facts;
> poisoned memories.

# Long-horizon context management

**Level 6.** Agents that run for hours generate far more tokens than any
context window holds, and long before the limit, a context full of stale tool
output makes a model slower, costlier and less focused. This chapter is about
keeping the context **small, relevant and stable**.

## Technique 1: clear what's stale

Old tool results are the bulk of a long transcript and rarely needed again.
**Context editing** replaces old tool results (and, optionally, old reasoning)
with short placeholders such as "[result cleared; re-run the tool if needed]".
Some platforms do this server-side by threshold; otherwise do it in your
harness. Cheap, and it keeps the conversation's structure intact.

## Technique 2: compact

When you approach the limit, **summarise** the history so far into a dense
state description (goal, decisions made, current plan, open problems, key file
paths) and continue from that. Server-side compaction exists on some
platforms; a harness can do it with a single model call. Write the summary
prompt carefully: compaction that loses the plan or a constraint causes the
classic "agent forgot what it was told" failure.

## Technique 3: take notes outside the context

Have the agent keep its own durable notes: a `progress.md`, a to-do list, a
decisions log. After compaction, or in a fresh session, it rereads them. This
is the simplest robust technique and it works on any platform.

## Technique 4: load just in time

Don't preload everything the agent *might* need:

- **Progressive disclosure with skills:** keep a one-line description of each
  skill (a folder of instructions and scripts) in context, and let the agent
  read the full instructions only when a task calls for that skill.
- **Tool search:** with hundreds of tools, put only a search tool and a few
  core tools in context; the agent discovers and loads others by need.
- **References, not contents:** give file paths and IDs, and let the agent
  read what it needs.

## Technique 5: compute instead of reading

If the agent needs to sum 10,000 rows, it should write and run code over
them, not read them. **Programmatic tool calling** takes this further: the
model writes a script that calls tools in a loop, and only the script's final
output enters the context, not every intermediate result.

## Technique 6: isolate in sub-agents

Give a self-contained, reading-heavy sub-task to a sub-agent with its own
fresh context, and get back only a summary (Chapter 13).

## Design for the cache

Long-running agents re-send their prefix on every call. Platforms that cache
prefixes make that cheap, **as long as the prefix doesn't change**. So:

- Keep the system prompt and tool list fixed for the whole session.
- Add instructions mid-session as new messages, not by editing the system
  prompt.
- Add tools by appending (tool search), not by swapping the list.
- Don't switch models mid-session; use a sub-agent for the cheaper model.

## Use case: a six-hour framework upgrade

An agent upgrades a large web application across a major framework version.

- It starts by writing `UPGRADE_PLAN.md` and a checklist of 140 files.
- Old test logs are cleared after each step; the full log is saved to disk, so
  the agent can grep it if needed.
- Every ~150k tokens the context is compacted; the agent then rereads the plan
  and the checklist.
- Codemods are written and run as scripts, so 90 mechanical edits cost a few
  thousand tokens instead of 90 tool round-trips.
- A sub-agent investigates each of the three trickiest breakages in isolation
  and reports a diagnosis.

> **Pattern: Context budget management**
> *When to use:* any agent run longer than a few dozen turns. *Cost:* some
> engineering. *Failure modes:* summaries that drop constraints; edits to the
> prefix that destroy caching; notes the agent never rereads.
