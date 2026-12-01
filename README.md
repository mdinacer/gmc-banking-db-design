# gmc-banking-db-design

Concurrency control analysis and distributed database plan for a multi-branch banking system (Tunis, Sousse, Sfax).

---

## Part 1 — Transaction Management (Conceptual)

**Scenario:** Two users simultaneously initiate transfers involving the same account `A` (initial balance: `1000`). `T1` transfers `200` out of `A`, and `T2` transfers `100` out of `A`.

### 1. Concurrency Issue

The main issue is a **Lost Update**:

- Both `T1` and `T2` read `A = 1000` before either transaction writes its new balance.
- `T1` calculates `1000 - 200 = 800` and writes `800`.
- `T2` calculates `1000 - 100 = 900` and overwrites `800` with `900`.
- `T1`'s `200` debit is lost, leaving `A = 900` instead of `700`.

If another user runs `View balances` while an uncommitted transfer is in progress under a weak isolation level (like Read Uncommitted), a **Dirty Read** can also occur.

### 2. Locking Mechanism

- **Exclusive locks (`X-lock`) for transfers:** Any transaction debiting or crediting an account acquires an exclusive row lock (`SELECT ... FOR UPDATE` under Two-Phase Locking) before reading and updating the balance. While `T1` holds the `X-lock` on `A`, `T2` waits until `T1` commits or rolls back.
- **Shared locks (`S-lock`) for balance checks:** `View balances` acquires a shared lock. Multiple users can read balances at the same time when no transfer is modifying the row, and reads are blocked from seeing uncommitted changes.
- **Deadlock avoidance:** When locking two accounts in a transfer (source and destination), always lock rows in ascending `account_id` order so two opposite transfers cannot deadlock.

### 3. Pessimistic vs. Optimistic Locking

**Pessimistic locking** is the better fit here:

- Account balances are high-value shared state where conflicting writes (or double-spending the same balance) must be prevented upfront rather than detected after the fact.
- Under contention on a busy account (for example, a shared or merchant account), optimistic locking would cause repeated commit-time version conflicts and retries. Blocking briefly at row lock acquisition is safer and more predictable for money transfers.

### 4. Concurrent Schedule Comparison

Assume initial balance `A = 1000`, `T1` debits `200`, `T2` debits `100` (expected final balance = `700`).

#### Without locking (Unsafe — Lost Update)

| Step | T1 (Transfer 200 from A) | T2 (Transfer 100 from A) | DB Balance (`A`) | Status |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `BEGIN` | | `1000` | |
| 2 | `READ(A)` → `1000` | `BEGIN` | `1000` | |
| 3 | | `READ(A)` → `1000` | `1000` | |
| 4 | `A = 1000 - 200 = 800` | `A = 1000 - 100 = 900` | `1000` | |
| 5 | `WRITE(A = 800)` | | `800` | |
| 6 | `COMMIT` | `WRITE(A = 900)` | `900` | `T1` update overwritten |
| 7 | | `COMMIT` | `900` | **Unsafe** (expected `700`) |

#### With Exclusive Lock (Safe)

| Step | T1 (Transfer 200 from A) | T2 (Transfer 100 from A) | Lock on `A` | DB Balance (`A`) | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | `BEGIN`, `X-LOCK(A)` | | `T1` | `1000` | |
| 2 | `READ(A)` → `1000` | `BEGIN`, requests `X-LOCK(A)` (waits) | `T1` | `1000` | |
| 3 | `WRITE(A = 800)` | *(waiting)* | `T1` | `800` | |
| 4 | `COMMIT`, `UNLOCK(A)` | | Free | `800` | |
| 5 | | Acquires `X-LOCK(A)`, `READ(A)` → `800` | `T2` | `800` | |
| 6 | | `WRITE(A = 700)` | `T2` | `700` | |
| 7 | | `COMMIT`, `UNLOCK(A)` | Free | `700` | **Safe** (expected `700`) |

---

## Part 2 — Distributed Database Planning (High-Level)

**Branches:** Tunis, Sousse, Sfax.

### 1. Horizontal Fragmentation (`Customers`)

Partition `Customers` by row using the `branch` column so each branch node stores its own customers locally:

- `Customers_Tunis` (`branch = 'Tunis'`) → stored at the **Tunis** node
- `Customers_Sousse` (`branch = 'Sousse'`) → stored at the **Sousse** node
- `Customers_Sfax` (`branch = 'Sfax'`) → stored at the **Sfax** node

This satisfies fragmentation rules:
- **Completeness & Disjointness:** Every customer has one home branch, so every row appears in exactly one fragment.
- **Reconstruction:** The global `Customers` view can be rebuilt with `UNION ALL` across the three fragments.

### 2. Vertical Fragmentation

Separate **`password_hash`** (or login credentials: `email`, `password_hash`, `last_login`) into a dedicated `CustomerAuth(customer_id, email, password_hash)` table:

- Authentication fields are only read during login, whereas tellers and internal services mostly query profile fields (`name`, `phone`, `branch`).
- Keeping credentials out of the main `Customers` table narrows row width and isolates sensitive auth columns under stricter permissions.

### 3. Replication Strategy

- **Replicate across all branches:** **Customer info** (non-sensitive profile fields such as `customer_id`, `name`, `phone`, `home_branch`).
  - *Why:* If a Sfax customer walks into the Tunis branch, Tunis staff can verify their identity immediately from the local replica without a slow cross-branch lookup.
- **Do not replicate asynchronously everywhere:**
  - **Account balances:** Replicating mutable balances across all nodes with eventual consistency risks stale reads and double-spending. Balances should remain authoritative at the home branch (or use synchronous coordination).
  - **Transaction history:** Append-only and grows continuously; full replication to every branch wastes disk and network bandwidth for data mostly queried by one user or branch.

### 4. Allocation for Transaction History: Static vs. Dynamic

**Dynamic allocation** is the better choice for transaction history:

- Access patterns change over time. Recent transactions for an active customer should sit close to the branch/region they currently use most (even if they relocate from Sousse to Tunis), while older records become cold and can be moved to central archive storage.
- Static allocation pins records forever to where they were created, causing unnecessary cross-branch queries when customers move and forcing every branch node to store years of cold history.

---

## SQL Reference

See [examples.sql](./examples.sql) for the SQL representation of the pessimistic transfer lock and the horizontal/vertical fragmentation definitions.
