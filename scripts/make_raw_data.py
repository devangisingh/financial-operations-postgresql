"""Create the raw source files for this SQL project.

Starting point: the clean synthetic SaaS dataset from the companion Python project
(financial-operations-analytics). Real source systems are never that tidy, so this
script turns it into what a CRM export and a billing export typically look like,
with documented, reproducible problems for the SQL pipeline to fix:

customers_raw.csv (CRM export)
  * customer ids sometimes lower-case or padded with spaces
  * three date formats (ISO, DD/MM/YYYY from the UK system, 'Mon DD, YYYY')
  * inconsistent labels: 'SMB', 'small business', 'ENTERPRISE', 'US', 'U.S.A.', ...
  * MRR as text: '149', '$149.00', '149.0', or blank
  * missing usage scores, 'N/A' NPS values, 'NULL'/'N/A'/'' for no churn date
  * exact duplicate rows, and stale older versions of some customers

transactions_raw.csv (billing export)
  * the 2023 batch was loaded twice (exact duplicates)
  * failed payment attempts that were retried later (not revenue)
  * test payments from a 'TEST_ACCOUNT' that is not a real customer
  * amounts as '1,099.50', '$149.23', '149.23'; three date formats
  * inconsistent casing in status, currency and payment method

control_totals.csv: what finance's ledger says the clean numbers must be.
After cleaning, the SQL tests reconcile to these totals exactly.

Usage: python scripts/make_raw_data.py <path to financial-operations-analytics/data/raw>
"""

import sys
from pathlib import Path

import numpy as np
import pandas as pd

SRC = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("../financial-operations-analytics/data/raw")
OUT = Path(__file__).resolve().parents[1] / "data" / "raw"
rng = np.random.default_rng(2026)


def fmt_dates(s: pd.Series, p_dmy=0.15, p_text=0.15) -> pd.Series:
    r = rng.random(len(s))
    iso = s.dt.strftime("%Y-%m-%d")
    dmy = s.dt.strftime("%d/%m/%Y")
    txt = s.dt.strftime("%b %d, %Y")
    out = np.where(r < p_dmy, dmy, np.where(r < p_dmy + p_text, txt, iso))
    return pd.Series(out, index=s.index).where(s.notna(), None)


def mess_ids(s: pd.Series) -> pd.Series:
    r = rng.random(len(s))
    return pd.Series(np.where(r < 0.02, s.str.lower(), np.where(r < 0.03, " " + s + "  ", s)), index=s.index)


def variants(s: pd.Series, mapping: dict, p: float) -> pd.Series:
    s = s.copy()
    hit = rng.random(len(s)) < p
    for i in np.where(hit)[0]:
        opts = mapping.get(s.iat[i])
        if opts:
            s.iat[i] = rng.choice(opts)
    return s


def customers(c: pd.DataFrame) -> pd.DataFrame:
    c = c.copy()
    for col in ("signup_date", "churn_date"):
        c[col] = pd.to_datetime(c[col])
    out = pd.DataFrame({
        "customer_id": mess_ids(c["customer_id"]),
        "signup_date": fmt_dates(c["signup_date"]),
        "segment": variants(c["segment"], {
            "Small Business": ["SMB", "small business", " Small Business", "Small Biz"],
            "Mid-Market": ["Mid Market", "midmarket", "MID-MARKET"], "Enterprise": ["ENTERPRISE", "enterprise "],
            "Startup": ["start-up", "STARTUP"]}, 0.10),
        "industry": variants(c["industry"], {"Technology": ["Tech", "technology"], "Finance": ["Financial Services"],
                                             "Healthcare": ["Health Care"]}, 0.06),
        "country": variants(c["country"], {"USA": ["US", "United States", "U.S.A."], "UK": ["United Kingdom", "GB"],
                                           "Germany": ["DE"], "Canada": ["CA"]}, 0.12),
        "plan": variants(c["plan"], {p: [p.lower(), p.upper(), f" {p}"] for p in
                                     ["Basic", "Professional", "Business", "Enterprise"]}, 0.06),
    })
    r = rng.random(len(c))
    m = c["mrr"].astype(int).astype(str)
    out["mrr"] = np.where(r < 0.03, "", np.where(r < 0.33, "$" + m + ".00", np.where(r < 0.40, m + ".0", m)))
    out["contract_length_months"] = c["contract_length"]
    out["seats"] = c["number_of_users"]
    out["support_tickets_monthly"] = c["support_tickets"]
    out["usage_score"] = np.where(rng.random(len(c)) < 0.01, "", c["usage_score"].astype(str))
    out["nps_score"] = np.where(rng.random(len(c)) < 0.01, "N/A", c["nps_score"].astype(str))
    churn = fmt_dates(c["churn_date"])
    blank = rng.choice(["", "NULL", "N/A"], len(c), p=[0.8, 0.12, 0.08])
    out["churn_date"] = np.where(c["churn_date"].isna(), blank, churn)
    base = pd.Timestamp("2025-01-02 06:00:00")
    out["record_updated_at"] = (base + pd.to_timedelta(rng.integers(0, 3600, len(c)), unit="s")).strftime(
        "%Y-%m-%d %H:%M:%S")

    # Stale versions: an older record for 30 customers, before a plan change
    stale = out.sample(30, random_state=1).copy()
    downgrade = {"Enterprise": ("Business", "399"), "Business": ("Professional", "149"),
                 "Professional": ("Basic", "49"), "Basic": ("Basic", "49")}
    for i in stale.index:
        p = c.loc[i, "plan"]
        stale.loc[i, "plan"], stale.loc[i, "mrr"] = downgrade[p]
    stale["record_updated_at"] = "2024-06-30 23:59:59"
    dupes = out.sample(40, random_state=2)
    raw = pd.concat([out, stale, dupes]).sample(frac=1, random_state=3).reset_index(drop=True)
    return raw


