/* =====================================================================
   LoanLens - 03 DEFAULT RISK ANALYSIS
   Question: "Which customers, products and branches carry the most
              default risk - and can we score it with simple rules?"
   Definition: a loan is DEFAULTED when 3 consecutive EMIs are missed
               (90+ days past due, the usual NPA norm).
   Techniques: CTEs, window functions (DENSE_RANK, NTILE, AVG OVER PARTITION),
               conditional aggregation, CASE-based scorecard
   Needs: vw_loan_base  (created in 02_portfolio_analysis.sql)
   ===================================================================== */
USE loanlens_analytics;

/* Q1. Overall default rate and exposure ---------------------------------- */
SELECT COUNT(*)                                          AS loans,
       SUM(is_default)                                   AS defaulted_loans,
       ROUND(AVG(is_default) * 100, 2)                   AS default_rate_pct,
       ROUND(SUM(CASE WHEN is_default = 1 THEN loan_amount END) / 10000000, 1) AS defaulted_amount_cr,
       ROUND(SUM(CASE WHEN is_default = 1 THEN loan_amount END) * 100 / SUM(loan_amount), 2) AS pct_of_book_amount
FROM vw_loan_base;

/* Q2. Default rate by credit band, with a "risk index" vs portfolio average.
       risk_index 3.5 = this group defaults 3.5x more often than average.   */
SELECT credit_band,
       COUNT(*)                                            AS loans,
       SUM(is_default)                                     AS defaults,
       ROUND(AVG(is_default) * 100, 2)                     AS default_rate_pct,
       ROUND(AVG(is_default) / (SUM(SUM(is_default)) OVER () / SUM(COUNT(*)) OVER ()), 2) AS risk_index
FROM vw_loan_base
GROUP BY credit_band
ORDER BY credit_band;

/* Q3. Default rate by loan type (and how much money is at stake) ---------- */
SELECT loan_type,
       COUNT(*)                                            AS loans,
       ROUND(AVG(is_default) * 100, 2)                     AS default_rate_pct,
       ROUND(SUM(CASE WHEN is_default = 1 THEN loan_amount END) / 10000000, 1) AS defaulted_cr,
       ROUND(AVG(interest_rate), 2)                        AS avg_rate
FROM vw_loan_base
GROUP BY loan_type
ORDER BY default_rate_pct DESC;

/* Q4. Employment type ------------------------------------------------------ */
SELECT employment_type, COUNT(*) AS loans,
       ROUND(AVG(is_default) * 100, 2) AS default_rate_pct,
       ROUND(AVG(credit_score))        AS avg_score,
       ROUND(AVG(dti_ratio) * 100, 1)  AS avg_dti_pct
FROM vw_loan_base
GROUP BY employment_type
ORDER BY default_rate_pct DESC;

/* Q5. Affordability: DTI band, income band, secured vs unsecured ----------- */
SELECT 'DTI band' AS dimension, dti_band AS segment, COUNT(*) AS loans, ROUND(AVG(is_default) * 100, 2) AS default_rate_pct
FROM vw_loan_base GROUP BY dti_band
UNION ALL
SELECT 'Income band', income_band, COUNT(*), ROUND(AVG(is_default) * 100, 2)
FROM vw_loan_base GROUP BY income_band
UNION ALL
SELECT 'Collateral', collateral_type, COUNT(*), ROUND(AVG(is_default) * 100, 2)
FROM vw_loan_base GROUP BY collateral_type
UNION ALL
SELECT 'Age group', age_group, COUNT(*), ROUND(AVG(is_default) * 100, 2)
FROM vw_loan_base GROUP BY age_group
ORDER BY dimension, segment;

/* Q6. Loan type x credit band matrix (pivot) ------------------------------- */
SELECT loan_type,
       ROUND(AVG(CASE WHEN credit_band LIKE '1.%' THEN is_default END) * 100, 1) AS poor_pct,
       ROUND(AVG(CASE WHEN credit_band LIKE '2.%' THEN is_default END) * 100, 1) AS fair_pct,
       ROUND(AVG(CASE WHEN credit_band LIKE '3.%' THEN is_default END) * 100, 1) AS good_pct,
       ROUND(AVG(CASE WHEN credit_band LIKE '4.%' THEN is_default END) * 100, 1) AS excellent_pct
FROM vw_loan_base
GROUP BY loan_type
ORDER BY poor_pct DESC;

/* Q7. Credit-score deciles (NTILE): does risk fall steadily as score rises? */
SELECT score_decile,
       MIN(credit_score) AS min_score, MAX(credit_score) AS max_score,
       COUNT(*)          AS loans,
       ROUND(AVG(is_default) * 100, 2) AS default_rate_pct
