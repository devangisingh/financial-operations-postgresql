# Methodology notes

**Analysis date.** Everything is measured as of 31 December 2024.

**Cleaning principles.**
1. Land raw files as text, so a bad value never blocks a load.
2. Profile before changing anything.
3. Standardise labels through a mapping table that a business user can review, not hidden `CASE` statements.
4. Never drop rows silently: every excluded row is stored with a reason, and a test proves raw rows = loaded + rejected.
5. Reconcile to an independent control total (finance's ledger) before any analysis runs.

**Churn rate.** The cumulative share of customers who ever churned (13%) mixes five years of customers and is not comparable across companies. Monthly logo churn (churned this month / active at the start of the month) is used instead. Attribute comparisons use churn within the first 24 months, only for customers who signed up before 2023, so everyone had the full window.

**Survival.** Kaplan-Meier: S(t) = product of (1 - d_i / n_i) for months i <= t, where n_i is the number at risk and d_i the churn events. Active customers are censored at the analysis date.

**Risk scoring.** Fields such as recency or total revenue are measured after a customer leaves, so they leak the answer. The model uses only what was known at each snapshot date: usage band and tenure band. Cell probabilities are smoothed toward the overall rate with 25 pseudo-observations. AUC = (sum of ranks of churners - n1(n1+1)/2) / (n1 x n0), with average ranks for ties.

**Unit economics.** Contribution = revenue x margin - support tickets x cost per ticket x months active - acquisition cost. Forward CLV discounts five years of monthly margin, with survival from each customer's churn probability: hazard h = 1 - (1 - p6)^(1/6), CLV = margin x a(1 - a^60)/(1 - a), where a = (1 - h)/(1 + monthly discount rate).

**Forecast.** Each method is re-fitted at three past dates (Dec 2022, Jun 2023, Dec 2023), forecasts 12 months, and is scored on what actually happened. Recurring revenue is very predictable, so sub-1% error is normal; the useful comparison is between methods.

**Limits.** The data is synthetic, so results show how the methods work rather than facts about a real company. Costs are assumptions held in `core.assumptions`; change them there and rerun.
