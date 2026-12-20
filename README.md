# A formally verified money ledger in Rattle

A small in-memory ledger with three accounts, written in
[Rattle](https://github.com/anthropics/rattle). Balances are `u64` cents. The
operations are `balance`, `deposit`, `withdraw` and `transfer`. Errors are
values: `UnknownAccount`, `InsufficientFunds`, `Overflow`.

Every function has a contract, and the build proves that the code meets it for
**every** input, not just the ones the tests try. The final build has no proof
holes, no axioms, no `--unproved` or `proved = False`, and no unproved modules.

| Path | What it is |
|---|---|
| `ledger/src/lib.rt` | The code and its contracts (`ensures` clauses) |
| `ledger/specs/Lib.antt` | The vocabulary contracts use: `balance`, `total`, `LIMIT` |
| `ledger/proofs/Lib.antt` | The proofs: one lemma, `total-set`, plus the default tactic |
| `ledger/CONTRACTS.md` | The contracts in plain English |
| `ledger/demo/src/main.rt` | A short program that runs a fixed scenario |
| `docs/broken/` | Full verifier output for the deliberately broken versions |
| `GLOSSARY.md` | The proof terms used here, with examples from this code |

## How to run it

You need a Rattle compiler at `../rattle/rattle/build/rattle`, that is, this
repository and a clone of `anthropics/rattle` side by side. The repository has
no prebuilt releases, so the compiler comes from its bootstrap
(`cd rattle/rattle && ./bootstrap.sh`, see its README).

```sh
bazel build //ledger //ledger/demo   # verify the library and the demo; exit 0 = proved
bazel test //ledger:ledger_test      # verify and run the #[test] functions
bazel run //ledger/demo              # run the scenario
bazel run //ledger:ledger.dev        # fast recheck while editing (no verdict)
```

`.bazelrc` imports `../rattle/rattle/user.bazelrc`, as Rattle's own
`tests/outside` example does. In the cloud environment where this was built,
two hosts were blocked, so we used their official GitHub copies:

- `user.bazelrc` held
  `common --registry=https://raw.githubusercontent.com/bazelbuild/bazel-central-registry/main/`
- Bazelisk ran with
  `BAZELISK_BASE_URL=https://github.com/bazelbuild/bazel/releases/download`

On a normal machine neither is needed.

### Results of the final version

```
$ bazel build //ledger //ledger/demo
INFO: Build completed successfully

$ bazel test --nocache_test_results //ledger:ledger_test
//ledger:ledger_test     PASSED in 0.0s
ok      ledger::tests::transfer_moves_money
ok      ledger::tests::errors_are_values
ok      ledger::tests::edge_cases
3 passed, 0 failed

$ bazel run //ledger/demo
deposit 500 into #2:        ok
transfer 2525 from #0 to #1: ok
withdraw 90000 from #1:     error: insufficient funds
transfer 100 from #0 to #7: error: unknown account
withdraw 25 from #1:        ok
#0: 9525 cents
#1: 5500 cents
#2: 500 cents
```

The build printed no axioms, and wrote no `demo.verdict.axioms` file.

## The properties and where they are proved

Clause names refer to `ledger/src/lib.rt`. `self.old` is the ledger before the
call and `self.new` the ledger after it. `specs.total` is a sum over ℕ, the
unbounded natural numbers, so the specification itself can't overflow.

| Property | Function: clauses |
|---|---|
| **P1** A successful transfer keeps the total unchanged | `transfer`: `conserved` (`specs.total self.new.balances ≡ specs.total self.old.balances`) |
| **P2** A successful transfer moves exactly the amount; other accounts unchanged | `transfer`: `debited`, `credited`, `others` |
| **P3** Too much returns an error; arithmetic never wraps | `withdraw`, `transfer`: `insufficient`. No wrapping: every `+`/`-` in Rattle is a proof goal that it doesn't overflow, and `checked_add` returns `None` instead of wrapping. |
| **P4** An error leaves the ledger unchanged | `deposit`, `withdraw`, `transfer`: `unchanged` (`result ≡ Err error → self.new ≡ self.old`) |
| **P5** Deposit and withdraw change one account, and the total, by exactly the amount | `deposit`: `credited`, `others`, `sum`; `withdraw`: `debited`, `others`, `sum` |
| When each operation **succeeds** | `succeeds` on `deposit`, `withdraw`, `transfer`; `found` on `balance` |
| Which error, when | `unknown`, `insufficient`, `overflow` |
| Same-account transfer | `transfer`: `same_account` (succeeds if funded, changes nothing, never overflows) |
| Zero amount | `transfer`: `zero` (changes nothing). For deposit and withdraw it follows from `credited`/`debited` and `others`. |
| Deposit that would overflow | `deposit`: `overflow` (returns `Err(Overflow)`) and `unchanged` |

For each operation, exactly one of the "fails with …" or `succeeds` clauses
applies to any input, so the contract fixes the result completely. A body that
always fails, or always succeeds, can't be proved (see break 0 below).

## Breaking it on purpose

Each break was a one-place edit to `ledger/src/lib.rt`, built with
`bazel build //ledger`, then reverted. All four builds **failed** (exit 1).
`docs/broken/` has each diff and the full output, including the facts the
prover knew. "line N" in a goal is where the function returns, counted in the
broken file.

| Break | Goals that failed | What it means |
|---|---|---|
| 0. `deposit` always returns `Err(Overflow)` | `returns-clause-succeeds` | The contract says when deposit must succeed, so an always-failing body is rejected. |
| a) Skip the credit to the receiver | `returns-clause-credited`, `returns-clause-conserved` | `to` doesn't grow (P2), and money vanished from the total (P1). |
| b) Remove the balance check in `transfer` | `overflow_sub-balances` and five clause goals (`insufficient` ×3, `debited`, `conserved`) | `source - amount` might go below 0, so the subtraction itself has no proof (P3). The `insufficient` clause now fails on every return path, including `Ok` and `Err(Overflow)`. |
| c) Debit the sender before the overflow check | `returns-in-None-clause-unchanged` | On the `Overflow` return the sender has already lost money, so "error → unchanged" (P4) is false. The prover knew `self.new ≡ { balances = set … from (… - amount) }`. |

