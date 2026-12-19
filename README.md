# Customer Segmentation & Repeat-Purchase Analysis
### SQL Server · Python · Machine Learning · Power BI

> End-to-end analytics project on 1M+ e-commerce transactions: data cleaning, T-SQL RFM analysis, K-means clustering, a time-based repeat-purchase model, and a 3-page Power BI dashboard that ends in an actionable win-back list.

![Executive Overview](images/page1_overview.png)

---

## Table of Contents
1. [Business Problem](#1-business-problem)
2. [Key Results](#2-key-results)
3. [Architecture](#3-architecture)
4. [Dataset](#4-dataset)
5. [Data Cleaning](#5-data-cleaning)
6. [SQL Analysis: RFM](#6-sql-analysis-rfm)
7. [K-means Clustering](#7-k-means-clustering)
8. [Repeat-Purchase Model](#8-repeat-purchase-model)
9. [Power BI Dashboard](#9-power-bi-dashboard)
10. [How the Tools Connect](#10-how-the-tools-connect)
11. [Business Recommendations](#11-business-recommendations)
12. [Limitations and Assumptions](#12-limitations-and-assumptions)
13. [Mistakes I Caught Along the Way](#13-mistakes-i-caught-along-the-way)
14. [Project Structure](#14-project-structure)
15. [How to Reproduce](#15-how-to-reproduce)
16. [Tech Stack](#16-tech-stack)
17. [Author](#17-author)

---

## 1. Business Problem

A UK-based online gift retailer sends roughly the same marketing to every customer. The business needs to answer four questions:

1. **Who are our most valuable customers**, and how dependent is revenue on them?
2. **Who used to buy regularly but has gone quiet?**
3. **Which customers are likely to buy again** in the next 90 days?
4. **Who should the marketing team contact first**, and with what kind of offer?

This project answers them by segmenting customers two ways (rule-based RFM and K-means), scoring repeat-purchase likelihood with a leak-free model, and delivering a prioritised win-back list in Power BI.

---

## 2. Key Results

| Metric | Value |
|---|---|
| Customers analysed | **5,839** |
| Revenue analysed | **$16.46M** (Dec 2009 to Dec 2011) |
| Customers behind 73.7% of revenue | **20.3%** (High-Value Regulars cluster) |
| RFM Champions | 23.6% of customers, **69.4%** of revenue |
| K-means clusters | **4** (silhouette 0.37, stable across seeds: ARI ≥ 0.997) |
| Repeat-purchase model | Logistic Regression, **ROC-AUC 0.79** on a time-based test |
| Model ranking works | High band repurchased **76.1%** vs Low band **19.5%** |
| Win-back list | **1,047 customers**, **$1.60M** historical spend |

**Headline insights**

- Revenue is highly concentrated: about one in five customers produces nearly three quarters of sales.
- The largest group (34% of customers, "Lapsed One-Timers") buys once and disappears, and generates only 3.7% of revenue.
- 1,439 "Fading Regulars" used to order about 4 times each (median) but have been silent for about six months. They are the best win-back target.
- Recency is by far the strongest predictor of a repeat purchase. Extra features such as cancellations and product variety added almost nothing.

---

## 3. Architecture

```
┌──────────────────────────────────────────────────────────────────────┐
│  RAW DATA   online_retail_II.csv   (1,067,371 rows x 8 columns)      │
└───────────────────────────────┬──────────────────────────────────────┘
                                ▼
┌──────────────────────────────────────────────────────────────────────┐
│  PYTHON / JUPYTER: data cleaning (pandas)                            │
│  remove adjustments, move cancellations, drop missing CustomerID,    │
│  remove non-products and duplicates, match reversed orders           │
└───────────────────────────────┬──────────────────────────────────────┘
                                │  SQLAlchemy + pyodbc  (DataFrame.to_sql)
                                ▼
┌──────────────────────────────────────────────────────────────────────┐
│  SQL SERVER  (database: RetailDB)                                    │
│  tables : transactions, cancellations                                │
│  views  : vw_rfm_base, vw_rfm_segments   (CTE, PERCENT_RANK, CASE)   │
│           vw_monthly_revenue, vw_country_revenue                     │
└───────────────────────────────┬──────────────────────────────────────┘
                                │  pandas.read_sql
                                ▼
┌──────────────────────────────────────────────────────────────────────┐
│  PYTHON / JUPYTER: machine learning                                  │
│  K-means (log + scaling, k=4)    Repeat-purchase model (time split)  │
└───────────────────────────────┬──────────────────────────────────────┘
                                │  to_sql: customer_clusters, customer_scores
                                ▼
┌──────────────────────────────────────────────────────────────────────┐
│  SQL SERVER                                                          │
│  vw_customer_segments  (RFM + cluster)                               │
│  vw_customer_final     (RFM + cluster + repeat score)                │
└───────────────────────────────┬──────────────────────────────────────┘
                                │  Get Data > SQL Server (Import)
                                ▼
┌──────────────────────────────────────────────────────────────────────┐
│  POWER BI   Power Query (sort helpers) + DAX measures                │
│  Page 1 Executive Overview | Page 2 Segment Profiles | Page 3 List   │
└──────────────────────────────────────────────────────────────────────┘
```

**Why this design:** pandas handles messy row-level cleaning, SQL Server holds the single source of truth and the business logic (RFM), Python adds the statistical modelling, and Power BI reads the final results straight from SQL views so every number traces back to one place.

---

## 4. Dataset

**Online Retail II** (UCI Machine Learning Repository / Kaggle): all transactions of a UK-based, registered, non-store online retailer between 1 Dec 2009 and 9 Dec 2011. The retailer mainly sells unique all-occasion gift-ware, and many customers are wholesalers.

| Column | Description |
|---|---|
| `Invoice` | Invoice number. A leading **C** marks a cancellation; a leading **A** marks an accounting adjustment |
| `StockCode` | Product code |
| `Description` | Product name |
| `Quantity` | Units per transaction (negative for returns) |
| `InvoiceDate` | Date and time of the transaction |
| `Price` | Unit price in GBP |
| `Customer ID` | Customer identifier (missing for about 23% of rows) |
| `Country` | Customer country |

The raw file is not included in this repository (about 90 MB). Download it from [Kaggle: Online Retail II UCI](https://www.kaggle.com/datasets/mashlyn/online-retail-ii-uci) and place `online_retail_II.csv` in the `data/` folder.

---

## 5. Data Cleaning

The original DataFrame (`seg`) is never modified. All work happens on a copy (`seg_clean`), so any step can be rerun from scratch.

### Fault finding

| Finding | Count | Decision |
|---|---|---|
| Missing `Customer ID` | 243,007 rows (22.77%) | Remove: segmentation needs a customer |
| Cancelled invoices (`C...`) | 19,494 rows | Keep in a **separate table**, do not discard |
| Negative quantity but not a cancellation | 3,457 rows | Remove: stock write-offs ("damages", "lost"), price 0, no customer |
| Adjustment invoices (`A...`) | 6 rows | Remove: bad-debt accounting, not sales |
| Non-product stock codes | 2,915 rows | Remove: POST, DOT, M, C2, D, S, BANK CHARGES, ADJUST, AMAZONFEE, gift vouchers |
| Zero or negative price | 71 rows | Remove |
| Exact duplicate rows | 26,055 rows | Remove (2.1% of revenue); see assumptions |

### Cleaning log

| Step | Rows before | Rows after | Removed |
|---|---|---|---|
| 1. Remove adjustment invoices | 1,067,371 | 1,067,365 | 6 |
| 2. Move cancelled invoices to `cancellations` | 1,067,365 | 1,047,871 | 19,494 |
| 3. Remove rows with missing Customer ID | 1,047,871 | 805,620 | 242,251 |
| 4. Remove Quantity ≤ 0 or Price ≤ 0 | 805,620 | 805,549 | 71 |
| 5. Remove non-product stock codes | 805,549 | 802,634 | 2,915 |
| 6. Remove exact duplicates | 802,634 | 776,579 | 26,055 |
| 7. Remove fully reversed orders | 776,579 | 770,358 | 6,221 |
| 8. Remove one price entry error (in SQL) | 770,358 | **770,357** | 1 |

The rows without a Customer ID were worth about 13.7% of raw revenue. They cannot be used for customer-level analysis, but this should be kept in mind when reading the revenue totals.

### The most important cleaning step: reversed orders

After the standard cleaning, the "biggest spender" in the data was customer **16446**, with $168,472. Checking the top transactions showed that this was a single order of 80,995 units placed on 9 Dec 2011 at 09:15 and **cancelled 12 minutes later**. The real purchasing of that customer was **$2.90**.

Cancellations were already in a separate table, so a naive analysis would have counted the order as a sale and crowned this customer a "Champion". I added a matching rule:

> A sale is removed if the **same customer** later cancelled the **same product** in the **same quantity**. Matching is done in time order so repeat purchases are not collapsed.

This removed 6,221 sale rows (3.36% of sales revenue). Not every large order was a reversal: customer 15749 cancelled an order and **re-entered it 12 minutes later at corrected prices**. The rule correctly kept the re-entered (real) order.

Another entry, a picnic basket billed at $649.50 per unit (the cancellation shows $4.95), was a data-entry error and was removed in SQL.

---

## 6. SQL Analysis: RFM

After cleaning, the data was loaded into SQL Server (see [section 10](#10-how-the-tools-connect)), and counts and revenue were verified to match Python exactly (770,358 rows, 5,839 customers, $16,495,829.91 before the final fix).

### Data quality and exploration queries

- Row count, distinct customers, invoices, revenue, date range
- Monthly revenue and orders with `FORMAT(InvoiceDate, 'yyyy-MM')`
- Top 10 countries by revenue, with share of total via a subquery
- Column data types from `INFORMATION_SCHEMA.COLUMNS`

### RFM definition

| Metric | Definition |
|---|---|
| **Recency** | Days between the customer's last purchase and **10 Dec 2011** (one day after the last transaction) |
| **Frequency** | Number of distinct invoices |
| **Monetary** | Total revenue (gross purchases, returns not netted) |

```sql
CREATE OR ALTER VIEW vw_rfm_base AS
SELECT CustomerID,
       DATEDIFF(day, MAX(InvoiceDate), '2011-12-10') AS Recency,
       COUNT(DISTINCT Invoice)                       AS Frequency,
       ROUND(SUM(Revenue), 2)                        AS Monetary
FROM transactions
GROUP BY CustomerID;
```

```sql
CREATE OR ALTER VIEW vw_rfm_segments AS
WITH ranked AS (
    SELECT CustomerID, Recency, Frequency, Monetary,
           PERCENT_RANK() OVER (ORDER BY Recency   DESC) AS pr_r,
           PERCENT_RANK() OVER (ORDER BY Frequency ASC)  AS pr_f,
           PERCENT_RANK() OVER (ORDER BY Monetary  ASC)  AS pr_m
    FROM vw_rfm_base
),
scored AS (
    SELECT CustomerID, Recency, Frequency, Monetary,
           LEAST(5, FLOOR(pr_r * 5) + 1) AS R,
           LEAST(5, FLOOR(pr_f * 5) + 1) AS F,
           LEAST(5, FLOOR(pr_m * 5) + 1) AS M
    FROM ranked
)
SELECT *,
       CASE
           WHEN R >= 4 AND F >= 4 THEN 'Champions'
           WHEN R >= 3 AND F >= 3 THEN 'Loyal'
           WHEN R >= 4 AND F <= 2 THEN 'New / Promising'
           WHEN R <= 2 AND F >= 3 THEN 'At Risk'
           WHEN R <= 2 AND F <= 2 THEN 'Lost'
           ELSE 'Needs Attention'
       END AS Segment
FROM scored;
```

`LEAST` requires SQL Server 2022. On older versions replace it with a `CASE` expression.

### RFM segments

| Segment | Customers | % customers | % revenue | Avg recency (days) | Avg orders | Avg spend |
|---|---|---|---|---|---|---|
| Champions | 1,379 | 23.6% | **69.4%** | 19 | 16.2 | $8,283 |
| Loyal | 1,189 | 20.4% | 14.9% | 76 | 5.6 | $2,062 |
| At Risk | 706 | 12.1% | 8.3% | 359 | 5.5 | $1,926 |
| Lost | 1,634 | 28.0% | 4.4% | 453 | 1.3 | $442 |
| New / Promising | 506 | 8.7% | 1.7% | 27 | 1.5 | $538 |
| Needs Attention | 425 | 7.3% | 1.4% | 107 | 1.4 | $537 |

![RFM and cluster summary](images/page2_segments.png)

---

## 7. K-means Clustering

RFM rules are a convention chosen by a human. K-means lets the data decide the groups, and the two can then be compared.

**Preparation**

| Feature | Skewness before log | After `log1p` |
|---|---|---|
| Recency | 0.89 | -0.45 |
| Frequency | 11.97 | 1.00 |
| Monetary | **26.74** | **0.24** |

Monetary has a median of $851 but a maximum of $579,129. Without the log transform, a handful of customers would dominate the clustering. After `log1p`, features were standardised with `StandardScaler`.

**Choosing k** (k = 2 to 8, `n_init=10`, `random_state=42`)

| k | Silhouette |
|---|---|
| 2 | 0.439 |
| 3 | 0.348 |
| **4** | **0.367** |
| 5 | 0.346 |
| 6 | 0.335 |
| 8 | 0.294 |

![k selection](images/kmeans_k_selection.png)

k = 2 scores highest but only separates active from inactive customers, which is too coarse to act on. k = 4 is a local peak in silhouette, sits at the mild bend of the elbow curve, and gives four distinct actions.

**Honest note:** a silhouette of about 0.37 means the clusters are moderately separated. RFM data is a continuous spread rather than naturally distinct blobs, so K-means is better described as splitting customers into four interpretable groups than as discovering hidden ones.

**Stability:** re-fitting with four other seeds gave an Adjusted Rand Index of 1.0, 1.0, 1.0 and 0.997 against the base model, so the clusters are reproducible.

### Cluster profiles (medians, because averages are skewed by large customers)

| Cluster | Customers | % customers | % revenue | Median recency | Median orders | Median spend |
|---|---|---|---|---|---|---|
| **High-Value Regulars** | 1,184 | 20.3% | **73.7%** | 17 days | 13 | $4,858 |
| **Fading Regulars** | 1,439 | 24.6% | 16.3% | 185 days | 4 | $1,447 |
| **Recent Low-Spenders** | 1,257 | 21.5% | 6.3% | 24 days | 3 | $712 |
| **Lapsed One-Timers** | 1,959 | 33.6% | 3.7% | 402 days | 1 | $270 |

### K-means versus RFM

| Observation | Number |
|---|---|
| High-Value Regulars that are RFM Champions | 1,049 of 1,184 (89%) |
| Lapsed One-Timers that are RFM Lost | 1,527 of 1,959 (78%) |
| RFM Lost customers that K-means places in Lapsed One-Timers | 1,527 of 1,634 (93%) |
| RFM Champions placed in **Recent Low-Spenders** | 235 |
| RFM Loyal customers placed in **Fading Regulars** | 588 (average recency 108 days) |

Two independent methods agree on the extremes, which increases confidence in the groups. They differ in the middle: 235 customers are frequent and recent, so RFM calls them Champions, but they spend far less than the real top group, so K-means separates them. And 588 "Loyal" customers have been quiet for about 3.5 months, which a rank-based rule does not flag.

---

## 8. Repeat-Purchase Model

**Question:** which customers will buy again in the next 90 days?

### Avoiding data leakage

Building features from the whole dataset and labelling the same customers would let the model see the future. Instead, the split is **by time**:

| | Feature window | Label window | Customers | Repeat rate |
|---|---|---|---|---|
| Train | before 10 Jun 2011 | 10 Jun to 10 Sep 2011 | 4,935 | 32.5% |
| Test | before 10 Sep 2011 | 10 Sep to 9 Dec 2011 | 5,248 | 43.5% |

Features per customer, computed only from data before the cutoff: Recency, Tenure, Frequency, Monetary, number of distinct products, average order value, number of cancellations.

### Results (test period)

| Model | Accuracy | Precision | Recall | ROC-AUC |
|---|---|---|---|---|
| Baseline (predict nobody returns) | 0.565 | 0.000 | 0.000 | 0.500 |
| **Logistic Regression** | 0.727 | 0.709 | 0.634 | **0.791** |
| Random Forest | 0.730 | 0.747 | 0.575 | 0.789 |

The two models perform the same (AUC differs by 0.002), so the simpler, more explainable Logistic Regression was chosen.

**Permutation importance (Random Forest, test set, drop in ROC-AUC)**

| Feature | Importance |
|---|---|
| Recency | **0.088** |
| Frequency | 0.024 |
| Monetary | 0.020 |
| Tenure | 0.007 |
| Products, Cancellations, Average order value | about 0 |

Seven features were tried and only the three RFM features did real work, which supports the RFM framework itself.

### Does the ranking hold up?

Customers were grouped by model score (thresholds 0.3 and 0.6) and compared with what they actually did:

| Band | Customers | Avg model score | Actually repurchased |
|---|---|---|---|
| Low | 2,135 | 0.165 | **19.5%** |
| Medium | 1,554 | 0.444 | **43.8%** |
| High | 1,559 | 0.789 | **76.1%** |

### Scoring today's customers

The final model was fitted on train and test combined and used to score every customer as of 10 Dec 2011. Because `class_weight="balanced"` was used, the output is treated as a **ranking score**, not a literal probability. The dashboard shows "likelihood bands" rather than percentages.

---

## 9. Power BI Dashboard

### Page 1: Executive Overview (management)
- Cards: Total Customers (5,839), Total Revenue ($16.46M), Avg Spend per Customer ($2,818), Revenue from Top Cluster (73.7%)
- Monthly revenue line (25 months; Dec 2011 is partial, data ends 9 Dec)
- Customers vs revenue share by cluster
- Top 10 countries by revenue (UK 83.6%)

![Page 1](images/page1_overview.png)

### Page 2: Segment Profiles (marketing)
- Cluster profile table with medians
- K-means versus RFM matrix
- Repeat-purchase band mix by cluster

![Page 2](images/page2_segments.png)

### Page 3: Win-back List (retention team)
- Page filters: Cluster = Fading Regulars, Repeat band = Medium or Low
- 1,047 customers, $1.60M historical spend, average $1,528
- Customer table sorted by past spend, with slicers for RFM segment and band

![Page 3](images/page3_winback.png)

### Data model

| Power BI table | Source view | Purpose |
|---|---|---|
| `Customers` | `vw_customer_final` | One row per customer: RFM, segment, cluster, repeat score and band |
| `Monthly` | `vw_monthly_revenue` | Revenue, orders, customers per month |
| `Countries` | `vw_country_revenue` | Revenue and customers per country |
| `_Measures` | (empty table) | Holds all DAX measures |

The three tables are intentionally **not related**. As a result, the cluster slicer filters Page 1 cards and the cluster chart, but not the monthly or country charts, which are labelled accordingly.

### Power Query helper columns (created in Power Query, not DAX)

```
Band Order    = if [Repeat_Band] = "High" then 1 else if [Repeat_Band] = "Medium" then 2 else 3
Cluster Order = if [ClusterName] = "High-Value Regulars" then 1
                else if [ClusterName] = "Fading Regulars" then 2
                else if [ClusterName] = "Recent Low-Spenders" then 3 else 4
```

They drive "Sort by column" so bands and clusters appear in a logical order. They were deliberately built in Power Query: building them as DAX columns and sorting the source column by them creates a circular dependency error.

### Key DAX measures

```DAX
Total Customers = COUNTROWS(Customers)
Total Revenue   = SUM(Customers[Monetary])
Avg Spend Text  = "$" & FORMAT(DIVIDE([Total Revenue], [Total Customers]), "#,##0")

% of Customers  = DIVIDE([Total Customers],
                    CALCULATE([Total Customers], ALLSELECTED(Customers)))
% of Revenue    = DIVIDE([Total Revenue],
                    CALCULATE([Total Revenue], ALLSELECTED(Customers)))

Top Cluster Revenue % =
DIVIDE(
    CALCULATE([Total Revenue], Customers[ClusterName] = "High-Value Regulars", ALL(Customers)),
    CALCULATE([Total Revenue], ALL(Customers)))

Median Recency = MEDIAN(Customers[Recency])
Median Orders  = MEDIAN(Customers[Frequency])
Median Spend   = MEDIAN(Customers[Monetary])
Monthly Revenue = SUM(Monthly[Revenue])
```

### Validation: numbers match across all three tools

| Check | Python | SQL Server | Power BI |
|---|---|---|---|
| Customers | 5,839 | 5,839 | 5,839 |
| Revenue | $16.46M | $16,456,859.91 | $16.46M |
| Top cluster revenue share | 73.7% | 73.7% | 73.67% |
| Win-back customers | 1,047 | 961 + 86 = 1,047 | 1,047 |

---

## 10. How the Tools Connect

### 10.1 Jupyter to SQL Server (write and read)

Python connects through **SQLAlchemy** using the **pyodbc** driver and the Microsoft ODBC Driver for SQL Server.

**Prerequisites**
1. SQL Server (Express or Developer edition) and SQL Server Management Studio (SSMS)
2. [Microsoft ODBC Driver 17 or 18 for SQL Server](https://learn.microsoft.com/sql/connect/odbc/download-odbc-driver-for-sql-server)
3. `pip install sqlalchemy pyodbc pandas`

**Step 1: create the database in SSMS**

```sql
CREATE DATABASE RetailDB;
```

**Step 2: create the connection in Jupyter**

```python
import urllib
from sqlalchemy import create_engine, text

server = r"YOUR-PC-NAME\SQLEXPRESS"      # shown in the SSMS connection dialog
params = urllib.parse.quote_plus(
    f"DRIVER={{ODBC Driver 17 for SQL Server}};SERVER={server};"
    "DATABASE=RetailDB;Trusted_Connection=yes;TrustServerCertificate=yes;"
    "Connection Timeout=10;"
)
engine = create_engine(f"mssql+pyodbc:///?odbc_connect={params}", fast_executemany=True)

# connection test (should return your server and database name)
with engine.connect() as c:
    print(c.execute(text("SELECT @@SERVERNAME, DB_NAME()")).fetchall())
```

`Trusted_Connection=yes` uses Windows authentication, so no password is stored in the code. `fast_executemany=True` makes bulk inserts of 770K rows practical.

**Step 3: write cleaned data to SQL Server**

```python
sales = seg_clean.rename(columns={"Customer ID": "CustomerID"})
canc  = seg_cancel.rename(columns={"Customer ID": "CustomerID"})

sales.to_sql("transactions",  engine, if_exists="replace", index=False, chunksize=10000)
canc.to_sql("cancellations", engine, if_exists="replace", index=False, chunksize=10000)
```

**Step 4: verify in SSMS that the numbers match Python**

```sql
SELECT COUNT(*) AS total_rows,
       COUNT(DISTINCT CustomerID) AS customers,
       ROUND(SUM(Revenue), 2) AS revenue
FROM transactions;
```

**Step 5: read SQL results back into Python for modelling**

```python
rfm = pd.read_sql(
    "SELECT CustomerID, Recency, Frequency, Monetary, R, F, M, Segment FROM vw_rfm_segments",
    engine)
```

**Step 6: send model outputs back to SQL Server**

```python
rfm[["CustomerID", "Cluster", "ClusterName"]].to_sql(
    "customer_clusters", engine, if_exists="replace", index=False)

score.reset_index()[["CustomerID", "Repeat_Prob", "Repeat_Band"]].to_sql(
    "customer_scores", engine, if_exists="replace", index=False)
```

**Step 7: join everything into the final view for Power BI (in SSMS)**

```sql
CREATE OR ALTER VIEW vw_customer_segments AS
SELECT s.CustomerID, s.Recency, s.Frequency, s.Monetary, s.R, s.F, s.M, s.Segment,
       c.Cluster, c.ClusterName
FROM vw_rfm_segments s
JOIN customer_clusters c ON c.CustomerID = s.CustomerID;

CREATE OR ALTER VIEW vw_customer_final AS
SELECT s.CustomerID, s.Recency, s.Frequency, s.Monetary,
       s.Segment, s.ClusterName,
       p.Repeat_Prob, p.Repeat_Band
FROM vw_customer_segments s
JOIN customer_scores p ON p.CustomerID = s.CustomerID;
```

Each `CREATE VIEW` must be executed as the first statement of its own batch in SSMS.

### 10.2 SQL Server to Power BI

1. In Power BI Desktop: **Home → Get data → SQL Server**
2. **Server:** the same value used in Python (for example `YOUR-PC-NAME\SQLEXPRESS`). **Database:** `RetailDB`. **Data Connectivity mode:** **Import**
3. If asked for credentials, choose **Windows** and connect
4. In the Navigator, tick `vw_customer_final`, `vw_monthly_revenue`, `vw_country_revenue`, then **Load**
5. Rename the tables to `Customers`, `Monthly`, `Countries`
6. Add the helper columns in Power Query, create the `_Measures` table, and build the pages

Power BI reads **views**, not raw tables, so all business logic lives in one place (SQL) and the dashboard only visualises it. To refresh after new data or a new model run: update the SQL tables, then press **Refresh** in Power BI.

### 10.3 Troubleshooting

| Problem | Cause and fix |
|---|---|
| Cell runs forever (`[*]`) | Wrong server name. Copy it exactly from the SSMS connection dialog and run the connection test with `Connection Timeout=10` |
| `Data source name not found` | ODBC driver missing or wrong version. Install it, or change `ODBC Driver 17` to `18` |
| `Cannot open database "RetailDB"` | Database not created yet. Run `CREATE DATABASE RetailDB;` in SSMS |
| `Login failed` | Windows authentication not allowed for your user. Check SSMS login method |
| Red `_count_physical_cores` / `subprocess` traceback from scikit-learn | Harmless joblib warning on Windows. Set `os.environ["LOKY_MAX_CPU_COUNT"] = "4"` before importing scikit-learn |
| Red squiggles under view names in SSMS | IntelliSense cache. Press `Ctrl+Shift+R`; results are unaffected |
| "Circular dependency" in Power BI when sorting | The sort column was a DAX column built from the column being sorted. Create the sort column in Power Query instead |
| Card shows "6K" instead of 5,839 | Display units. Set to None, or use a `FORMAT(..., "#,##0")` text measure |

---

## 11. Business Recommendations

| Cluster | Customers | Action |
|---|---|---|
| **High-Value Regulars** (20% of customers, 74% of revenue) | 1,184 | Protect: loyalty perks, early access to new ranges, a named account contact. Losing even a few has an outsized cost |
| **Fading Regulars** | 1,439 | Win back first. They ordered about 4 times before going quiet. Start with the 1,047 in the win-back list, ranked by past spend; recent drifters (RFM "Loyal") get a prompt reminder, long-silent ones a last-chance offer, and large accounts a personal call |
| **Recent Low-Spenders** | 1,257 | Grow the basket: bundles, free-shipping thresholds, cross-sell. They are active but spend little |
| **Lapsed One-Timers** | 1,959 | Do not spend heavily. Low-cost automated email only; review onboarding to understand why first-time buyers do not return |

Further suggestions:
- Treat wholesale-looking accounts (for example Ireland: 3 customers, $569K) as a separate B2B segment.
- Run an **A/B test** on the win-back offer (see limitations). Without a control group, the effect of the offer is unknown.

---

## 12. Limitations and Assumptions

- **Public dataset.** Not internal data of a real company; the techniques are the same as in practice.
- **Rows without Customer ID** (about 13.7% of raw revenue) cannot be segmented.
- **Exact duplicates were removed.** Some may be genuine repeat scans of the same item in one invoice, so a small amount of revenue may be understated (2.1% of revenue).
- **Reversal matching is rule-based.** It matches customer, product and quantity. A few unusual cases may remain; extreme values are handled by the log transform in clustering.
- **Monetary is gross purchases.** Partial returns outside the matching rule are not netted.
- **RFM thresholds and segment names are a standard convention**, not derived from the data.
- **Moderate cluster separation** (silhouette 0.37). The groups are useful but not sharply distinct.
- **Seasonality.** The test window (Sep to Dec) is the gift-season peak, with a repeat rate of 43.5% against 32.5% in training. Absolute performance would look different in a quiet period. Scores for 10 Dec 2011 onwards describe a quieter period, so absolute rates will likely be lower.
- **Scores are for ranking.** The model uses class weighting, so a score is not a literal probability.
- **Historical spend is not future revenue.** The $1.60M in the win-back list is what these customers spent before, not what will be recovered.
- **No causal claim.** The project describes who is likely to return; it does not show that an offer changes that.
- **December 2011** is partial (data ends 9 Dec), which makes the last point of the monthly chart look like a fall.
- **No deployment.** The pipeline is run manually.

**Possible next steps:** SHAP for per-customer explanations, gradient boosting, survival analysis for time to next purchase, and a live A/B test of the win-back offer.

---

## 13. Mistakes I Caught Along the Way

1. **A cancelled order made the top spender look like a $168K customer.** Found by inspecting the largest transactions and joining them to the cancellations table. Fixed with quantity-matched reversal removal.
2. **`NTILE(5)` gave different F scores to customers with identical order counts.** A tie check (`MIN(F)` versus `MAX(F)` per Frequency value) showed customers with 1 order landing in both F=1 and F=2. Replaced with `PERCENT_RANK`, which gives identical values identical scores. This moved about 230 customers between segments.
3. **A naive repeat-purchase model would have leaked the future.** Using RFM values built from the full dataset as features would reveal who buys later. Features were rebuilt from a cutoff date, with a time-based train/test split.
4. **Extra features did not help.** Cancellations and product variety showed no importance, so the final model stayed simple.
5. **My first guess about one customer was wrong.** A large order that looked like a reversed sale was a re-entered corrected invoice. The data, not the assumption, decided.

---

## 14. Project Structure

```
Customer-Segmentation-RFM-Analysis/
├── README.md
├── data/
│   └── README.md                  # link to dataset (raw CSV not committed)
├── notebooks/
│   └── Customer-Segmentation.ipynb
├── sql/
│   ├── 01_create_database.sql
│   ├── 02_data_quality_and_eda.sql
│   ├── 03_rfm_views.sql
│   └── 04_reporting_views.sql
├── powerbi/
│   └── Customer_Segmentation_Dashboard.pbix
└── images/
    ├── kmeans_k_selection.png
    ├── page1_overview.png
    ├── page2_segments.png
    └── page3_winback.png
```

---

## 15. How to Reproduce

1. Clone the repository and install dependencies

   ```bash
   pip install pandas numpy matplotlib seaborn scikit-learn sqlalchemy pyodbc
   ```

2. Download `online_retail_II.csv` from Kaggle into `data/`
3. Install SQL Server Express, SSMS and the ODBC driver, then run `sql/01_create_database.sql`
4. Run the notebook top to bottom. Update the `server` variable to your own instance name
5. Run the SQL scripts in order in SSMS (RFM views before the clustering section of the notebook, reporting views after it)
6. Open `powerbi/Customer_Segmentation_Dashboard.pbix`, go to **Data source settings**, point it at your server and **Refresh**

---

## 16. Tech Stack

| Area | Tools |
|---|---|
| Language | Python 3 |
| Data handling | pandas, NumPy |
| Database | SQL Server Express, SSMS, T-SQL (CTEs, window functions, views) |
| Python to database | SQLAlchemy, pyodbc |
| Machine learning | scikit-learn (K-means, Logistic Regression, Random Forest, permutation importance, silhouette, ARI) |
| Visualisation | Matplotlib, Seaborn, Power BI (Power Query, DAX) |
| Version control | Git, GitHub |

---

## 17. Author

**Karuna Kumari**
Aspiring Data Analyst

- LinkedIn: [YOUR-LINKEDIN-URL]
- Email: [YOUR-EMAIL]
- GitHub: [Karuna9502](https://github.com/Karuna9502)

Related project: [Customer Churn Prediction: Telecom Industry](https://github.com/Karuna9502/Customer-Churn-Prediction-Telecom-Industry)
