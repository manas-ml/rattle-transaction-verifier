---
title: "Advanced Agent Engineering"
subtitle: "Architecture patterns for LLM agents, from the first tool call to verified fleets"
date: "2026-12-21"
---

# How to read this book {.unnumbered}

This book is a ladder. Each chapter adds **one** idea on top of the previous
ones, and each idea comes with a use case where it earns its cost. Read it in
order the first time; later, use the pattern catalog in Appendix A to jump
straight to what you need.

The book is **provider-neutral**. Code is written as short, Python-like
pseudocode. `llm(...)` stands for "one call to whatever model API you use", and
`tools` is a list of tool definitions with a name, a description and a JSON
schema. Where a technique depends on a feature that only some platforms offer
(server-side compaction, tool search, managed sandboxes), the text says so and
describes how to build the same thing yourself.

It is also **offline**: nothing here needs a network connection, and every
diagram is plain text. It reflects practice as of late 2026. Model names,
prices and API details change quickly, so the book avoids them; the patterns
change slowly.

## The ladder {.unnumbered}

| Level | You add | Chapters | Typical use case |
|---|---|---|---|
| 1 | A model, a prompt, a structured answer | 1–2 | Extract fields from invoices |
| 2 | Tools | 3 | Look up a customer and quote their plan |
| 3 | Fixed workflows | 4–6 | Triage and answer support tickets |
| 4 | Workflows with a model in the control seat for one step | 7–8 | Multi-file refactor; contract redlining |
| 5 | An autonomous loop | 9–10 | Fix a failing test suite |
| 6 | Memory and long-horizon context | 11–12 | A six-hour framework upgrade |
| 7 | Sub-agents | 13–14 | Deep research across 40 sources |
| 8 | Protocols and verification ensembles | 15–16 | Reconcile two ledgers; cross-team tool hub |
| 9 | Production engineering: evals, security, durability, cost | 17–20 | An email agent you can actually ship |
| 10 | Frontier: verified agents, self-improvement, fleets, computer use | 21–25 | Formally verified code; 400-service migrations |

## The one rule {.unnumbered}

> **Use the lowest level that solves the problem.**

Every level up costs more tokens, more latency, more ways to fail and more
engineering. An agent is the right answer only when the task is (1) multi-step
and hard to specify in advance, (2) valuable enough to justify the cost,
(3) something models are actually good at, and (4) recoverable when it goes
wrong. If any of the four is "no", stay lower on the ladder.

## Conventions {.unnumbered}

- **Harness**: the code around the model that runs the loop, executes tools,
  manages context and enforces policy. Most of agent engineering is harness
  engineering.
- **Context**: everything the model sees on one call: system prompt, tool
  definitions, conversation, tool results.
- **Trajectory**: the full sequence of model turns and tool calls for one task.
- **Pattern boxes** end each chapter with *When to use*, *Cost*, and *Failure
  modes*.