def transactions(t: pd.DataFrame) -> pd.DataFrame:
    t = t.copy()
    t["transaction_date"] = pd.to_datetime(t["transaction_date"])
    out = pd.DataFrame({"txn_id": t["transaction_id"], "customer_ref": mess_ids(t["customer_id"])})
    r = rng.random(len(t))
    iso = t["transaction_date"].dt.strftime("%Y-%m-%d")
    out["txn_date"] = np.where(r < 0.10, iso + " 00:00:00",
                               np.where(r < 0.20, t["transaction_date"].dt.strftime("%d/%m/%Y"), iso))
    a = t["amount"].map(lambda v: f"{v:,.2f}")
    r = rng.random(len(t))
    out["amount"] = np.where(r < 0.10, "$" + a, np.where(t["amount"] >= 1000, a, t["amount"].map(lambda v: f"{v:.2f}")))
    out["currency"] = np.where(rng.random(len(t)) < 0.05, "usd", "USD")
    out["txn_type"] = t["transaction_type"]
    out["status"] = variants(t["status"], {"Completed": ["completed", "COMPLETED", "Completed "]}, 0.05)
    out["payment_method"] = variants(t["payment_method"], {
        "Credit Card": ["credit card", "CreditCard", "CC"], "ACH": ["ach", "Bank Transfer (ACH)"],
        "Wire Transfer": ["wire", "WIRE TRANSFER"], "PayPal": ["paypal", "Pay Pal"]}, 0.08)
    out["source_file"] = "billing_export_" + t["transaction_date"].dt.year.astype(str) + ".csv"

    # Failed attempts 1-3 days before a successful retry
    fail = out.sample(frac=0.015, random_state=4).copy()
    fd = t.loc[fail.index, "transaction_date"] - pd.to_timedelta(rng.integers(1, 4, len(fail)), unit="D")
    fail["txn_date"] = fd.dt.strftime("%Y-%m-%d")
    fail["txn_id"] = fail["txn_id"] + "_F1"
    fail["status"] = rng.choice(["Failed", "FAILED", "failed"], len(fail), p=[0.8, 0.1, 0.1])
    # 2023 batch double-loaded
    dup = out[out["source_file"] == "billing_export_2023.csv"].sample(frac=0.04, random_state=5).copy()
    # Test payments
    test = pd.DataFrame({"txn_id": [f"TEST_TXN_{i:03d}" for i in range(1, 26)], "customer_ref": "TEST_ACCOUNT",
                         "txn_date": pd.date_range("2022-01-15", periods=25, freq="35D").strftime("%Y-%m-%d"),
                         "amount": "0.01", "currency": "USD", "txn_type": "Subscription", "status": "Completed",
                         "payment_method": "Credit Card", "source_file": "billing_export_test.csv"})
    raw = pd.concat([out, fail, dup, test]).sample(frac=1, random_state=6).reset_index(drop=True)
    return raw


def main():
    c = pd.read_csv(SRC / "financial_customers.csv")
    t = pd.read_csv(SRC / "financial_transactions.csv.gz")
    OUT.mkdir(parents=True, exist_ok=True)
    cr, tr = customers(c), transactions(t)
    cr.to_csv(OUT / "customers_raw.csv", index=False)
    tr.to_csv(OUT / "transactions_raw.csv", index=False)
    pd.DataFrame([
        {"metric": "customers", "value": str(len(c))},
        {"metric": "churned_customers", "value": str(int(c["is_churned"].sum()))},
        {"metric": "completed_transactions", "value": str(len(t))},
        {"metric": "completed_revenue", "value": round(float(t["amount"].sum()), 2)},
        {"metric": "revenue_2024", "value": round(float(t.loc[t["transaction_date"].str[:4] == "2024", "amount"].sum()), 2)},
    ]).to_csv(OUT / "control_totals.csv", index=False)
    print(f"customers_raw: {len(cr):,} rows; transactions_raw: {len(tr):,} rows")


if __name__ == "__main__":
    main()
