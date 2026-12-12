/* =====================================================================
   LoanLens - 04 PAYMENT BEHAVIOUR, EARLY WARNING & POWER BI VIEWS
   Question: "Can repayment behaviour warn us BEFORE a loan defaults?"
   Part A: analysis queries      Part B: views that feed Power BI
   Techniques: CTEs, moving average (window frame), conditional aggregation,
               LEFT JOIN on pre-aggregated data, views
   Needs: vw_loan_base (from 02_portfolio_analysis.sql)
   ===================================================================== */
USE loanlens_analytics;

/* =========================== PART A: ANALYSIS =========================== */

/* A1. Overall payment behaviour and collection efficiency ----------------- */
SELECT COUNT(*)                                              AS emis_recorded,
       ROUND(AVG(payment_status = 'On Time') * 100, 1)       AS on_time_pct,
       ROUND(AVG(payment_status = 'Late')    * 100, 1)       AS late_pct,
       ROUND(AVG(payment_status = 'Missed')  * 100, 1)       AS missed_pct,
       ROUND(SUM(amount_paid) * 100 / SUM(amount_due), 1)    AS collection_efficiency_pct
FROM emi_payments;

/* A2. Behaviour by loan type ---------------------------------------------- */
SELECT l.loan_type,
       COUNT(*)                                               AS emis,
       ROUND(AVG(p.payment_status = 'Late')   * 100, 1)       AS late_pct,
       ROUND(AVG(p.payment_status = 'Missed') * 100, 1)       AS missed_pct,
       ROUND(SUM(p.amount_paid) * 100 / SUM(p.amount_due), 1) AS collection_eff_pct
FROM emi_payments p
JOIN loans l ON l.loan_id = p.loan_id
GROUP BY l.loan_type
ORDER BY missed_pct DESC;