FROM (
    SELECT credit_score, is_default,
           NTILE(10) OVER (ORDER BY credit_score) AS score_decile      -- 1 = lowest scores
    FROM vw_loan_base
) d
GROUP BY score_decile
ORDER BY score_decile;

/* Q8. High-risk segments: 3-way combinations that default > 2x the average.
       CTE + window average + DENSE_RANK; ignores tiny groups (< 150 loans).  */
WITH seg AS (
    SELECT loan_type, employment_type, credit_band,
           COUNT(*)                        AS loans,
           ROUND(AVG(is_default) * 100, 1) AS default_rate_pct,
           ROUND(SUM(CASE WHEN is_default = 1 THEN loan_amount END) / 10000000, 1) AS defaulted_cr
    FROM vw_loan_base
    GROUP BY loan_type, employment_type, credit_band
    HAVING COUNT(*) >= 150
),
bench AS (SELECT AVG(is_default) * 100 AS avg_rate FROM vw_loan_base)
SELECT s.*, DENSE_RANK() OVER (ORDER BY s.default_rate_pct DESC) AS risk_rank
FROM seg s CROSS JOIN bench b
WHERE s.default_rate_pct > 2 * b.avg_rate
ORDER BY risk_rank
LIMIT 10;

/* Q9. Vintage analysis - with the SEASONING trap explained.
       Newer loans look safe only because they have had less time to default.
       'mature_default_rate' uses loans with 6+ months on book, a fair comparison. */
SELECT disbursal_quarter,
       COUNT(*)                                                     AS loans,
       ROUND(AVG(months_on_book), 1)                                AS avg_months_on_book,
       ROUND(AVG(is_default) * 100, 2)                              AS default_rate_all,
       ROUND(AVG(CASE WHEN months_on_book >= 6 THEN is_default END) * 100, 2) AS default_rate_6m_plus
FROM vw_loan_base
GROUP BY disbursal_quarter
ORDER BY disbursal_quarter;

/* Q10. Branch risk vs its own region (window AVG over a partition).
        Only branches with 300+ loans so the rate is meaningful.          */
WITH br AS (
    SELECT branch_name, branch_region, COUNT(*) AS loans,
           ROUND(AVG(is_default) * 100, 2) AS default_rate_pct
    FROM vw_loan_base
    GROUP BY branch_name, branch_region
    HAVING COUNT(*) >= 300
)
SELECT branch_name, branch_region, loans, default_rate_pct,
       ROUND(AVG(default_rate_pct) OVER (PARTITION BY branch_region), 2)            AS region_avg_pct,
       ROUND(default_rate_pct - AVG(default_rate_pct) OVER (PARTITION BY branch_region), 2) AS gap_vs_region,
       RANK() OVER (ORDER BY default_rate_pct DESC)                                 AS national_rank
FROM br
ORDER BY national_rank
LIMIT 10;

/* Q11. RISK SCORECARD - a transparent points system.
        Points are added for each risk factor; higher total = riskier.
        Factors were chosen from Q2-Q6: credit band, DTI band, employment type, loan type. */
WITH scored AS (
    SELECT loan_id, loan_amount, is_default,
           (CASE WHEN credit_band LIKE '1.%' THEN 4 WHEN credit_band LIKE '2.%' THEN 2
                 WHEN credit_band LIKE '3.%' THEN 1 ELSE 0 END)
         + (CASE WHEN dti_band LIKE '4.%' THEN 3 WHEN dti_band LIKE '3.%' THEN 2
                 WHEN dti_band LIKE '2.%' THEN 1 ELSE 0 END)
         + (CASE WHEN employment_type = 'Gig Worker' THEN 3
                 WHEN employment_type IN ('Self-Employed', 'Retired') THEN 1 ELSE 0 END)
         + (CASE WHEN loan_type IN ('Personal Loan', 'Business Loan') THEN 2
                 WHEN loan_type IN ('Education Loan', 'Gold Loan', 'Auto Loan') THEN 1 ELSE 0 END) AS risk_score
    FROM vw_loan_base
)
SELECT CASE WHEN risk_score <= 2 THEN '1. Low'
            WHEN risk_score <= 4 THEN '2. Medium'
            WHEN risk_score <= 6 THEN '3. High'
            ELSE '4. Very High' END                              AS risk_tier,
       COUNT(*)                                                  AS loans,
       ROUND(COUNT(*) * 100 / SUM(COUNT(*)) OVER (), 1)          AS pct_of_loans,
       ROUND(AVG(is_default) * 100, 2)                           AS default_rate_pct,
       ROUND(SUM(loan_amount) / 10000000, 1)                     AS exposure_cr,
       SUM(is_default)                                           AS defaults,
       ROUND(SUM(is_default) * 100 / SUM(SUM(is_default)) OVER (), 1) AS pct_of_all_defaults
FROM scored
GROUP BY risk_tier
ORDER BY risk_tier;
