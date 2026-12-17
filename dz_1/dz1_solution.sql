SET search_path TO dz1;

-- ============ Задача 1. Когорты и ретеншн ============
WITH first_buy AS (
  SELECT customer_id, date_trunc('month', min(created_at))::date AS cohort
  FROM orders WHERE status <> 'cancelled' GROUP BY customer_id
),
buys AS (
  SELECT customer_id, date_trunc('month', created_at)::date AS m
  FROM orders WHERE status <> 'cancelled'
  GROUP BY customer_id, date_trunc('month', created_at)::date
),
cs AS (SELECT cohort, count(*) AS sz FROM first_buy GROUP BY cohort),
ret AS (
  SELECT fb.cohort, b.m AS month, count(*)::numeric AS active
  FROM first_buy fb JOIN buys b ON b.customer_id = fb.customer_id
  GROUP BY fb.cohort, b.m
)
SELECT c.cohort AS cohort_month, c.sz AS cohort_size,
  round(100.0*coalesce(r0.active,0)/c.sz,1) AS m0,
  CASE WHEN c.cohort+interval '1 month'<=date '2024-12-01' THEN round(100.0*coalesce(r1.active,0)/c.sz,1) END AS m1,
  CASE WHEN c.cohort+interval '2 month'<=date '2024-12-01' THEN round(100.0*coalesce(r2.active,0)/c.sz,1) END AS m2,
  CASE WHEN c.cohort+interval '3 month'<=date '2024-12-01' THEN round(100.0*coalesce(r3.active,0)/c.sz,1) END AS m3,
  CASE WHEN c.cohort+interval '4 month'<=date '2024-12-01' THEN round(100.0*coalesce(r4.active,0)/c.sz,1) END AS m4,
  CASE WHEN c.cohort+interval '5 month'<=date '2024-12-01' THEN round(100.0*coalesce(r5.active,0)/c.sz,1) END AS m5,
  CASE WHEN c.cohort+interval '6 month'<=date '2024-12-01' THEN round(100.0*coalesce(r6.active,0)/c.sz,1) END AS m6
FROM cs c
LEFT JOIN ret r0 ON r0.cohort=c.cohort AND r0.month=c.cohort
LEFT JOIN ret r1 ON r1.cohort=c.cohort AND r1.month=c.cohort+interval '1 month'
LEFT JOIN ret r2 ON r2.cohort=c.cohort AND r2.month=c.cohort+interval '2 month'
LEFT JOIN ret r3 ON r3.cohort=c.cohort AND r3.month=c.cohort+interval '3 month'
LEFT JOIN ret r4 ON r4.cohort=c.cohort AND r4.month=c.cohort+interval '4 month'
LEFT JOIN ret r5 ON r5.cohort=c.cohort AND r5.month=c.cohort+interval '5 month'
LEFT JOIN ret r6 ON r6.cohort=c.cohort AND r6.month=c.cohort+interval '6 month'
ORDER BY c.cohort;

-- ============ Задача 2а. Воронка (длинный формат) ============
WITH funnel AS (
  SELECT 'view' AS step, 1 AS ord, count(DISTINCT customer_id) AS cust FROM events WHERE event_type='view'
  UNION ALL
  SELECT 'cart',2,count(DISTINCT customer_id) FROM events WHERE event_type='cart'
  UNION ALL
  SELECT 'order',3,count(DISTINCT customer_id) FROM events WHERE event_type='order'
)
SELECT step AS шаг, step AS тип_события, cust AS клиенты,
  round(100.0*cust/lag(cust) OVER (ORDER BY ord),1) AS conv_prev_pct,
  round(100.0*cust/first_value(cust) OVER (ORDER BY ord),1) AS conv_first_pct
FROM funnel ORDER BY ord;

-- ============ Задача 2б. Воронка по неделям ============
SELECT date_trunc('week',created_at)::date AS week,
  count(DISTINCT created_at::date) AS days_with_events,
  count(DISTINCT customer_id) FILTER (WHERE event_type='view') AS views,
  count(DISTINCT customer_id) FILTER (WHERE event_type='cart') AS carts,
  count(DISTINCT customer_id) FILTER (WHERE event_type='order') AS orders,
  round(100.0*count(DISTINCT customer_id) FILTER (WHERE event_type='cart')
    /nullif(count(DISTINCT customer_id) FILTER (WHERE event_type='view'),0),1) AS view_to_cart_pct,
  round(100.0*count(DISTINCT customer_id) FILTER (WHERE event_type='order')
    /nullif(count(DISTINCT customer_id) FILTER (WHERE event_type='cart'),0),1) AS cart_to_order_pct,
  round(100.0*count(DISTINCT customer_id) FILTER (WHERE event_type='order')
    /nullif(count(DISTINCT customer_id) FILTER (WHERE event_type='view'),0),1) AS view_to_order_pct
