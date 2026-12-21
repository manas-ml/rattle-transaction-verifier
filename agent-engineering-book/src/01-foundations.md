# Part I — Foundations {.unnumbered}

# The augmented model

**Level 1.** Before there is an agent there is an *augmented model*: a language
model plus the three things that make it useful in a system: **context** (what
it knows right now), **tools** (what it can do), and **structure** (a shape its
answer must take). Every pattern in this book is built from these parts.

## Anatomy of one call

```
+---------------- context ----------------+
| system prompt                           |
| tool definitions                        |
| conversation so far                     |
| tool results                            |
+-----------------------------------------+
                    |
                    v
              +-----------+
              |   model   |
              +-----------+
                    |
         +----------+----------+
         v                     v
   text or a             tool call(s):
   structured answer     name + JSON args
```

The model never *does* anything. It emits text and tool calls. Your harness
decides what happens next: show the text, run the tool, refuse, ask a human.
Keep that split in mind; it is the root of almost every safety and reliability
technique later in the book.

## Three properties of the model you design around

1. **It is stateless.** Each call sees only its context. "Memory" is whatever
   you put back in.
2. **It is probabilistic.** The same input can give different outputs. Design
   for variance: validate, retry, vote, verify.
3. **Its attention is finite.** Longer context costs more, is slower, and past
   some point dilutes attention to what matters. Context is a budget, not a
   bucket.

## Retrieval: the first augmentation

The simplest useful augmentation is retrieval. You fetch relevant documents and
put them in context before asking.

```python
def answer(question):
    # keyword, vector, or hybrid search
    passages = search_index(question, k=8)
    prompt = render(SYSTEM, passages, question)
    return llm(prompt, output_schema=AnswerWithCitations)
```

Practical rules:

- **Hybrid search beats either alone.** Keyword search finds exact identifiers
  ("SKU-4471", an error code); vector search finds paraphrases.
- **Retrieve small, cite exactly.** Chunk documents into passages, give each an
  ID, and require the answer to cite IDs. Citations make answers checkable.
- **Let the model say "not found".** An explicit `answer: null` path in the
  schema is cheaper than a confident wrong answer.

## Use case: internal policy Q&A

An HR team wants employees to ask "how many days of parental leave do I get in
Ireland?" The documents are 300 pages of policy.

- **Level 1 design:** hybrid retrieval over policy passages, one model call, a
  schema of `{answer, citations[], confidence: low|medium|high}`.
- **Why not an agent:** the task is a single lookup. An agent would add
  latency and cost without improving answers.
- **What makes it good:** citations rendered as links; `low` confidence routes
  to a human; an evaluation set of 50 real questions with known answers
  (Chapter 17) is rerun on every prompt change.

> **Pattern: Augmented model**
> *When to use:* a single question with a single answer, given the right facts.
> *Cost:* one call. *Failure modes:* retrieval misses (fix the index, not the
> prompt); answering beyond the passages (require citations; allow "not found").

# Context engineering basics

**Level 1.** Prompt engineering asks "what words should I write?" Context
engineering asks the bigger question: **what should the model see on this call,
in what order, and what should it not see?**

## The system prompt is a contract

A good system prompt reads like a brief to a capable new colleague:

- **Role and goal:** who the model is acting as and what "done" means.
- **Context the model can't guess:** the users, the domain, house conventions.
- **Constraints:** what it must never do, and *why* (reasons generalise better
  than bare rules).
- **Output contract:** the exact shape of the answer.

Write at the right altitude. Too low ("if the user says X, reply Y") and it is
brittle; too high ("be helpful") and it says nothing. Aim for principles plus a
few concrete examples of the hard cases.

## Order and structure

- Put **stable** content first (role, rules, tool definitions) and **volatile**
  content last (the user's question, today's date, fresh tool results). Many
  platforms cache the stable prefix, which cuts cost and latency sharply; any
  change early in the prompt invalidates everything after it.
- Separate kinds of material with clear delimiters (headings or tags such as
  `<document id="7">`). The model then knows what is an instruction and what is
  data, which matters for security too (Chapter 18).
- Give **examples of the edge cases**, not of the easy case. Three good
  examples beat thirty mediocre ones.

## Structured outputs

When code consumes the answer, ask for JSON against a schema, and use your
platform's schema enforcement if it has one. Otherwise, validate and retry:

