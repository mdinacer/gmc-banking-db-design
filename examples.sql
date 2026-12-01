-- Reference SQL snippets illustrating Part 1 (locking) and Part 2 (fragmentation)

-- =========================================================
-- Part 1: Pessimistic locking for a money transfer (2PL)
-- =========================================================
-- Lock accounts in deterministic order (e.g. account 1 before 2) to prevent deadlocks.
BEGIN;

SELECT balance FROM accounts WHERE account_id = 1 FOR UPDATE;
SELECT balance FROM accounts WHERE account_id = 2 FOR UPDATE;

UPDATE accounts SET balance = balance - 200 WHERE account_id = 1;
UPDATE accounts SET balance = balance + 200 WHERE account_id = 2;

COMMIT;

-- =========================================================
-- Part 2: Horizontal & Vertical Fragmentation predicates
-- =========================================================
-- Horizontal fragments of Customers by branch:
-- Node Tunis:
SELECT customer_id, name, phone, branch FROM customers WHERE branch = 'Tunis';
-- Node Sousse:
SELECT customer_id, name, phone, branch FROM customers WHERE branch = 'Sousse';
-- Node Sfax:
SELECT customer_id, name, phone, branch FROM customers WHERE branch = 'Sfax';

-- Vertical split separating login credentials from profile data:
CREATE TABLE customer_profiles (
  customer_id INT PRIMARY KEY,
  name VARCHAR(100) NOT NULL,
  phone VARCHAR(30),
  branch VARCHAR(20) NOT NULL CHECK (branch IN ('Tunis', 'Sousse', 'Sfax'))
);

CREATE TABLE customer_auth (
  customer_id INT PRIMARY KEY,
  email VARCHAR(150) NOT NULL UNIQUE,
  password_hash VARCHAR(255) NOT NULL,
  FOREIGN KEY (customer_id) REFERENCES customer_profiles(customer_id)
);
