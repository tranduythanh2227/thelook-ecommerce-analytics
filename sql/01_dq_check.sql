-- Data quality checks on core thelook tables prior to building fact/dimension views.
-- Covers date coverage, PK uniqueness, NULLs, price/cost anomalies, timestamps, and RI.

-- 1.1 Row counts and timestamp coverage across core tables
SELECT
    'users' AS table_name,
    COUNT(*) AS total_rows,
    MIN(created_at) AS min_created_at,
    MAX(created_at) AS max_created_at
FROM thelook.users
UNION ALL
SELECT
    'products',
    COUNT(*),
    NULL::TIMESTAMPTZ,
    NULL::TIMESTAMPTZ
FROM thelook.products
UNION ALL
SELECT
    'orders',
    COUNT(*),
    MIN(created_at),
    MAX(created_at)
FROM thelook.orders
UNION ALL
SELECT
    'order_items',
    COUNT(*),
    MIN(created_at),
    MAX(created_at)
FROM thelook.order_items;

-- 1.2 Monthly order coverage to identify truncated boundary months
SELECT
    DATE_TRUNC('month', created_at AT TIME ZONE 'UTC')::DATE AS order_month,
    COUNT(order_id) AS total_orders,
    MIN((created_at AT TIME ZONE 'UTC')::DATE) AS first_order_date,
    MAX((created_at AT TIME ZONE 'UTC')::DATE) AS last_order_date
FROM thelook.orders
GROUP BY 1
ORDER BY 1;

-- 1.3 Status distribution across orders and order_items
SELECT
    'orders' AS source_table,
    status,
    COUNT(*) AS record_count,
    ROUND(100.0 * COUNT(*)::NUMERIC / NULLIF(SUM(COUNT(*)) OVER (), 0), 2) AS share_pct
FROM thelook.orders
GROUP BY status
UNION ALL
SELECT
    'order_items' AS source_table,
    status,
    COUNT(*) AS record_count,
    ROUND(100.0 * COUNT(*)::NUMERIC / NULLIF(SUM(COUNT(*)) OVER (), 0), 2) AS share_pct
FROM thelook.order_items
GROUP BY status
ORDER BY source_table, record_count DESC;


-- 2. Primary key uniqueness check (expected: duplicate_count = 0)
SELECT
    'orders.order_id' AS pk_column,
    COUNT(*) AS total_rows,
    COUNT(DISTINCT order_id) AS distinct_keys,
    COUNT(*) - COUNT(DISTINCT order_id) AS duplicate_count
FROM thelook.orders
UNION ALL
SELECT
    'order_items.id',
    COUNT(*),
    COUNT(DISTINCT id),
    COUNT(*) - COUNT(DISTINCT id)
FROM thelook.order_items
UNION ALL
SELECT
    'products.id',
    COUNT(*),
    COUNT(DISTINCT id),
    COUNT(*) - COUNT(DISTINCT id)
FROM thelook.products
UNION ALL
SELECT
    'users.id',
    COUNT(*),
    COUNT(DISTINCT id),
    COUNT(*) - COUNT(DISTINCT id)
FROM thelook.users;


-- 3.1 NULL check: orders
SELECT
    COUNT(*) FILTER (WHERE order_id IS NULL) AS null_order_id,
    COUNT(*) FILTER (WHERE user_id IS NULL) AS null_user_id,
    COUNT(*) FILTER (WHERE status IS NULL) AS null_status,
    COUNT(*) FILTER (WHERE created_at IS NULL) AS null_created_at,
    COUNT(*) FILTER (WHERE num_of_item IS NULL) AS null_num_of_item
FROM thelook.orders;

-- 3.2 NULL check: order_items
SELECT
    COUNT(*) FILTER (WHERE id IS NULL) AS null_id,
    COUNT(*) FILTER (WHERE order_id IS NULL) AS null_order_id,
    COUNT(*) FILTER (WHERE user_id IS NULL) AS null_user_id,
    COUNT(*) FILTER (WHERE product_id IS NULL) AS null_product_id,
    COUNT(*) FILTER (WHERE status IS NULL) AS null_status,
    COUNT(*) FILTER (WHERE created_at IS NULL) AS null_created_at,
    COUNT(*) FILTER (WHERE sale_price IS NULL) AS null_sale_price
FROM thelook.order_items;

-- 3.3 NULL check: products
SELECT
    COUNT(*) FILTER (WHERE id IS NULL) AS null_id,
    COUNT(*) FILTER (WHERE cost IS NULL) AS null_cost,
    COUNT(*) FILTER (WHERE retail_price IS NULL) AS null_retail_price,
    COUNT(*) FILTER (WHERE category IS NULL) AS null_category,
    COUNT(*) FILTER (WHERE name IS NULL) AS null_name,
    COUNT(*) FILTER (WHERE brand IS NULL) AS null_brand,
    COUNT(*) FILTER (WHERE department IS NULL) AS null_department
FROM thelook.products;

-- 3.4 NULL check: users
SELECT
    COUNT(*) FILTER (WHERE id IS NULL) AS null_id,
    COUNT(*) FILTER (WHERE gender IS NULL) AS null_gender,
    COUNT(*) FILTER (WHERE age IS NULL) AS null_age,
    COUNT(*) FILTER (WHERE country IS NULL) AS null_country,
    COUNT(*) FILTER (WHERE state IS NULL) AS null_state,
    COUNT(*) FILTER (WHERE city IS NULL) AS null_city,
    COUNT(*) FILTER (WHERE traffic_source IS NULL) AS null_traffic_source
