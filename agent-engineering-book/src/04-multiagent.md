# Part IV — Multi-agent systems {.unnumbered}

# Sub-agents and context isolation

**Level 7.** The first and most useful reason for more than one agent is not
"teamwork". It is **context isolation**. A sub-agent starts with a clean
context, spends as many tokens as it needs reading and exploring, and returns
only a compact result. The lead agent's context stays small and focused.

```
lead agent (small, focused context)
 │ brief: goal, scope, done_when, format
 │
 ├─▶ sub-agent A: reads 60 files
 │      └─▶ returns a 300-word finding
 ├─▶ sub-agent B: runs 25 searches
 │      └─▶ returns a 300-word finding
 └─▶ sub-agent C: runs benchmarks
        └─▶ returns a table + verdict

lead integrates three short results,
then decides the next step
```

## What to delegate

Delegate a task when it is:

- **Self-contained:** it can be described without the whole conversation.
- **Reading-heavy:** the inputs are big; the useful output is small.
- **Parallelisable:** several such tasks can run at once.

Keep in the lead: decisions that need the whole picture, anything that writes
to shared state, and anything a person is waiting on.

## The briefing is everything

A sub-agent knows **nothing** but its brief. The most common failure is a
brief written as if the sub-agent had read the conversation. A good brief:

```text
Goal: Find every place the payment service
  retries HTTP calls, and say for each whether
  the retry is idempotent-safe.
Context: We are about to add request
  deduplication. The service is in services/pay/.
Scope: Read-only. Do not edit files. Ignore
  vendored code under third_party/.
Done when: You have checked every call site
  found by searching for "retry".
Return: A table (file:line, call,
  safe? yes/no/unclear, one-line reason),
  then a list of anything you could not
  determine.
```

## The result contract

Tell sub-agents what to return, and to **separate findings from guesses**. The
lead should treat a sub-agent's report like a colleague's: useful, but not
verified. Facts that matter get checked (Chapter 16).

## Cost

Multi-agent systems spend more tokens in total, often several times more than
a single agent, because each sub-agent rebuilds context. They save **wall-clock
time** (parallelism) and **lead-context quality**. Use them when those are
worth the tokens: broad research, large codebases, many independent items. A
cheaper, faster model is often fine for reading-heavy sub-agents.

## Use case: deep research

"What are the trade-offs of the three main approaches to column-level
encryption in Postgres, with production experience reports?"

1. The lead plans 6 research threads (each approach × docs/experience).
2. Six sub-agents search and read in parallel, each returning claims with
   source links, and a separate list of contested points.
3. The lead spots a contradiction between two threads and spawns a seventh
   sub-agent to resolve it.
4. The lead writes the report; a final verification pass (Chapter 16) checks
   that every cited claim appears in its source.

> **Pattern: Sub-agents for isolation**
> *When to use:* reading-heavy, separable sub-tasks. *Cost:* more total tokens,
> less wall-clock. *Failure modes:* briefs that assume shared context; lead
> trusting unverified reports; sub-agents editing shared state at once.

# Multi-agent topologies

**Level 7.** Beyond a lead with helpers, there are a handful of shapes for
multi-agent systems. Each has a coordination cost, so choose one for a reason.

## Hierarchy (lead and workers)

The default (Chapter 13). Clear authority, easy to reason about. Can be nested
(a worker becomes a lead for its own helpers) but each level adds latency and
lossy summarisation; two levels is usually enough.

## Pipeline (assembly line)

Specialised agents in a fixed order, each consuming the previous one's
artefact: *spec writer → implementer → test writer → reviewer*. It is a
workflow (Part II) whose steps are agents. Good when the artefact between
stages is well defined (a spec, a diff, a report).

## Blackboard

