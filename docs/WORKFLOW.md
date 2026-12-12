# LoanLens Workflow

| Stage | Tool | Input | Output | Check |
|-------|------|-------|--------|-------|
| 1. Generate | Python | seed 2026 | `data/raw/*.csv` (491,080 rows, dirty) | row counts printed |
| 2. Clean | Python (Pandas) | raw CSVs | `data/clean/*.csv`, `cleaning_log.csv` | 31 fixes logged, all assertions pass |
| 3. Explore | Python (Matplotlib/Seaborn) | clean CSVs | 15 charts, `key_metrics.json` | key metrics saved |
| 4. Load | MySQL `01_schema_and_load.sql` | clean CSVs | 4 tables with keys | counts 60 / 25,000 / 39,857 / 422,139; integrity = 0 |
| 5. Analyse | MySQL `02`, `03`, `04` | tables | query results, 3 views | SQL totals equal Python totals |
| 6. Visualise | Power BI | `vw_loan_master`, `vw_emi_monthly` (or CSVs) | 2 dashboards | cards match expected values |
| 7. Communicate | PDF/Markdown | all results | insights report, interview guide, README | numbers consistent everywhere |

## Daily plan for a one-week rebuild
| Day | Do |
|-----|----|
| 1 | Read the problem statement. Run the generator and cleaning script. Read `cleaning_log.csv` |
| 2 | Run the EDA script. Study each chart and write one sentence per chart |
| 3 | Load MySQL. Run SQL 01 and 02. Explain each query out loud |
| 4 | Run SQL 03 and 04. Reconcile with `key_metrics.json` |
| 5 | Power BI: data, theme, measures. Build page 1 |
| 6 | Power BI page 2, polish, screenshots |
| 7 | GitHub upload, resume bullets, practise the interview guide |

## Reconciliation (proves Python and SQL agree)
| Metric | Python | SQL |
|--------|--------|-----|
| Loans | 39,857 | 39,857 |
| Defaults | 2,956 | 2,956 |
| Disbursed | ₹3,821.0 Cr | ₹3,821.0 Cr |
| EMIs recorded | 422,139 | 422,139 |
| Scorecard tiers (default rate) | 1.30 / 4.60 / 10.42 / 23.41 | 1.30 / 4.60 / 10.42 / 23.41 |
