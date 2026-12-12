/* =====================================================================
   LoanLens - 01 SCHEMA & DATA LOAD
   Database : loanlens_analytics   (MySQL 8.0 / MySQL Workbench)
   Source   : C:/ProgramData/MySQL/MySQL Server 8.0/Uploads/*.csv
   ===================================================================== */

DROP DATABASE IF EXISTS loanlens_analytics;
CREATE DATABASE loanlens_analytics CHARACTER SET utf8mb4;
USE loanlens_analytics;

/* ---------- 1. TABLES ------------------------------------------------ */
CREATE TABLE branches (
    branch_id    VARCHAR(10) PRIMARY KEY,
    branch_name  VARCHAR(80) NOT NULL,
    city         VARCHAR(40) NOT NULL,
    state        VARCHAR(40) NOT NULL,
    region       VARCHAR(20) NOT NULL
);

CREATE TABLE customers (
    customer_id       VARCHAR(12) PRIMARY KEY,
    full_name         VARCHAR(80),
    gender            VARCHAR(10),
    date_of_birth     DATE,
    age               TINYINT UNSIGNED,
    marital_status    VARCHAR(10),
    city              VARCHAR(40),
    state             VARCHAR(40),
    employment_type   VARCHAR(30) NOT NULL,
    employment_years  DECIMAL(4,1),
    annual_income     DECIMAL(12,0) NOT NULL,      -- in rupees
    credit_score      SMALLINT NOT NULL,           -- CIBIL-style, 300-900
    customer_since    DATE,
    branch_id         VARCHAR(10) NOT NULL,
    income_imputed    TINYINT NOT NULL DEFAULT 0,  -- 1 = value was filled in cleaning
    score_imputed     TINYINT NOT NULL DEFAULT 0,
    CONSTRAINT fk_cust_branch FOREIGN KEY (branch_id) REFERENCES branches (branch_id),
    INDEX idx_cust_emp (employment_type)
);

CREATE TABLE loans (
    loan_id          VARCHAR(12) PRIMARY KEY,
    customer_id      VARCHAR(12) NOT NULL,
    branch_id        VARCHAR(10) NOT NULL,
    loan_type        VARCHAR(20) NOT NULL,
    collateral_type  VARCHAR(12) NOT NULL,         -- Secured / Unsecured
    loan_amount      DECIMAL(12,0) NOT NULL,       -- in rupees
    interest_rate    DECIMAL(5,2) NOT NULL,        -- % per year
    tenure_months    SMALLINT NOT NULL,
    emi_amount       DECIMAL(10,0) NOT NULL,       -- monthly instalment
    disbursal_date   DATE NOT NULL,
    loan_status      VARCHAR(12) NOT NULL,         -- Active / Closed / Defaulted
    CONSTRAINT fk_loan_cust   FOREIGN KEY (customer_id) REFERENCES customers (customer_id),
    CONSTRAINT fk_loan_branch FOREIGN KEY (branch_id)   REFERENCES branches (branch_id),
    INDEX idx_loan_type (loan_type),
    INDEX idx_loan_status (loan_status),
    INDEX idx_loan_date (disbursal_date)
);

CREATE TABLE emi_payments (
    payment_id      VARCHAR(12) PRIMARY KEY,
    loan_id         VARCHAR(12) NOT NULL,
    emi_number      SMALLINT NOT NULL,
    due_date        DATE NOT NULL,
    payment_date    DATE NULL,                     -- NULL when the EMI was missed
    amount_due      DECIMAL(10,0) NOT NULL,
    amount_paid     DECIMAL(10,0) NOT NULL,
    payment_status  VARCHAR(10) NOT NULL,          -- On Time / Late / Missed
    days_past_due   SMALLINT NOT NULL,
    CONSTRAINT fk_pay_loan FOREIGN KEY (loan_id) REFERENCES loans (loan_id),
    INDEX idx_pay_loan (loan_id),
    INDEX idx_pay_due (due_date),
    INDEX idx_pay_status (payment_status)
);

/* ---------- 2. LOAD DATA --------------------------------------------- */
LOAD DATA INFILE 'C:/ProgramData/MySQL/MySQL Server 8.0/Uploads/branches.csv'
INTO TABLE branches
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n' IGNORE 1 LINES
(branch_id, branch_name, city, state, @region)
SET region = TRIM(TRAILING '\r' FROM @region);

LOAD DATA INFILE 'C:/ProgramData/MySQL/MySQL Server 8.0/Uploads/customers_clean.csv'
INTO TABLE customers
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n' IGNORE 1 LINES
(customer_id, full_name, gender, @date_of_birth, @age, marital_status, city, state, employment_type,
 @employment_years, annual_income, credit_score, @customer_since, branch_id, income_imputed, @score_imputed)
SET
    date_of_birth    = NULLIF(@date_of_birth, ''),
    age              = NULLIF(@age, ''),
    employment_years = NULLIF(@employment_years, ''),
    customer_since   = NULLIF(@customer_since, ''),
    score_imputed    = TRIM(TRAILING '\r' FROM @score_imputed);

LOAD DATA INFILE 'C:/ProgramData/MySQL/MySQL Server 8.0/Uploads/loans_clean.csv'
INTO TABLE loans
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n' IGNORE 1 LINES
(loan_id, customer_id, branch_id, loan_type, collateral_type, loan_amount, interest_rate,
 tenure_months, emi_amount, disbursal_date, @loan_status)
SET loan_status = TRIM(TRAILING '\r' FROM @loan_status);

-- payment_date is empty for missed EMIs -> convert '' to NULL
LOAD DATA INFILE 'C:/ProgramData/MySQL/MySQL Server 8.0/Uploads/emi_payments_clean.csv'
INTO TABLE emi_payments
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n' IGNORE 1 LINES
(payment_id, loan_id, emi_number, due_date, @payment_date, amount_due, amount_paid, payment_status, @days_past_due)
SET
    payment_date  = NULLIF(@payment_date, ''),
    days_past_due = TRIM(TRAILING '\r' FROM @days_past_due);

/* ---------- 3. VERIFY THE LOAD --------------------------------------- */
-- Expected: branches 60 | customers 25,000 | loans 39,857 | emi_payments 422,139
SELECT 'branches'     AS table_name, COUNT(*) AS row_count FROM branches
UNION ALL SELECT 'customers',     COUNT(*) FROM customers
UNION ALL SELECT 'loans',         COUNT(*) FROM loans
UNION ALL SELECT 'emi_payments',  COUNT(*) FROM emi_payments;

-- Integrity checks: every result below should be 0
SELECT 'loans without customer' AS check_name, COUNT(*) AS problems
FROM loans l LEFT JOIN customers c ON c.customer_id = l.customer_id WHERE c.customer_id IS NULL
UNION ALL
SELECT 'payments without loan', COUNT(*)
FROM emi_payments p LEFT JOIN loans l ON l.loan_id = p.loan_id WHERE l.loan_id IS NULL
UNION ALL
SELECT 'credit score outside 300-900', COUNT(*) FROM customers WHERE credit_score NOT BETWEEN 300 AND 900
UNION ALL
SELECT 'non-positive loan amount', COUNT(*) FROM loans WHERE loan_amount <= 0
UNION ALL
SELECT 'missed EMI but has payment date', COUNT(*) FROM emi_payments
WHERE payment_status = 'Missed' AND payment_date IS NOT NULL;