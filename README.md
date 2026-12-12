# LoanLens: Bank Loan Portfolio & Default Risk Analysis

End-to-end data analyst project on a fictional Indian retail bank: **Python (Pandas) + MySQL + Power BI**.
Cleans ~490K messy records, analyses a ₹3,821 crore loan book, and builds a transparent default-risk scorecard.

> **Data note:** all data is synthetic, generated with realistic Indian banking rules (CIBIL-style scores, ₹ amounts, EMI maths) and then deliberately made dirty. The project demonstrates a method, not real bank results.

## Business problem
The credit risk head of *Bharat Retail Bank* (60 branches, 28 cities) sees a 7.4% default rate but not *where* the risk sits. Which customers, products and branches default most, can repayment behaviour warn us early, and can simple rules flag risky loans?

## Key findings
| Finding | Number |
|---------|--------|
| Loans / borrowers / disbursed | 39,857 / 18,855 / ₹3,821 Cr |
| Default rate (3 consecutive missed EMIs) | 7.42% (₹220.6 Cr) |
| Credit score <600 vs 750+ | 24.0% vs 1.5% default |
| Gig workers | 21.4% default (6% of loans, 17% of defaults) |
| Business / Personal / Home loans | 11.4% / 9.8% / 3.6% |
| DTI above 50% vs below 20% | 13.7% vs 5.2% |
| Scorecard "Very High" tier | 11.9% of loans, 37.6% of defaults (23.4% default rate) |
| Paid late in first 3 EMIs vs always on time | 9.3% vs 4.2% default |
| Seasoning trap | newest cohort shows 2.6% only because it is 3 months old; mature cohorts are flat at about 8.4% |

## Dashboards
### 1. Portfolio Overview
![Portfolio Overview](screenshots/01_portfolio_overview.png)

### 2. Default & Risk Analysis
![Default and Risk Analysis](screenshots/02_default_and_risk.png)

The report file is `powerbi/LoanLens.pbix`.

## Pipeline
```
generate_data.py -> data/raw (4 dirty CSVs) -> 01_data_cleaning.py -> data/clean (6 CSVs)
                                                    |-> 02_exploratory_data_analysis.py -> 15 charts + key_metrics.json
                                                    |-> MySQL (sql/01..04) -> views -> Power BI (2 dashboards)
```

## Repository structure
```
data/raw/            dirty source files
data/clean/          analysis-ready files (loan_master.csv is the main table)
data_generation/     synthetic data generator (fixed seed)
python_scripts/      01_data_cleaning.py, 02_exploratory_data_analysis.py
notebooks/           same two scripts as Jupyter notebooks
sql/                 01 schema+load, 02 portfolio, 03 default risk, 04 payments+views
outputs/             charts, key_metrics.json, cleaning_log.csv
docs/                problem statement, ingestion guide, dashboard build guide (v2),
                     key insights report, interview guide, methodology, workflow, resume + LinkedIn text,
                     LoanLens_Presentation.pptx (14 slides)
screenshots/         dashboard images used in this README
powerbi/             LoanLens.pbix, theme JSON, DAX measures
```

## Presentation
`docs/LoanLens_Presentation.pptx` is a 14-slide deck (problem, method, six findings, dashboards, recommendations) with speaker notes.

## How to run
```
pip install -r requirements.txt
python python_scripts/01_data_cleaning.py
python python_scripts/02_exploratory_data_analysis.py
```
Then run the four SQL scripts in order in MySQL Workbench (edit the file path in `01_schema_and_load.sql`) and follow `docs/03_Dashboard_Build_Guide_v2.pdf` for Power BI. Full steps: `docs/02_Data_Ingestion_Guide.pdf`.

## Skills demonstrated
- **Python:** Pandas cleaning pipeline with logging and assertions, feature engineering, Matplotlib/Seaborn EDA
- **SQL (MySQL):** keys and indexes, views, CTEs, window functions (LAG, NTILE, RANK, DENSE_RANK, moving average), conditional aggregation
- **Power BI:** data modelling, DAX (CALCULATE, ALL, DIVIDE, SUMX), conditional formatting, 2 dashboards
- **Analytics:** segmentation, vintage analysis, scorecard design, early-warning analysis, business recommendations

## Author
Jinukuntla Nikhil: [LinkedIn](https://www.linkedin.com/in/jinukuntla-nikhil/) | [GitHub](https://github.com/nikhiljinukuntla)

## License
MIT. The data is synthetic and free to reuse.

