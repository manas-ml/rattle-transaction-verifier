# The ledger's contracts, in plain English

Status: **verified.** `bazel build //ledger //ledger/demo` passes, so the Rattle
compiler and AnTT have checked every clause below. See `../README.md`.

## Data

- `ACCOUNTS = 3`. Accounts are numbered 0, 1 and 2. Any other number is unknown.
- `Ledger` holds one `u64` balance per account, in whole cents. A `u64` holds
  0 to 2^64 - 1, so balances can never be negative.
- `LedgerError` is one of `UnknownAccount`, `InsufficientFunds`, `Overflow`.
  Every operation returns `Result<_, LedgerError>`; nothing panics.

## Vocabulary (`specs/Lib.antt`)

These are mathematical definitions. They never run, and they use ℕ, the
natural numbers with no upper limit, so they cannot overflow.

- `balance b i`: the balance of account `i`, or 0 if `i` is not an account.
- `total b`: the sum of all balances, as an unbounded ℕ.
- `LIMIT = 2^64`: a balance must stay below this to fit in a `u64`.

## Operations

Each operation's result is fully determined by its inputs: exactly one of its
"fails" or "succeeds" lines applies. So a function that always fails, or always
succeeds, cannot meet the contract.

### `balance(id)`
- Known account: returns `Ok(its balance)`.
- Unknown account: returns `Err(UnknownAccount)`.

### `deposit(id, amount)`
- Fails with `UnknownAccount` if `id` is not an account.
- Fails with `Overflow` if `balance + amount ≥ 2^64`.
- Otherwise succeeds. On success:
  - account `id` grows by exactly `amount`;
  - every other account is unchanged;
  - the total grows by exactly `amount` (P5).
- On any error the ledger is unchanged (P4).
- Zero: always succeeds for a known account, and changes nothing.

### `withdraw(id, amount)`
- Fails with `UnknownAccount` if `id` is not an account.
- Fails with `InsufficientFunds` if `amount > balance` (P3).
- Otherwise succeeds (withdrawing the whole balance is allowed). On success:
  - account `id` shrinks by exactly `amount`;
  - every other account is unchanged;
  - the total shrinks by exactly `amount` (P5).
- On any error the ledger is unchanged (P4).

### `transfer(from, to, amount)`
Errors are checked in this order:
1. `UnknownAccount` if `from` or `to` is not an account.
2. `InsufficientFunds` if `amount > balance(from)` (P3).
3. `Overflow` if `from ≠ to` and `balance(to) + amount ≥ 2^64`.

Otherwise it succeeds. On success:
- `from` shrinks by exactly `amount` and `to` grows by exactly `amount` (P2);
- every other account is unchanged (P2);
- the total is unchanged (P1).

Edge cases:
- **Same account** (`from = to`): succeeds if the account exists and holds at
  least `amount`, and changes nothing. It never overflows.
- **Zero amount**: succeeds between known accounts and changes nothing.
- On any error the ledger is unchanged (P4).

## "Arithmetic never wraps" (P3)

This needs no clause. In plain Rattle every `+` and `-` on integers creates a
proof obligation that it does not overflow, so a verified build cannot contain
an unchecked wrap.