```python
for attempt in range(3):
    raw = llm(prompt, output_schema=Invoice)
    ok, errors = validate(raw, Invoice)
    if ok:
        return raw
    # tell the model what was wrong, then retry
    prompt = prompt + feedback(errors)
raise ExtractionFailed(errors)
```

Design schemas for the model, not just for your database: use descriptive
field names, enums instead of free text, and an explicit `null`/`unknown`
value where the information may be absent.

## Use case: invoice extraction

A finance team receives 2,000 PDF invoices a month in 40 layouts.

- Schema: supplier, invoice number, dates, currency (enum), line items, totals,
  and `issues[]` for anything odd.
- **Deterministic checks after the model:** line items must sum to the
  subtotal; tax must match the rate; currency must be on the allow-list. Every
  failed check is a reason to retry with feedback, or to send it to a human.
- Lesson: the model extracts; **code verifies**. That division of labour
  returns in every chapter, all the way to Chapter 21.

> **Pattern: Structured output with validation**
> *When to use:* any answer that code reads. *Cost:* small. *Failure modes:*
> schema too strict to express reality (add `unknown`); trusting values that
> code could have checked.

# Designing tools: the agent–computer interface

**Level 2.** Tools let the model act: query a database, call an API, run code.
A tool is an interface designed for a very particular user, one who reads every
word of the documentation every time, takes it literally, and cannot ask
follow-up questions. Treat tool design as seriously as API design for humans.

## Anatomy of a good tool

```yaml
# The same JSON Schema, shown as YAML so the long
# description can wrap. ">" folds lines into one.
name: search_customers
description: >
  Find customers by name, email or account ID.
  Returns at most 20 matches, newest first.
  Use get_customer for full details of one
  customer.
input_schema:
  type: object
  properties:
    query:
      type: string
      description: >
        Name, email, or account ID such as ACC-1042
    status:
      type: string
      enum: [active, closed, any]
      default: active
  required: [query]
  additionalProperties: false
```

Guidelines that matter in practice:

1. **Name and describe for the model.** Say what the tool does, what it
   returns, its limits, and which sibling tool to use instead for related jobs.
2. **Few, meaningful tools beat many thin ones.** `schedule_meeting` (which
   checks availability and books) is better than `list_users`, `get_calendar`,
   `create_event` for a model that would otherwise chain all three.
3. **Return what the model needs, not what your API returns.** Strip IDs it
   can't use, resolve codes to names, keep results short, and paginate with a
   clear "47 more; pass `page: 2`".
4. **Errors are instructions.** `"Error 400"` teaches nothing. Write
   `"No customer matches 'Jon Smith'. Try the email address, or search_customers
   with status: 'any' to include closed accounts."`
5. **Make actions idempotent where you can.** Accept a client-supplied
   `request_id` so a retried call doesn't charge a card twice.
6. **Mark what is safe.** Tag read-only tools as parallel-safe and actions with
   side effects as needing care; the harness uses these tags (Chapter 9).

## A general tool versus dedicated tools

A shell or code-execution tool gives the model enormous reach with one
definition. But to the harness every call looks the same: an opaque string. A
dedicated tool gives the harness a typed, action-specific hook it can **gate,
audit, render, or run in parallel**.

> Start general for breadth. Promote an action to a dedicated tool when you need
> to gate it (it's hard to reverse), check it (an `edit` tool can refuse to
> overwrite a file that changed since it was read), render it (a question to
> the user shown as a dialog), or schedule it (parallel-safe reads).

## The tool loop in one picture

```
user ──▶ model ──tool call──▶ harness ──▶ tool
          ▲                       │
          └──── tool result ──────┘

(repeat until the model answers)
```

At this level the loop is short: usually one or two calls. Chapter 9 makes it
open-ended.

## Use case: account lookup for a sales assistant

A salesperson asks: "What plan is ACME on, and when does it renew?"

- Tools: `search_customers`, `get_customer` (plan, renewal date, owner), and
  nothing that writes.
- One or two tool calls, then an answer citing the record.
- **Safety by construction:** with no write tools, the worst case is a wrong
  answer, not a wrong action. Start every new deployment read-only, and add
  write tools only with the controls in Chapter 18.

> **Pattern: Tool use**
> *When to use:* the answer depends on live data or the task needs an action.
> *Cost:* one round trip per call. *Failure modes:* vague descriptions (the
> model picks the wrong tool); huge results that flood the context; unhelpful
> errors that stop the model from recovering.
