/* =====================================================================
   LoanLens - 02 PORTFOLIO ANALYSIS
   Question: "What does our loan book look like - how big, what mix,
              where, and who are the borrowers?"
   Techniques: JOINs, CTEs, window functions (LAG, SUM OVER, RANK, NTILE),
               conditional aggregation (pivot with CASE)
   Run 01_schema_and_load.sql first.
   ===================================================================== */
USE loanlens_analytics;

/* ---------------------------------------------------------------------
   STEP 0 - Reusable base view: one row per loan with customer + branch
   details and the analysis bands (same bands as the Python script).
   Every later query reads from this view instead of repeating JOINs.
   --------------------------------------------------------------------- */
CREATE OR REPLACE VIEW vw_loan_base AS
SELECT x.*,
       CASE WHEN credit_score < 600 THEN '1. Poor (<600)'
            WHEN credit_score < 700 THEN '2. Fair (600-699)'
            WHEN credit_score < 750 THEN '3. Good (700-749)'
            ELSE '4. Excellent (750+)' END                       AS credit_band,
       CASE WHEN dti_ratio < 0.20 THEN '1. Low (<20%)'
            WHEN dti_ratio < 0.35 THEN '2. Moderate (20-35%)'
            WHEN dti_ratio < 0.50 THEN '3. High (35-50%)'
            ELSE '4. Very High (50%+)' END                       AS dti_band,
       CASE WHEN annual_income < 300000  THEN '1. Below 3L'
            WHEN annual_income < 600000  THEN '2. 3L-6L'
            WHEN annual_income < 1000000 THEN '3. 6L-10L'
            WHEN annual_income < 2000000 THEN '4. 10L-20L'
            ELSE '5. Above 20L' END                              AS income_band,
       CASE WHEN age < 31 THEN '1. 21-30'
            WHEN age < 41 THEN '2. 31-40'
            WHEN age < 51 THEN '3. 41-50'
            ELSE '4. 51+' END                                    AS age_group,
       CAST(DATE_FORMAT(disbursal_date, '%Y-%m-01') AS DATE)     AS disbursal_month,
       CONCAT(YEAR(disbursal_date), '-Q', QUARTER(disbursal_date)) AS disbursal_quarter,
       TIMESTAMPDIFF(MONTH, disbursal_date, '2026-11-30')        AS months_on_book   -- snapshot date
FROM (
    SELECT l.loan_id, l.customer_id, l.branch_id,
           b.branch_name, b.city AS branch_city, b.state AS branch_state, b.region AS branch_region,
           l.loan_type, l.collateral_type, l.loan_amount, l.interest_rate, l.tenure_months,
           l.emi_amount, l.disbursal_date, l.loan_status,
           CASE WHEN l.loan_status = 'Defaulted' THEN 1 ELSE 0 END AS is_default,
           c.age, c.gender, c.employment_type, c.employment_years, c.annual_income, c.credit_score,
           ROUND(l.emi_amount * 12 / NULLIF(c.annual_income, 0), 3) AS dti_ratio   -- annual EMI / annual income
    FROM loans l
    JOIN customers c ON c.customer_id = l.customer_id
    JOIN branches  b ON b.branch_id  = l.branch_id
) x;

/* Q1. Headline KPIs ---------------------------------------------------- */
SELECT COUNT(*)                                   AS total_loans,
       COUNT(DISTINCT customer_id)                AS borrowers,
       ROUND(SUM(loan_amount) / 10000000, 1)      AS disbursed_cr,        -- 1 crore = 10,000,000
       ROUND(AVG(loan_amount) / 100000, 2)        AS avg_loan_lakh,       -- 1 lakh = 100,000
       ROUND(AVG(interest_rate), 2)               AS avg_interest_rate,
       SUM(loan_status = 'Active')                AS active_loans,
       SUM(loan_status = 'Closed')                AS closed_loans,
       SUM(loan_status = 'Defaulted')             AS defaulted_loans
FROM vw_loan_base;

/* Q2. Loan type mix with share of the book (window SUM OVER) ----------- */
SELECT loan_type,
       COUNT(*)                                                         AS loans,
       ROUND(SUM(loan_amount) / 10000000, 1)                            AS disbursed_cr,
       ROUND(SUM(loan_amount) * 100 / SUM(SUM(loan_amount)) OVER (), 1) AS pct_of_disbursed,
       ROUND(AVG(loan_amount) / 100000, 2)                              AS avg_loan_lakh,
       ROUND(AVG(interest_rate), 2)                                     AS avg_rate
FROM vw_loan_base
GROUP BY loan_type
ORDER BY disbursed_cr DESC;

/* Q3. Monthly disbursement, month-on-month growth and running total ---- */
WITH monthly AS (
    SELECT disbursal_month, COUNT(*) AS loans, SUM(loan_amount) AS amount
    FROM vw_loan_base
    GROUP BY disbursal_month
)
SELECT disbursal_month,
       loans,
       ROUND(amount / 10000000, 1)                                               AS disbursed_cr,
       ROUND((amount - LAG(amount) OVER (ORDER BY disbursal_month))
             * 100 / LAG(amount) OVER (ORDER BY disbursal_month), 1)             AS mom_growth_pct,
       ROUND(SUM(amount) OVER (ORDER BY disbursal_month) / 10000000, 1)          AS cumulative_cr