Agents share a common workspace (a document, a database, a task board) and
act when they see something they can contribute to. Flexible, but needs
**rules for claiming work** (so two agents don't do the same thing) and for
conflicts. Good for long-running, loosely coupled work: a triage board where
specialist agents pick up tickets.

## Debate and critique

Two or more agents argue positions or critique each other's answers, and a
judge (a model or a person) decides. It can surface considerations a single
agent misses. It is **not** a substitute for verification: persuasive is not
the same as correct. Use it to widen the search, not to settle facts.

## Handoffs

An agent transfers the conversation, with its context, to a specialist (the
billing agent hands to the refunds agent). The receiving agent needs a
**structured handoff note** (customer, issue, what's been tried, what's been
promised), not just the raw transcript.

## When multi-agent hurts

- Tasks with **tight coupling**, where every step depends on the last. One
  agent with good context management does better.
- Many agents **writing the same artefact**. Merge conflicts and inconsistent
  style follow. Give each agent disjoint ownership, or have one writer.
- When **the coordination tokens exceed the work tokens**. Measure it.

## Use case: incident response

A production alert fires. A **triage lead** reads the alert and recent
deploys, then spawns three read-only investigators: logs, metrics, recent code
changes. Their reports go on an **incident blackboard** (a shared document).
The lead proposes a mitigation (roll back deploy 4812) and **stops for a human
to approve**, because rollback is an action with blast radius. After approval,
a separate, narrowly-permissioned **operator agent** executes the rollback and
watches the error rate. The read-only investigators never hold the rollback
permission: topology doubles as a security boundary.

> **Pattern: Topology choice**
> *When to use:* hierarchy by default; pipeline for staged artefacts;
> blackboard for loosely coupled ongoing work; debate to broaden, never to
> decide facts. *Failure modes:* coordination overhead; shared-write chaos.

# Protocols and interoperability

**Level 8.** Once agents and tools come from different teams and vendors, you
need **protocols**: agreed ways to describe and call capabilities.

## Agent-to-tool: the Model Context Protocol

The **Model Context Protocol (MCP)**, introduced in late 2024 and now widely
adopted, standardises how an application exposes capabilities to a model
host. An MCP server offers:

- **Tools**: callable actions with JSON schemas.
- **Resources**: readable data (files, records) addressed by URI.
- **Prompts**: reusable prompt templates.

Write a capability once as an MCP server, and any MCP-capable agent host can
use it. Design MCP tools by the rules of Chapter 3; a protocol does not make
a badly designed tool good.

## Agent-to-agent protocols

Protocols such as **Agent2Agent (A2A)**, announced in 2025, describe how
independent agents discover each other (an "agent card" listing skills and
endpoints), delegate tasks, and exchange messages and artefacts, including
long-running tasks with status updates. They matter when the other agent is
**opaque**: another organisation's system whose internals you can't see.

## Trust crosses the wire

A protocol connects systems; it doesn't make them trustworthy.

- **Treat every tool result and every remote agent's message as untrusted
  data.** A third-party MCP server or a partner's agent can return text
  crafted to hijack yours (Chapter 18).
- **Pin and review** the servers you connect: their tool descriptions are part
  of your prompt.
- **Least privilege per connection:** a reporting agent's connection to the
  CRM should be read-only, scoped to the fields it needs.
- **Authenticate both ways** and log every cross-boundary call.

## Use case: an integration hub for an enterprise

A company exposes its ticketing system, wiki, CRM and data warehouse as four
MCP servers, each owned by the team that owns the system, each with its own
permission scopes. Any internal agent, from a coding agent to a sales
assistant, connects to what its role permits. A procurement agent at a
supplier talks to the company's purchasing agent over an agent-to-agent
protocol: it can submit quotes and query order status, nothing else.

> **Pattern: Protocol boundaries**
> *When to use:* capabilities shared across teams or organisations. *Cost:*
> integration work, paid once. *Failure modes:* treating remote output as
> trusted; over-broad scopes; unreviewed third-party tool descriptions.

# Verification ensembles

**Level 8.** Models are fluent, and fluency is not correctness. This chapter
is about systems where **some components produce and others check**.

## The verification ladder

From strongest to weakest:

1. **A trusted checker**: a compiler, a test suite, a type checker, a proof
   checker, a database constraint, an arithmetic check. Binary and reliable
   within its scope. Chapter 21 takes this to its limit.
2. **Execution against reality**: run it and observe: render the page, call
   the API in a sandbox, replay the transaction.
3. **Independent model verification**: a fresh model call that sees the claim
   and the evidence, but not the producer's reasoning, and must quote evidence
   for its verdict.
4. **Self-review**: the same model rereads its own work. Cheapest, weakest:
   it tends to agree with itself.

Climb as high as the property allows. Use models to check what code can't.

## Generator–verifier

```python
candidates = parallel(
    [llm(solve(task)) for _ in range(4)])
# the checker: tests, constraints, a compiler...
scored = [(c, checker(c)) for c in candidates]
passing = [c for c, ok in scored if ok]
if passing:
    return pick_best(passing)
return escalate(task, scored)
```

When a cheap, reliable checker exists, **sampling several candidates and
keeping one that passes** is one of the most effective techniques available.
It turns a model that is right 60% of the time into a system that is right far
more often, provided the checker is trustworthy.

## Claim-level verification

For long outputs (reports, reviews), verify **claims, not documents**: extract
each factual claim, then check each one separately against its cited source,
and drop or flag the ones that fail. This catches the confident fabrication
that a whole-document "looks good?" check misses.

## Rubric graders and outcomes

For work with no binary check, a grader model scores the output against a
rubric of 5–10 concrete, independently gradable criteria, and the agent keeps
working until every criterion passes or the budget ends. Some agent platforms
offer this as a built-in "outcome" loop. Watch for graders that drift lenient:
calibrate them against human grades (Chapter 17).

## Use case: reconciling two ledgers

A finance agent reconciles a bank statement with the general ledger: 4,000
lines, 37 mismatches.

- The agent proposes a match or an explanation for each mismatch.
- **Code verifies every proposal**: amounts equal, dates within tolerance,
  the explanation's cited document exists and contains the amount.
- Proposals that fail go back to the agent once, then to a person.
- The final report states how many matches were verified by code and how many
  rest on the agent's judgement. That split is what the controller signs off.

> **Pattern: Verification ensemble**
> *When to use:* whenever errors are costly and any part of the output is
> checkable. *Cost:* extra calls; often less than the cost of errors.
> *Failure modes:* model verifiers that agree with fluent nonsense; checkers
> that check the wrong property (Chapter 21).
