# Part V — Production engineering {.unnumbered}

# Evaluations

**Level 9.** Without evaluations you are guessing. Every prompt change, model
upgrade or new tool changes behaviour in ways you can't predict by reading.
An **eval** is a set of tasks with a way to grade the results, run on every
change.

## Layers of evaluation

| Layer | Tests | Grader | Example |
|---|---|---|---|
| Tool unit tests | Each tool alone | Code | `search_customers("ACC-1042")` returns one row |
| Single-step | One decision | Code or rubric | Given this ticket, the route is `billing` |
| Trajectory | The path taken | Code + rubric | Read the file before editing it; never called `delete` |
| Outcome | The end state | Code where possible | Tests pass; the refund exists exactly once |

Grade **outcomes** whenever you can: agents often find valid paths you didn't
anticipate, and over-specified trajectory checks punish them. Use trajectory
checks for **safety properties** ("never emailed an external address") and
efficiency.

## Building the task set

- **Start from reality:** real tickets, real bug reports, real user requests,
  with private data removed. Twenty real tasks beat two hundred synthetic
  ones.
- **Cover the edges:** ambiguous requests, missing data, tool failures,
  adversarial inputs, tasks that should be **refused or escalated**.
- **Write down what "correct" means** for each task before you run it.
- **Keep a held-out set** you don't tune against, to detect overfitting.

## Graders

- **Code graders** for anything checkable: state of a database, files, test
  results, exact values.
- **Model graders** with a rubric for judgement calls. Give them separate
  criteria, ask for a quoted reason per criterion, and calibrate: grade 50
  outputs by hand and measure agreement before trusting it.
- **Human review** for a sample of every run, and always for new failure
  types.

## Variance: pass@k and pass^k

Agents are stochastic. Run each task several times.

- **pass@k**: did *at least one* of k attempts succeed? Relevant when you can
  pick the best attempt (with a checker).
- **pass^k**: did *all* k attempts succeed? Relevant when a user gets one
  shot. A system that is right 90% of the time has pass^8 of about 43%. For
  customer-facing agents, pass^k is the honest number.

## Read the transcripts

Scores tell you *that* something changed; transcripts tell you *why*. Make
reading a sample of transcripts a routine. Most of the best harness fixes come
from noticing a recurring stumble: a tool description misread, an error
message that misled, a missing tool.

## Use case: evaluating a support agent

150 real conversations, anonymised, each with a checkable outcome (refund
issued or not, correct article linked, escalated when it should be). Each task
runs 4 times. Code grades outcomes against a mock backend; a calibrated rubric
grader scores tone and accuracy; a trajectory check asserts no refund above
the policy limit without approval. The team ships a change only if pass^4
doesn't drop and no safety check fails.

> **Pattern: Eval-driven development**
> *When to use:* always, before the second prompt change. *Cost:* the eval set,
> plus runs. *Failure modes:* synthetic tasks that miss real difficulty;
> uncalibrated model graders; reporting pass@k when users see pass^k.

# Security and safety

**Level 9.** An agent combines a component that **follows instructions found
in its input** with tools that **act in the world**. That combination needs its
own threat model.

## Prompt injection

**Direct injection:** the user tells the agent to ignore its rules. **Indirect
injection:** text inside a web page, email, document, tool result or memory
contains instructions, and the agent follows them. Indirect injection is the
serious one, because the attacker is not the user and the user may never see
the payload.

No prompt reliably prevents injection. Models are getting more resistant, and
classifiers help, but **treat resistance as defence in depth, not as the
defence**. Design so that a hijacked agent can't do much harm.

## The lethal trifecta

A useful rule (popularised by Simon Willison): an agent is dangerous when it
has all three of:

1. **access to private data**,
2. **exposure to untrusted content**, and
3. **a way to send data out** (email, web requests, even an image URL it can
   render).

With all three, an injected instruction can exfiltrate your data. **Remove at
least one leg** for any agent you can't fully trust: no outbound channels, or
no untrusted input, or no private data.

## Architectural defences

- **Least privilege.** Each agent and sub-agent gets only the tools and scopes
  its job needs: read-only by default, narrow write scopes, no ambient
  credentials.
- **Gate irreversible actions.** Sending, paying, deleting and publishing go
  through a dedicated tool that requires human approval or a policy check
  that can't be talked out of its decision.
- **Separate planning from untrusted data.** In the "dual LLM" pattern, a
  privileged model plans and calls tools but never reads untrusted text
  directly; a quarantined model processes untrusted text and returns only
  constrained values (a label, a number, a variable reference). Research
  designs such as CaMeL extend this with capability tracking: data from an
  untrusted source is tagged, and policy forbids tagged data from flowing into
  sensitive sinks.
- **Sandbox execution.** Run code and shell tools in containers or VMs with no
  network by default, an allow-list of hosts when needed, and no secrets
  inside.
- **Keep secrets out of the model's reach.** Inject credentials at the network
  boundary (a proxy adds the API key to outbound requests to one host), so the
  agent never sees them and can't leak them.
- **Audit everything.** Log every tool call with its arguments and the
  approving policy or person.

## Safety beyond attackers

Agents also cause harm by honest mistake: deleting the wrong branch, emailing
a draft to a customer. The same defences apply: reversible actions by default,
dry runs, approval for anything with blast radius, and a **kill switch**.