FROM events GROUP BY date_trunc('week',created_at) ORDER BY week;

-- ============ Задача 3а. Выручка по дням ============
WITH days AS (SELECT generate_series(date '2024-01-01',date '2024-12-31',interval '1 day')::date AS d),
rev AS (SELECT o.created_at::date AS rd, sum(oi.quantity*oi.unit_price) AS revenue
  FROM orders o JOIN order_items oi ON oi.order_id=o.order_id WHERE o.status<>'cancelled' GROUP BY o.created_at::date)
SELECT d AS date, coalesce(r.revenue,0) AS revenue,
  round(avg(coalesce(r.revenue,0)) OVER (ORDER BY d ROWS BETWEEN 6 PRECEDING AND CURRENT ROW),2) AS ma7,
  sum(coalesce(r.revenue,0)) OVER (PARTITION BY date_trunc('month',d) ORDER BY d) AS mtd
FROM days d LEFT JOIN rev r ON r.rd=d.d ORDER BY d;

-- ============ Задача 3б. Топ-3 категории ============
WITH monthly AS (SELECT date_trunc('month',o.created_at)::date AS m, p.category,
  sum(oi.quantity*oi.unit_price) AS revenue
  FROM orders o JOIN order_items oi ON oi.order_id=o.order_id JOIN products p ON p.product_id=oi.product_id
  WHERE o.status<>'cancelled' GROUP BY 1,2),
ranked AS (SELECT m,category,revenue, row_number() OVER (PARTITION BY m ORDER BY revenue DESC) AS rn,
  sum(revenue) OVER (PARTITION BY m) AS month_total FROM monthly),
top3 AS (SELECT m,category,revenue,month_total, round(100.0*revenue/month_total,1) AS share_pct,
  lag(revenue) OVER (PARTITION BY category ORDER BY m) AS prev_rev FROM ranked WHERE rn<=3)
SELECT m AS month, row_number() OVER (PARTITION BY m ORDER BY revenue DESC) AS place,
  category, revenue, share_pct, round(100.0*(revenue-prev_rev)/prev_rev,1) AS change_pct
FROM top3 ORDER BY m,place;

-- ============ Задача 4 ============
-- 4.1
EXPLAIN (ANALYZE, BUFFERS)
SELECT event_type, count(*) FROM events
WHERE created_at >= timestamp '2024-12-10' AND created_at < timestamp '2024-12-11'
GROUP BY event_type;
-- индекс: CREATE INDEX idx_events_created_at ON events (created_at);

-- 4.2
EXPLAIN (ANALYZE, BUFFERS)
SELECT event_id, event_type, product_id, created_at FROM events
WHERE customer_id = 777 ORDER BY created_at DESC LIMIT 20;
-- индекс: CREATE INDEX idx_events_cust_created ON events (customer_id, created_at DESC);

-- 4.3
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM customers WHERE lower(email) = 'user4242@example.com';
-- индекс: CREATE INDEX idx_customers_email_lower ON customers (lower(email));

-- ============ Задача 5г ============
CREATE TABLE events_part (event_id bigint, customer_id int, event_type text, product_id int, created_at timestamp)
  PARTITION BY RANGE (created_at);
CREATE TABLE events_part_2024_10 PARTITION OF events_part FOR VALUES FROM ('2024-10-01') TO ('2024-11-01');
CREATE TABLE events_part_2024_11 PARTITION OF events_part FOR VALUES FROM ('2024-11-01') TO ('2024-12-01');
CREATE TABLE events_part_2024_12 PARTITION OF events_part FOR VALUES FROM ('2024-12-01') TO ('2025-01-01');
INSERT INTO events_part SELECT * FROM events;
CREATE INDEX idx_ep_cust_created ON events_part (customer_id, created_at DESC);

EXPLAIN (ANALYZE, BUFFERS)
SELECT event_type, count(*) FROM events_part
WHERE created_at >= timestamp '2024-12-25' AND created_at < timestamp '2025-01-01'
GROUP BY event_type;

EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM events_part
WHERE customer_id = 777 AND created_at >= timestamp '2024-11-15' AND created_at < timestamp '2024-12-15'
ORDER BY created_at DESC LIMIT 20;

BEGIN;
EXPLAIN (ANALYZE, BUFFERS) DELETE FROM events_part WHERE created_at < timestamp '2024-11-01';
ROLLBACK;
BEGIN;
ALTER TABLE events_part DETACH PARTITION events_part_2024_10;
DROP TABLE events_part_2024_10;
ROLLBACK;
