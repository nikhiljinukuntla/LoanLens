# LoanLens Methodology

## 1. Data generation (synthetic)
- Fictional **Bharat Retail Bank**: 60 branches, 28 cities, 18 states, 5 regions. Snapshot date 30-Nov-2026.
- 25,000 customers (age, employment type, income, CIBIL-style score), 39,857 loans after cleaning (Jan-2025 to Sep-2026) and one row per EMI due.
- EMI = P x r x (1+r)^n / ((1+r)^n - 1), with r = annual rate / 1200. Loan amounts are capped so EMI is at most 35-65% of income.
- Interest rate = product base rate + 0.012 x (720 - credit score) + noise, so pricing falls as scores rise.
- Default is drawn from a hidden logistic process using credit score, loan type, employment type, DTI, short job tenure, and branch effect, calibrated to about 8.5% among loans old enough to default (at least 4 EMIs due). A defaulted loan misses every EMI from a chosen point onward.
- Dirt added: duplicates, mixed date formats, ₹ and % stored as text, spelling variants, typos, outliers, missing values, orphan keys, future dates.

## 2. Cleaning rules
| Issue | Rule | Reason |
|-------|------|--------|
| Exact duplicate rows | Drop | Same record twice |
| Text categories (gender, status, city, employment) | Normalise to a fixed list | Group by must not split one category |
| Mixed date formats | Parse each format, combine | No silent mis-parsing |
| ₹ / % / commas in numbers | Strip and convert | Needed for maths |
| Income outliers | log z-score above 4 within employment type becomes missing | Robust to skew |
| Negative income, out-of-range scores (not 300-900) | Set to missing | Impossible values |
| Missing income / score | Median of employment type, flagged with `*_imputed` | Median is robust; flag keeps traceability |
| Missing interest rate | Median of loan type | Rates differ by product |
| Missing collateral type | Most common value for the loan type | Strongly determined by product |
| Missing branch | Take from the customer's home branch | Recoverable by join |
| Orphan loans / payments, zero or negative amounts | Drop | Cannot be analysed, breaks integrity |
| Future payment date | Replace with due date | Cannot be after the snapshot |
| Negative days past due | Recompute from dates | Derived field |

## 3. Definitions and bands
| Item | Definition |
|------|------------|
| Default | 3 consecutive missed EMIs (90+ days past due) |
| DTI | EMI x 12 / annual income |
| Credit band | Poor <600, Fair 600-699, Good 700-749, Excellent 750+ |
| DTI band | Low <20%, Moderate 20-35%, High 35-50%, Very High 50%+ |
| Income band | <3L, 3-6L, 6-10L, 10-20L, >20L |
| Months on book | Whole months from disbursal to 30-Nov-2026 |
| Collection efficiency | Sum of amount paid / sum of amount due |

## 4. Risk scorecard (points)
| Factor | Points |
|--------|--------|
| Credit band | Poor 4, Fair 2, Good 1, Excellent 0 |
| DTI band | Very High 3, High 2, Moderate 1, Low 0 |
| Employment | Gig Worker 3, Self-Employed or Retired 1, others 0 |
| Loan type | Personal or Business 2, Education, Gold or Auto 1, Home 0 |

Total 0 to 12. Tiers: **Low** 0-2, **Medium** 3-4, **High** 5-6, **Very High** 7+. Factors and weights were chosen from the default-rate tables (more risk gives more points), not fitted by a model.

## 5. Analysis choices
- Default rates are compared with the bank average using a **risk index** (segment rate / bank rate).
- Small groups are excluded (minimum 150 loans for segments, 300 for branches).
- Vintage analysis restricted to loans with 6+ months on book to avoid the seasoning bias.
- Early-warning test excludes loans with a missed EMI in the first 3 months, to avoid a circular result.

## 6. Limitations
Synthetic data; short loan history; no restructured or written-off categories; scorecard weights not validated on a holdout sample; branch differences may reflect chance and customer mix.
