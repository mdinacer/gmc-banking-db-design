-- Transfer using row-level exclusive locks (lock lower account_id first to avoid deadlocks)
BEGIN;

SELECT balance FROM accounts WHERE account_id = 1 FOR UPDATE;
SELECT balance FROM accounts WHERE account_id = 2 FOR UPDATE;

UPDATE accounts SET balance = balance - 200 WHERE account_id = 1;
UPDATE accounts SET balance = balance + 200 WHERE account_id = 2;

COMMIT;

-- Horizontal fragments for Customers by branch
SELECT customer_id, name, phone, branch FROM customers WHERE branch = 'Tunis';
SELECT customer_id, name, phone, branch FROM customers WHERE branch = 'Sousse';
SELECT customer_id, name, phone, branch FROM customers WHERE branch = 'Sfax';

-- Vertical split for auth credentials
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
