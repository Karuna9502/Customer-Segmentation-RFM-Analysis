CREATE DATABASE RetailDB;

USE RetailDB;

SELECT COUNT(*)                    AS total_rows,
       COUNT(DISTINCT CustomerID)  AS customers,
       COUNT(DISTINCT Invoice)     AS invoices,
       ROUND(SUM(Revenue), 2)      AS revenue,
       MIN(InvoiceDate)            AS first_date,
       MAX(InvoiceDate)            AS last_date
FROM transactions;

SELECT COUNT(*) AS cancellation_rows FROM cancellations;

SELECT COLUMN_NAME, DATA_TYPE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_NAME = 'transactions';

SELECT FORMAT(InvoiceDate, 'yyyy-MM')   AS month,
       COUNT(DISTINCT Invoice)          AS orders,
       COUNT(DISTINCT CustomerID)       AS customers,
       ROUND(SUM(Revenue), 2)           AS revenue
FROM transactions
GROUP BY FORMAT(InvoiceDate, 'yyyy-MM')
ORDER BY month;

SELECT TOP 10
       Country,
       COUNT(DISTINCT CustomerID) AS customers,
       ROUND(SUM(Revenue), 2)     AS revenue,
       ROUND(100.0 * SUM(Revenue) / (SELECT SUM(Revenue) FROM transactions), 1) AS pct_of_total
FROM transactions
GROUP BY Country
ORDER BY revenue DESC;

SELECT Invoice, StockCode, Description, Quantity, Price, Revenue, CustomerID
FROM transactions
WHERE Invoice = '556444' AND StockCode = '22502';

DELETE FROM transactions
WHERE Invoice = '556444' AND StockCode = '22502' AND Price > 600;

CREATE OR ALTER VIEW vw_rfm_base AS
SELECT CustomerID,
       DATEDIFF(day, MAX(InvoiceDate), '2011-12-10') AS Recency,
       COUNT(DISTINCT Invoice)                       AS Frequency,
       ROUND(SUM(Revenue), 2)                        AS Monetary
FROM transactions
GROUP BY CustomerID;

SELECT TOP 10 * FROM vw_rfm_base ORDER BY Monetary DESC;
SELECT COUNT(*) FROM vw_rfm_base;   -- 5,839 aana chahiye

CREATE OR ALTER VIEW vw_rfm_segments AS
WITH scored AS (
    SELECT CustomerID, Recency, Frequency, Monetary,
           NTILE(5) OVER (ORDER BY Recency   DESC) AS R,   -- 5 = sabse recent
           NTILE(5) OVER (ORDER BY Frequency ASC)  AS F,   -- 5 = sabse zyada orders
           NTILE(5) OVER (ORDER BY Monetary  ASC)  AS M    -- 5 = sabse zyada kharch
    FROM vw_rfm_base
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


SELECT Frequency, COUNT(*) AS customers, MIN(F) AS min_F, MAX(F) AS max_F
FROM vw_rfm_segments
WHERE Frequency <= 4
GROUP BY Frequency
ORDER BY Frequency;

SELECT Segment,
       COUNT(*)                                                                  AS customers,
       CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5,1))            AS pct_customers,
       ROUND(SUM(Monetary), 0)                                                   AS revenue,
       CAST(100.0 * SUM(Monetary) / SUM(SUM(Monetary)) OVER () AS DECIMAL(5,1))  AS pct_revenue,
       ROUND(AVG(Recency), 0)                                                    AS avg_recency_days,
       ROUND(AVG(CAST(Frequency AS float)), 1)                                   AS avg_orders,
       ROUND(AVG(Monetary), 0)                                                   AS avg_spend
FROM vw_rfm_segments
GROUP BY Segment
ORDER BY revenue DESC;

CREATE OR ALTER VIEW vw_customer_segments AS
SELECT s.CustomerID, s.Recency, s.Frequency, s.Monetary,
       s.R, s.F, s.M, s.Segment,
       c.Cluster, c.ClusterName
FROM vw_rfm_segments s
JOIN customer_clusters c ON c.CustomerID = s.CustomerID;

SELECT COUNT(*) AS customers FROM vw_customer_segments;   -- 5,839 aana chahiye

SELECT ClusterName, Segment, COUNT(*) AS customers
FROM vw_customer_segments
GROUP BY ClusterName, Segment
ORDER BY ClusterName, customers DESC;

SELECT Segment,
       COUNT(*)                  AS customers,
       AVG(Recency)              AS avg_recency_days,
       AVG(CAST(Frequency AS float)) AS avg_orders
FROM vw_customer_segments
WHERE ClusterName = 'Fading Regulars'
GROUP BY Segment
ORDER BY customers DESC;

CREATE OR ALTER VIEW vw_customer_final AS
SELECT s.CustomerID, s.Recency, s.Frequency, s.Monetary,
       s.Segment, s.ClusterName,
       p.Repeat_Prob, p.Repeat_Band
FROM vw_customer_segments s
JOIN customer_scores p ON p.CustomerID = s.CustomerID;

SELECT COUNT(*) AS customers FROM vw_customer_final;

SELECT ClusterName, Repeat_Band, COUNT(*) AS customers, ROUND(SUM(Monetary), 0) AS historical_spend
FROM vw_customer_final
GROUP BY ClusterName, Repeat_Band
ORDER BY ClusterName, Repeat_Band;

CREATE OR ALTER VIEW vw_monthly_revenue AS
SELECT DATEFROMPARTS(YEAR(InvoiceDate), MONTH(InvoiceDate), 1) AS MonthStart,
       COUNT(DISTINCT Invoice)     AS Orders,
       COUNT(DISTINCT CustomerID)  AS Customers,
       ROUND(SUM(Revenue), 2)      AS Revenue
FROM transactions
GROUP BY YEAR(InvoiceDate), MONTH(InvoiceDate);

CREATE OR ALTER VIEW vw_country_revenue AS
SELECT Country,
       COUNT(DISTINCT CustomerID) AS Customers,
       ROUND(SUM(Revenue), 2)     AS Revenue
FROM transactions
GROUP BY Country;