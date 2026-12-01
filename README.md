# Banking Concurrency & Distributed DB Notes

Notes for the banking system transaction management and distributed database checkpoint.

## Part 1: Transaction Management

Scenario: Two users transfer money involving the same account `A` at the same time (starting balance: `1000`).

### Concurrency issue

The main problem here is a **lost update**. If `T1` (transfers `-200`) and `T2` (transfers `-100`) both read `A = 1000` before either one writes, `T1` writes `800` and `T2` overwrites it with `900`. The `-200` debit disappears and the balance ends up at `900` instead of `700`.

A **dirty read** can also happen if someone checks the balance while an uncommitted transfer is still running and later rolls back.

### Locking mechanism

- Use **exclusive locks (X-lock)** on any account row being updated during a transfer (e.g. `SELECT ... FOR UPDATE`). Only one transaction can modify the account at a time; the other waits until `COMMIT` or `ROLLBACK`.
- Use **shared locks (S-lock)** for reading balances (`View balances`) so multiple reads can run together when no transfer holds an exclusive lock.
- Lock accounts in a fixed order (like smallest `account_id` first) so two transfers between the same pair of accounts don't deadlock.

### Pessimistic vs. optimistic locking

I would use **pessimistic locking**. For bank balances, you don't want two transfers reading the same money, failing at commit time, and having to retry under load. Locking the row upfront avoids double-spending and keeps the balance consistent.

### Concurrent operations table

Suppose `A` starts at `1000`. `T1` wants to debit `200`, and `T2` wants to debit `100`.

Without locking (unsafe - lost update):

| Step | T1 | T2 | Balance of A | Safe? |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `BEGIN` | | 1000 | |
| 2 | `READ(A)` -> 1000 | `BEGIN` | 1000 | |
| 3 | | `READ(A)` -> 1000 | 1000 | |
| 4 | `WRITE(A = 800)` | | 800 | |
| 5 | `COMMIT` | `WRITE(A = 900)` | 900 | No (T1 update lost) |
| 6 | | `COMMIT` | 900 | Unsafe (should be 700) |

With exclusive locking (safe):

| Step | T1 | T2 | Balance of A | Safe? |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `BEGIN`, `X-LOCK(A)` | | 1000 | |
| 2 | `READ(A)` -> 1000 | `BEGIN`, waits for `X-LOCK(A)` | 1000 | |
| 3 | `WRITE(A = 800)` | waiting | 800 | |
| 4 | `COMMIT`, `UNLOCK(A)` | | 800 | |
| 5 | | gets `X-LOCK(A)`, `READ(A)` -> 800 | 800 | |
| 6 | | `WRITE(A = 700)`, `COMMIT`, `UNLOCK(A)` | 700 | Safe |

---

## Part 2: Distributed Database Planning

Branches: **Tunis**, **Sousse**, **Sfax**.

### Horizontal fragmentation for `Customers`

Split `Customers` by row on the `branch` column and store each fragment at its branch server:

- `Customers_Tunis`: `branch = 'Tunis'` -> Tunis node
- `Customers_Sousse`: `branch = 'Sousse'` -> Sousse node
- `Customers_Sfax`: `branch = 'Sfax'` -> Sfax node

Since every customer belongs to one home branch, there's no overlap, and the full table can still be queried with `UNION ALL` if needed.

### Vertical fragmentation

Move login/auth columns (`email`, `password_hash`) into a separate `CustomerAuth(customer_id, email, password_hash)` table. Most teller/profile queries only need `name`, `phone`, and `branch`, so keeping `password_hash` in another table avoids loading sensitive fields unnecessarily and makes permissions easier to lock down.

### Replication across branches

- **Customer info** (`customer_id`, `name`, `phone`, `home_branch`) should be replicated across all three branches. That way, if a customer from Sfax walks into the Tunis branch, staff can still verify their profile locally without waiting on a remote branch server.
- **Account balances** should not be loosely replicated everywhere because stale copies could allow double-spending; keep the source of truth at the home branch (or use synchronous writes).
- **Transaction history** shouldn't be replicated to every branch either since it grows fast and copying every row across all nodes wastes bandwidth and storage.

### Allocation for transaction history

I would use **dynamic allocation**. Customer activity changes over time -- if someone opens an account in Sousse and later uses the Tunis branch most of the time, their recent transactions can move closer to Tunis, while older transactions can be archived to cold/central storage instead of sitting on every branch node forever.

See `examples.sql` for the SQL snippets.