FROM thelook.users;


-- 4. Price and cost anomaly check
SELECT
    COUNT(*) AS total_items,
    COUNT(*) FILTER (WHERE oi.sale_price <= 0) AS sale_price_le_zero,
    COUNT(*) FILTER (WHERE p.cost <= 0) AS cost_le_zero,
    COUNT(*) FILTER (WHERE p.retail_price <= 0) AS retail_price_le_zero,
    COUNT(*) FILTER (WHERE p.cost > oi.sale_price) AS cost_gt_sale_price,
    COUNT(*) FILTER (WHERE ABS(p.retail_price - oi.sale_price) > 0.01) AS price_diff_gt_1cent,
    COUNT(*) FILTER (WHERE p.retail_price > oi.sale_price + 0.01) AS implied_discount_items,
    ROUND(MIN(oi.sale_price), 2) AS min_sale_price,
    ROUND(MAX(oi.sale_price), 2) AS max_sale_price,
    ROUND(MIN(p.cost), 2) AS min_cost,
    ROUND(MAX(p.cost), 2) AS max_cost
FROM thelook.order_items AS oi
LEFT JOIN thelook.products AS p
    ON oi.product_id = p.id;


-- 5.1 Timestamp sequence and status consistency check (orders vs order_items)
-- Flags order_items.created_at > shipped_at anomalies, motivating orders.created_at in fact views
SELECT
    'orders' AS table_name,
    COUNT(*) FILTER (WHERE shipped_at IS NOT NULL AND created_at > shipped_at) AS created_gt_shipped,
    COUNT(*) FILTER (WHERE delivered_at IS NOT NULL AND shipped_at IS NOT NULL AND shipped_at > delivered_at) AS shipped_gt_delivered,
    COUNT(*) FILTER (WHERE returned_at IS NOT NULL AND delivered_at IS NOT NULL AND delivered_at > returned_at) AS delivered_gt_returned,
    COUNT(*) FILTER (WHERE status = 'Returned' AND returned_at IS NULL) AS returned_without_ts,
    COUNT(*) FILTER (WHERE status <> 'Returned' AND returned_at IS NOT NULL) AS non_returned_with_ts,
    COUNT(*) FILTER (WHERE status = 'Complete' AND delivered_at IS NULL) AS complete_without_delivered_ts
FROM thelook.orders
UNION ALL
SELECT
    'order_items' AS table_name,
    COUNT(*) FILTER (WHERE shipped_at IS NOT NULL AND created_at > shipped_at),
    COUNT(*) FILTER (WHERE delivered_at IS NOT NULL AND shipped_at IS NOT NULL AND shipped_at > delivered_at),
    COUNT(*) FILTER (WHERE returned_at IS NOT NULL AND delivered_at IS NOT NULL AND delivered_at > returned_at),
    COUNT(*) FILTER (WHERE status = 'Returned' AND returned_at IS NULL),
    COUNT(*) FILTER (WHERE status <> 'Returned' AND returned_at IS NOT NULL),
    COUNT(*) FILTER (WHERE status = 'Complete' AND delivered_at IS NULL)
FROM thelook.order_items;

-- 5.2 Status mismatch between orders and order_items
SELECT
    COUNT(*) AS status_mismatch_items
FROM thelook.order_items AS oi
INNER JOIN thelook.orders AS o
    ON oi.order_id = o.order_id
WHERE oi.status <> o.status;


-- 6.1 Referential integrity check (orphan foreign keys and itemless orders)
SELECT
    'order_items -> orders (orphan order_id)' AS check_name,
    COUNT(*) AS issue_count
FROM thelook.order_items AS oi
LEFT JOIN thelook.orders AS o
    ON oi.order_id = o.order_id
WHERE o.order_id IS NULL
UNION ALL
SELECT
    'order_items -> products (orphan product_id)',
    COUNT(*)
FROM thelook.order_items AS oi
LEFT JOIN thelook.products AS p
    ON oi.product_id = p.id
WHERE p.id IS NULL
UNION ALL
SELECT
    'orders -> users (orphan user_id)',
    COUNT(*)
FROM thelook.orders AS o
LEFT JOIN thelook.users AS u
    ON o.user_id = u.id
WHERE u.id IS NULL
UNION ALL
SELECT
    'orders without any order_items',
    COUNT(*)
FROM thelook.orders AS o
LEFT JOIN (
    SELECT DISTINCT order_id
    FROM thelook.order_items
) AS oi
    ON o.order_id = oi.order_id
WHERE oi.order_id IS NULL;

-- 6.2 Reconcile orders.num_of_item against actual order_items count
WITH cte_actual_items AS (
    SELECT
        order_id,
        COUNT(id) AS actual_item_count
    FROM thelook.order_items
    GROUP BY order_id
)
SELECT
    COUNT(o.order_id) AS total_orders,
    COUNT(*) FILTER (WHERE o.num_of_item = COALESCE(a.actual_item_count, 0)) AS matched_orders,
    COUNT(*) FILTER (WHERE o.num_of_item <> COALESCE(a.actual_item_count, 0)) AS mismatched_orders
FROM thelook.orders AS o
LEFT JOIN cte_actual_items AS a
    ON o.order_id = a.order_id;