FROM monthly
ORDER BY disbursal_month;

/* Q4. Quarter x loan type (pivot using conditional aggregation) -------- */
SELECT disbursal_quarter,
       ROUND(SUM(CASE WHEN loan_type = 'Home Loan'      THEN loan_amount END) / 10000000, 1) AS home_cr,
       ROUND(SUM(CASE WHEN loan_type = 'Personal Loan'  THEN loan_amount END) / 10000000, 1) AS personal_cr,
       ROUND(SUM(CASE WHEN loan_type = 'Auto Loan'      THEN loan_amount END) / 10000000, 1) AS auto_cr,
       ROUND(SUM(CASE WHEN loan_type = 'Education Loan' THEN loan_amount END) / 10000000, 1) AS education_cr,
       ROUND(SUM(CASE WHEN loan_type = 'Business Loan'  THEN loan_amount END) / 10000000, 1) AS business_cr,
       ROUND(SUM(CASE WHEN loan_type = 'Gold Loan'      THEN loan_amount END) / 10000000, 1) AS gold_cr
FROM vw_loan_base
GROUP BY disbursal_quarter
ORDER BY disbursal_quarter;

/* Q5. Top 10 branches by disbursement (RANK) --------------------------- */
SELECT * FROM (
    SELECT branch_name, branch_region, COUNT(*) AS loans,
           ROUND(SUM(loan_amount) / 10000000, 1) AS disbursed_cr,
           RANK() OVER (ORDER BY SUM(loan_amount) DESC) AS rank_by_amount
    FROM vw_loan_base
    GROUP BY branch_name, branch_region
) r
WHERE rank_by_amount <= 10
ORDER BY rank_by_amount;

/* Q6. Region and state view --------------------------------------------- */
SELECT branch_region, COUNT(*) AS loans,
       ROUND(SUM(loan_amount) / 10000000, 1) AS disbursed_cr,
       ROUND(AVG(interest_rate), 2)          AS avg_rate
FROM vw_loan_base GROUP BY branch_region ORDER BY disbursed_cr DESC;

SELECT branch_state, COUNT(*) AS loans, ROUND(SUM(loan_amount) / 10000000, 1) AS disbursed_cr
FROM vw_loan_base GROUP BY branch_state ORDER BY disbursed_cr DESC LIMIT 10;

/* Q7. Who are our borrowers? Segment by employment type ---------------- */
SELECT employment_type,
       COUNT(*)                              AS loans,
       ROUND(AVG(annual_income) / 100000, 1) AS avg_income_lakh,
       ROUND(AVG(loan_amount) / 100000, 1)   AS avg_loan_lakh,
       ROUND(AVG(credit_score))              AS avg_credit_score,
       ROUND(AVG(dti_ratio) * 100, 1)        AS avg_dti_pct
FROM vw_loan_base
GROUP BY employment_type
ORDER BY loans DESC;

/* Q8. Is pricing risk-based? Average rate by credit band x loan type --- */
SELECT loan_type,
       ROUND(AVG(CASE WHEN credit_band LIKE '1.%' THEN interest_rate END), 2) AS poor_rate,
       ROUND(AVG(CASE WHEN credit_band LIKE '2.%' THEN interest_rate END), 2) AS fair_rate,
       ROUND(AVG(CASE WHEN credit_band LIKE '3.%' THEN interest_rate END), 2) AS good_rate,
       ROUND(AVG(CASE WHEN credit_band LIKE '4.%' THEN interest_rate END), 2) AS excellent_rate
FROM vw_loan_base
GROUP BY loan_type;

/* Q9. Repeat borrowers: customers with 2+ loans, ranked by exposure (CTE) */
WITH cust AS (
    SELECT customer_id, COUNT(*) AS loans, SUM(loan_amount) AS exposure,
           SUM(is_default) AS defaulted_loans
    FROM vw_loan_base GROUP BY customer_id
)
SELECT customer_id, loans, ROUND(exposure / 100000, 1) AS exposure_lakh, defaulted_loans
FROM cust
WHERE loans >= 2
ORDER BY exposure DESC LIMIT 10;

SELECT loans_per_customer, COUNT(*) AS customers
FROM (SELECT customer_id, COUNT(*) AS loans_per_customer FROM loans GROUP BY customer_id) t
GROUP BY loans_per_customer ORDER BY loans_per_customer;

/* Q10. Loan-size quartiles within each loan type (NTILE) ---------------- */
SELECT loan_type, size_quartile,
       COUNT(*) AS loans,
       ROUND(MIN(loan_amount) / 100000, 1) AS min_lakh,
       ROUND(MAX(loan_amount) / 100000, 1) AS max_lakh
FROM (
    SELECT loan_type, loan_amount,
           NTILE(4) OVER (PARTITION BY loan_type ORDER BY loan_amount) AS size_quartile
    FROM vw_loan_base
) q
GROUP BY loan_type, size_quartile
ORDER BY loan_type, size_quartile;

/* Q11. Affordability: share of loans with EMI above 50% of income ------- */
SELECT loan_type,
       ROUND(AVG(dti_ratio) * 100, 1)             AS avg_dti_pct,
       ROUND(AVG(dti_ratio > 0.50) * 100, 1)      AS pct_loans_dti_above_50
FROM vw_loan_base
GROUP BY loan_type
ORDER BY avg_dti_pct DESC;