/* A3. Monthly collection efficiency with a 3-month moving average --------- */
WITH monthly AS (
    SELECT DATE_FORMAT(due_date, '%Y-%m')               AS due_month,
           COUNT(*)                                     AS emis_due,
           SUM(amount_due)                              AS due_amt,
           SUM(amount_paid)                             AS paid_amt,
           SUM(payment_status = 'Missed')               AS missed
    FROM emi_payments
    GROUP BY DATE_FORMAT(due_date, '%Y-%m')
)
SELECT due_month, emis_due,
       ROUND(paid_amt * 100 / due_amt, 2)                                   AS collection_eff_pct,
       ROUND(AVG(paid_amt * 100 / due_amt) OVER (ORDER BY due_month
                 ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2)              AS moving_avg_3m,
       ROUND(missed * 100 / emis_due, 2)                                    AS missed_pct
FROM monthly
ORDER BY due_month;

/* A4. How late are late payments? (days-past-due buckets) ------------------ */
SELECT CASE WHEN payment_status = 'Missed'  THEN '4. Missed (not paid)'
            WHEN days_past_due <= 7         THEN '1. Late 1-7 days'
            WHEN days_past_due <= 15        THEN '2. Late 8-15 days'
            ELSE '3. Late 16-29 days' END    AS bucket,
       COUNT(*)                              AS emis,
       ROUND(COUNT(*) * 100 / SUM(COUNT(*)) OVER (), 1) AS pct_of_problem_emis
FROM emi_payments
WHERE payment_status <> 'On Time'
GROUP BY bucket
ORDER BY bucket;

/* A5. EARLY WARNING TEST.
       Among loans with 6+ EMIs due and NO missed EMI in the first 3 months,
       compare default rate of those who paid late at least once in the first 3 EMIs
       with those who were always on time. (A missed EMI is already the start of a
       default, so those loans are excluded to avoid a circular result.)          */
WITH first3 AS (
    SELECT loan_id,
           MAX(payment_status = 'Late')   AS any_late,
           MAX(payment_status = 'Missed') AS any_missed
    FROM emi_payments
    WHERE emi_number <= 3
    GROUP BY loan_id
),
due_count AS (SELECT loan_id, COUNT(*) AS emis_due FROM emi_payments GROUP BY loan_id)
SELECT CASE WHEN f.any_late = 1 THEN 'Paid late at least once in first 3 EMIs'
            ELSE 'Always on time in first 3 EMIs' END AS early_behaviour,
       COUNT(*)                                        AS loans,
       ROUND(AVG(b.is_default) * 100, 2)               AS default_rate_pct
FROM vw_loan_base b
JOIN first3 f   ON f.loan_id = b.loan_id
JOIN due_count d ON d.loan_id = b.loan_id
WHERE d.emis_due >= 6 AND f.any_missed = 0
GROUP BY early_behaviour;

/* A6. When does a default start?  First missed EMI number for defaulted loans */
SELECT first_missed_emi, COUNT(*) AS defaulted_loans,
       ROUND(COUNT(*) * 100 / SUM(COUNT(*)) OVER (), 1) AS pct
FROM (
    SELECT p.loan_id, MIN(p.emi_number) AS first_missed_emi
    FROM emi_payments p
    JOIN loans l ON l.loan_id = p.loan_id AND l.loan_status = 'Defaulted'
    WHERE p.payment_status = 'Missed'
    GROUP BY p.loan_id
) t
GROUP BY first_missed_emi
ORDER BY first_missed_emi;

/* A7. WATCH-LIST: Active loans with 3+ late EMIs and no missed EMI yet.
       These have not defaulted but behave like the early-warning group;
       the collections team should call them first (largest exposure first).    */
WITH behaviour AS (
    SELECT loan_id,
           SUM(payment_status = 'Late')   AS late_emis,
           SUM(payment_status = 'Missed') AS missed_emis,
           MAX(days_past_due)             AS worst_dpd
    FROM emi_payments
    GROUP BY loan_id
)
SELECT b.loan_id, b.branch_name, b.loan_type, b.credit_score,
       ROUND(b.loan_amount / 100000, 1) AS loan_lakh,
       x.late_emis, x.worst_dpd
FROM vw_loan_base b
JOIN behaviour x ON x.loan_id = b.loan_id
WHERE b.loan_status = 'Active' AND x.late_emis >= 3 AND x.missed_emis = 0
ORDER BY b.loan_amount DESC
LIMIT 15;

/* ========================= PART B: VIEWS FOR POWER BI ===================== */

/* B1. vw_loan_master - ONE ROW PER LOAN, the main fact table of the dashboards.
       Adds payment-behaviour columns and the risk scorecard from 03_...sql.    */
CREATE OR REPLACE VIEW vw_loan_master AS
SELECT s.*,
       CASE WHEN risk_score <= 2 THEN '1. Low'
            WHEN risk_score <= 4 THEN '2. Medium'
            WHEN risk_score <= 6 THEN '3. High'
            ELSE '4. Very High' END AS risk_tier
FROM (
    SELECT b.*,
           COALESCE(a.emis_due, 0)          AS emis_due,
           COALESCE(a.emis_on_time, 0)      AS emis_on_time,
           COALESCE(a.emis_late, 0)         AS emis_late,
           COALESCE(a.emis_missed, 0)       AS emis_missed,
           COALESCE(a.total_paid, 0)        AS total_paid,
           COALESCE(a.max_days_past_due, 0) AS max_days_past_due,
           ROUND(COALESCE((a.emis_late + a.emis_missed) * 100 / a.emis_due, 0), 1) AS late_or_missed_pct,
           (CASE WHEN b.credit_band LIKE '1.%' THEN 4 WHEN b.credit_band LIKE '2.%' THEN 2
                 WHEN b.credit_band LIKE '3.%' THEN 1 ELSE 0 END)
         + (CASE WHEN b.dti_band LIKE '4.%' THEN 3 WHEN b.dti_band LIKE '3.%' THEN 2
                 WHEN b.dti_band LIKE '2.%' THEN 1 ELSE 0 END)
         + (CASE WHEN b.employment_type = 'Gig Worker' THEN 3
                 WHEN b.employment_type IN ('Self-Employed', 'Retired') THEN 1 ELSE 0 END)
         + (CASE WHEN b.loan_type IN ('Personal Loan', 'Business Loan') THEN 2
                 WHEN b.loan_type IN ('Education Loan', 'Gold Loan', 'Auto Loan') THEN 1 ELSE 0 END) AS risk_score
    FROM vw_loan_base b
    LEFT JOIN (
        SELECT loan_id,
               COUNT(*)                         AS emis_due,
               SUM(payment_status = 'On Time')  AS emis_on_time,
               SUM(payment_status = 'Late')     AS emis_late,
               SUM(payment_status = 'Missed')   AS emis_missed,
               SUM(amount_paid)                 AS total_paid,
               MAX(days_past_due)               AS max_days_past_due
        FROM emi_payments
        GROUP BY loan_id
    ) a ON a.loan_id = b.loan_id
) s;

/* B2. vw_emi_monthly - one row per due month (small table for the collections visual) */
CREATE OR REPLACE VIEW vw_emi_monthly AS
SELECT CAST(DATE_FORMAT(due_date, '%Y-%m-01') AS DATE) AS due_month,
       COUNT(*)                                          AS emis_due,
       SUM(payment_status = 'On Time')                   AS emis_on_time,
       SUM(payment_status = 'Late')                      AS emis_late,
       SUM(payment_status = 'Missed')                    AS emis_missed,
       SUM(amount_due)                                   AS amount_due,
       SUM(amount_paid)                                  AS amount_paid
FROM emi_payments
GROUP BY CAST(DATE_FORMAT(due_date, '%Y-%m-01') AS DATE);

/* B3. Quick checks - these must match the Python script (key_metrics.json) */
SELECT COUNT(*) AS loans, SUM(is_default) AS defaults, ROUND(SUM(loan_amount) / 10000000, 1) AS disbursed_cr,
       SUM(emis_due) AS emis_due_total
FROM vw_loan_master;

SELECT risk_tier, COUNT(*) AS loans, ROUND(AVG(is_default) * 100, 2) AS default_rate_pct
FROM vw_loan_master GROUP BY risk_tier ORDER BY risk_tier;

SELECT * FROM vw_emi_monthly ORDER BY due_month LIMIT 5;