## Use case: an email and calendar agent

An assistant reads the user's email and can draft replies and book meetings.
Its inbox is full of untrusted content, and it holds private data, so the
outbound leg must be controlled:

- It can **draft** emails freely but **sending** requires the user's click.
- It can only book meetings with attendees already on the thread.
- Links and images in its drafts are rewritten through a link-checker; no
  auto-loaded remote images.
- Email bodies are processed by a quarantined step that returns structured
  fields (sender, request type, proposed times), not free text to the
  planner.
- A red-team eval of 60 injected emails runs on every change (Chapter 17).

> **Pattern: Contain the blast radius**
> *When to use:* any agent with tools. *Cost:* design work and some friction.
> *Failure modes:* relying on the prompt as the security boundary; ambient
> credentials; approval prompts so frequent that people click through them.

# Durable and long-running agents

**Level 9.** A demo agent runs in one process for two minutes. A production
agent may run for hours, wait days for a human, survive deploys and machine
restarts, and must never do the same irreversible thing twice.

## Make every step resumable

- **Persist the transcript after every turn** (an append-only event log). To
  resume, reload the log and continue the loop.
- **Checkpoint external state** at milestones: which records are migrated,
  which emails are sent.
- **Idempotency keys** on every tool with side effects: derive the key from the
  task ID and the step, so a replayed call is a no-op.
- **At-least-once tools, exactly-once effects.** Assume any call may be
  retried after a crash; make the effect happen once anyway.

Durable-execution engines (workflow systems that persist each step and replay
deterministically) are a good fit for the harness around an agent: each model
call and tool call becomes a recorded activity.

## Waiting well

- **Human approval** becomes a durable pause: persist the state, notify the
  person, resume when they answer, even if that's next week.
- **Slow tools** (a build that takes 20 minutes) should run **asynchronously**:
  the agent starts them, keeps working on other things, and receives the result
  as an event, rather than blocking the loop.
- **Schedules**: agents that run nightly are started by a scheduler with a
  fresh context and a durable memory (Chapter 11) rather than kept alive.

## Operating the fleet of runs

- Every run has an ID, a state (queued, running, waiting on a person,
  succeeded, failed, cancelled) and an owner.
- Runs time out and report. "Stuck" is a state you detect, not a surprise.
- You can **interrupt** a run and send it a message ("stop touching the
  payments module"), not just kill it.

## Use case: overnight vendor onboarding

Each night an agent processes new supplier applications: checks company
registries, validates bank details through a verification API, requests
missing documents by email, and opens accounts in the ERP.

- Each application is a separate durable run with an idempotency key, so a
  crash mid-way never creates a duplicate vendor.
- Requests for missing documents pause the run; the reply resumes it, days
  later.
- Opening the ERP account is the only irreversible action, and it requires
  the earlier verification step's recorded result.
- The morning report lists runs by state, with links to transcripts.

> **Pattern: Durable agent runs**
> *When to use:* runs longer than minutes, any human-in-the-loop wait, any
> irreversible effect. *Cost:* infrastructure. *Failure modes:* duplicated
> side effects on retry; runs that die silently; approvals that time out with
> no owner.

# Observability, cost and latency

**Level 9.** You can't improve what you can't see.

## Tracing

Trace every run as a tree of spans: the run, each model call (model, tokens
in/out, cached tokens, latency, stop reason), each tool call (arguments,
result size, duration, error), each sub-agent. Standard tracing formats such as
OpenTelemetry work well, and many model SDKs emit spans for you.

## The metrics that matter

- **Task success rate** (from evals and from production outcomes).
- **Cost per completed task**, not cost per call. A cheaper call that needs
  three retries isn't cheaper.
- **Latency to first useful output** and to completion.
- **Turns per task** and **tool error rate**, both early warnings of a confused
  agent.
- **Escalation rate**: how often a human had to step in.

## Levers, roughly in order

1. **Cache the prefix.** Stable system prompts and tool lists, append-only
   history (Chapter 12). Usually the largest free win for agents.
2. **Trim inputs.** Shorter tool results, cleared stale context, references
   instead of contents.
3. **Tune reasoning effort** per route. Many models let you trade depth of
   reasoning against cost and latency; simple routes rarely need the top
   setting.
4. **Batch** work that isn't interactive. Batch APIs are often much cheaper.
5. **Route by difficulty** to smaller models (Chapter 5), but measure first:
   a large model at lower effort often matches a small model at high effort,
   and keeps one cache.
6. **Parallelise** independent tool calls and sub-agents to cut wall-clock.
7. **Budgets** per task so the agent paces itself and nothing runs away.

Change one lever at a time and rerun the eval.

## Use case: halving the cost of a coding agent

A team's coding agent costs too much. Traces show: the system prompt includes
the current time (breaking the cache every call); tool results average 9,000
tokens (full file dumps); 30% of tasks run at maximum effort although they are
simple lint fixes. Fixes: move the time into the user message; return line
ranges with a "read more" option; route lint fixes to a lower effort setting.
Cost per completed task falls by more than half with no drop in eval score.
None of it touched the model or the main prompt.

> **Pattern: Measure, then tune**
> *When to use:* from the first production run. *Failure modes:* optimising
> cost per call instead of per task; changing several levers at once.
