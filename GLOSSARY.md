# Glossary of proof terms

Each term has a short meaning and an example from this ledger.

| Term | Meaning | In our code |
|---|---|---|
| **Specification (spec)** | A precise statement of what code should do, separate from how it does it. | `ledger/specs/Lib.antt` defines `balance`, `total` and `LIMIT`. |
| **Contract** | The spec attached to one function: what it assumes and what it guarantees. | The `ensures` clauses above each body in `ledger/src/lib.rt`. |
| **`requires` (precondition)** | What a caller must prove before calling. Nothing checks it at run time. | None. Our functions accept any input and report bad input as an error value instead. |
| **`ensures` (postcondition)** | What holds whenever the function returns. | `ensures conserved { result ≡ Ok tt → specs.total self.new.balances ≡ specs.total self.old.balances }` |
| **`result`** | The returned value, inside an `ensures`. | `result ≡ Err types.Overflow` |
| **`old` / `new`** | Through a `&mut`, the value before the call and after it. | `self.old.balances`, `self.new.balances` |
| **`now`** | Through a `&`, the value it points to. | `self.now.balances` in `balance` |
| **Proposition** | A statement that may be true or false and can be proved. Contract text is a proposition; it never runs. | `amount ≤ specs.balance self.old.balances from` |
| **`≡`, `≢`** | Equal, not equal. | `j ≢ id` |
| **`→`** | Implies. `A → B → C` reads "if A and B, then C". | `result ≡ Ok tt → from ≢ to → …` |
| **`×`, `⊎`** | And, or. | `(from ≡ to ⊎ … < specs.LIMIT)` |
| **`(j : ℕ) → …`** | "For every natural number j, …" (a universal statement). | the `others` clauses |
| **ℕ** | Natural numbers 0, 1, 2, … with no upper limit. A `u64` is seen as a ℕ below 2^64. Subtraction stops at 0. | `total` returns a ℕ, so the spec cannot overflow. |
| **Proof obligation / goal** | A fact the compiler needs proved before it accepts the code. Each `ensures` and each `+`, `-`, `[i]` makes some. | `current - amount` makes a goal "does not go below 0". |
| **Known facts** | What is true at a point in the code, that a proof may use (`known.…`). | After `if current < amount { return … }`, it is known that `amount ≤ current`. |
| **Tactic** | A procedure that searches for a proof automatically. | `omega` (arithmetic), `grind`, `auto` |
| **Default tactic / rule set** | The tactic tried on every goal not proved by hand, with the lemmas it may use. | `pub ruleset default_tactic = (auto, elements, lengths, total-set)` |
| **Lemma** | A helper fact, proved once and reused. | `total-set`: writing `v` into slot `i` changes the total by `v` minus the old value. |
| **Induction (by recursion)** | Prove a fact for the empty list, then for `x ∷ xs` assuming it for `xs`. In AnTT the assumption is a recursive call. | `total-set (x ∷ xs) (suc i) v bound = omega (total-set xs i v (omega bound))` |
| **`absurd`** | Closes a case that can't happen because the facts contradict each other. | `total-set [] i v bound = absurd omega`: no index is below the length of an empty list. |
| **`abbrev`** | A definition that proofs may look inside. | `abbrev pub total` |
| **Hole (`?`)** | An unfinished part of a proof; the build prints what is needed there. Not allowed in the final version. | — |
| **Axiom** | A fact assumed without proof. We use none. | — |
| **Verified / proved** | A normal `bazel build` (or `bazel test`) exited 0, so AnTT checked every goal. Nothing else counts. | — |
| **Trusted base** | What we must assume is correct because nothing checks it: AnTT, the front end, Bazel, the machine model, the `rattle` binary. | See `rattle/docs/THREAT_MODEL.md`. |
| **Contract too weak** | A contract that is proved but says less than you meant. Breaking the code on purpose tests for this. | Stage 5. |