Excerpt from break (a):

```
error: `impl-Ledger-transfer` has goals that its tactic doesn't prove
   --> ledger/src/lib.rt:132:5
    goal returns-clause-credited, line 195 : ⟦result ≡ Ok tt → from ≢ to →
         specs.balance self.new.balances to ≡ specs.balance self.old.balances to + amount⟧
    goal returns-clause-conserved, line 195 : ⟦result ≡ Ok tt →
         specs.total self.new.balances ≡ specs.total self.old.balances⟧
ERROR: Build did NOT complete successfully
```

## What is NOT guaranteed

What the proofs don't cover:

- **Only what the contracts say.** A contract can be proved and still say less
  than you meant. Read `ledger/src/lib.rt`'s clauses and `ledger/specs/Lib.antt`;
  the breaks above are evidence, not proof, that they are strong enough.
- **The demo's `main` has no contract.** It prints, so it is `#[unconfined]`
  and promises nothing beyond memory safety. The guarantees are on the ledger's
  functions. The printed text is checked only by running it.
- **Tests are proved safe, not correct.** A false `assert!` fails only when the
  test runs.
- **Running out of resources.** A verified program can still abort on stack or
  heap exhaustion; the backend's theorem allows a stack overflow at any call.
- **No claims about time, memory use or side channels.**
- **Out of scope:** persistence, concurrency, networking, more than three
  accounts, negative amounts, currency conversion.

The trusted base, from `rattle/docs/THREAT_MODEL.md`. If any of these is
wrong, the proof may not mean what it says:

- **AnTT**: its kernel, elaborator and cache. The kernel is new and has not
  been read line by line.
- **The front end**: proofs are about MIR. A bug in lowering source to MIR, or
  in reading a contract, means the wrong program or statement was verified. The
  threat model lists known front-end miscompilations.
- **The definitions**: the semantics of MIR, the program logic, the theorem
  statements, and the standard library's contracts, such as `checked_add`'s.
- **The machine model**: the x86-64 and Linux 6.18 models, which are tested
  but not proven to match real hardware.
- **The driver and the `rattle` executable**: the compiler binary itself is
  unverified. Our bootstrap said so: "The compiler is build/rattle, and no
  theorem covers it."
- **The build**: Bazel, Rattle's build rules, their caches, SHA-256, and here
  also the GitHub copy of the Bazel registry we fetched modules from.
- **Known holes** listed there: stale AnTT caches, editing a file during a
  build, and contracts that mislead.
