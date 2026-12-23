-- Star schema fact and dimension views for analytics and Power BI.
-- Includes v_fact_orders, v_fact_order_items, v_dim_products, v_dim_users, v_dim_date, and reconciliation.

-- Fact view: v_fact_orders (Grain: 1 row / order_id)
-- Pre-aggregates order_items to order_id before joining orders to prevent fan-out double counting.
CREATE OR REPLACE VIEW thelook.v_fact_orders AS
WITH cte_complete_scope AS (
    -- Exclude truncated boundary months (partial first/last months)
    SELECT
        DATE '2019-02-01' AS complete_start_date,
        DATE '2022-05-31' AS complete_end_date
),
cte_order_items_agg AS (
    SELECT
        oi.order_id,
        COUNT(oi.id) AS actual_item_count,
        COUNT(oi.id) FILTER (WHERE oi.status NOT IN ('Cancelled', 'Returned')) AS net_item_count,
        SUM(
            CASE
                WHEN oi.status <> 'Cancelled' THEN oi.sale_price
                ELSE 0
            END
        ) AS gross_revenue,
        SUM(
            CASE
                WHEN oi.status NOT IN ('Cancelled', 'Returned') THEN oi.sale_price
                ELSE 0
            END
        ) AS net_revenue,
        SUM(
            CASE
                WHEN oi.status NOT IN ('Cancelled', 'Returned') THEN p.cost
                ELSE 0
            END
        ) AS cogs,
        SUM(
            CASE
                WHEN oi.status NOT IN ('Cancelled', 'Returned') THEN oi.sale_price - p.cost
                ELSE 0
            END
        ) AS gross_profit,
        COUNT(oi.id) FILTER (WHERE oi.status = 'Returned') AS returned_item_count,
        COUNT(oi.id) FILTER (WHERE oi.status IN ('Shipped', 'Complete', 'Returned')) AS shipped_or_completed_item_count
    FROM thelook.order_items AS oi
    LEFT JOIN thelook.products AS p
        ON oi.product_id = p.id
    GROUP BY oi.order_id
)
SELECT
    o.order_id,
    o.user_id,
    (o.created_at AT TIME ZONE 'UTC')::DATE AS order_date,
    DATE_TRUNC('month', o.created_at AT TIME ZONE 'UTC')::DATE AS order_month,
    o.created_at,
    o.shipped_at,
    o.delivered_at,
    o.returned_at,
    o.status AS order_status,
    o.num_of_item,
    CASE WHEN o.status <> 'Cancelled' THEN 1 ELSE 0 END AS is_valid_gross_order,
    -- Derived from net_item_count > 0 to safely handle partial-return orders
    CASE WHEN COALESCE(agg.net_item_count, 0) > 0 THEN 1 ELSE 0 END AS is_valid_net_order,
    CASE WHEN o.status = 'Returned' THEN 1 ELSE 0 END AS is_returned_order,
    CASE
        WHEN (o.created_at AT TIME ZONE 'UTC')::DATE BETWEEN s.complete_start_date AND s.complete_end_date THEN 1
        ELSE 0
    END AS is_complete_month,
    COALESCE(agg.actual_item_count, 0) AS actual_item_count,
    COALESCE(agg.net_item_count, 0) AS net_item_count,
    COALESCE(agg.gross_revenue, 0) AS gross_revenue,
    COALESCE(agg.net_revenue, 0) AS net_revenue,
    COALESCE(agg.cogs, 0) AS cogs,
    COALESCE(agg.gross_profit, 0) AS gross_profit,
    COALESCE(agg.returned_item_count, 0) AS returned_item_count,
    COALESCE(agg.shipped_or_completed_item_count, 0) AS shipped_or_completed_item_count
FROM thelook.orders AS o
CROSS JOIN cte_complete_scope AS s
LEFT JOIN cte_order_items_agg AS agg
    ON o.order_id = agg.order_id;


-- Fact view: v_fact_order_items (Grain: 1 row / order_item_id)
CREATE OR REPLACE VIEW thelook.v_fact_order_items AS
WITH cte_complete_scope AS (
    -- Exclude truncated boundary months (partial first/last months)
    SELECT
        DATE '2019-02-01' AS complete_start_date,
        DATE '2022-05-31' AS complete_end_date
)
SELECT
    oi.id AS order_item_id,
    oi.order_id,
    oi.user_id,
    oi.product_id,
    -- Use orders.created_at due to timestamp anomalies in order_items.created_at
    (o.created_at AT TIME ZONE 'UTC')::DATE AS order_date,
    DATE_TRUNC('month', o.created_at AT TIME ZONE 'UTC')::DATE AS order_month,
    oi.status AS item_status,
    o.status AS order_status,
    oi.sale_price,
    p.cost,
    p.retail_price,
    (oi.sale_price - p.cost) AS item_gross_profit,
    -- Analytical assumption: raw dataset has no dedicated discount column
    CASE
        WHEN p.retail_price > oi.sale_price THEN p.retail_price - oi.sale_price
        ELSE 0
    END AS implied_discount,
    CASE WHEN oi.status <> 'Cancelled' THEN 1 ELSE 0 END AS is_valid_gross_item,
    CASE WHEN oi.status NOT IN ('Cancelled', 'Returned') THEN 1 ELSE 0 END AS is_valid_net_item,
    CASE WHEN oi.status = 'Returned' THEN 1 ELSE 0 END AS is_returned_item,
    CASE WHEN oi.status IN ('Shipped', 'Complete', 'Returned') THEN 1 ELSE 0 END AS is_shipped_or_completed_item,
    CASE
        WHEN (o.created_at AT TIME ZONE 'UTC')::DATE BETWEEN s.complete_start_date AND s.complete_end_date THEN 1
        ELSE 0
    END AS is_complete_month
FROM thelook.order_items AS oi
CROSS JOIN cte_complete_scope AS s
LEFT JOIN thelook.products AS p
    ON oi.product_id = p.id
LEFT JOIN thelook.orders AS o
    ON oi.order_id = o.order_id;


-- Dimension view: v_dim_products (Grain: 1 row / product_id; NULL-safe for Power BI)
CREATE OR REPLACE VIEW thelook.v_dim_products AS
SELECT
    id AS product_id,
    COALESCE(name, 'Unknown Product') AS product_name,
    COALESCE(brand, 'Unknown Brand') AS brand,
    category,
    department,
    sku,
    cost,
    retail_price
FROM thelook.products;

-- Dimension view: v_dim_users (Grain: 1 row / user_id)
CREATE OR REPLACE VIEW thelook.v_dim_users AS
SELECT
    id AS user_id,
    gender,
    age,
    CASE
        WHEN age < 20 THEN 'Under 20'
        WHEN age BETWEEN 20 AND 29 THEN '20-29'
        WHEN age BETWEEN 30 AND 39 THEN '30-39'
        WHEN age BETWEEN 40 AND 49 THEN '40-49'
        WHEN age BETWEEN 50 AND 59 THEN '50-59'
        ELSE '60+'
    END AS age_group,
    country,
    state,
    city,
    traffic_source,
    (created_at AT TIME ZONE 'UTC')::DATE AS signup_date
FROM thelook.users;

-- Dimension view: v_dim_date (Grain: 1 row / calendar_date; full calendar years for DAX time intelligence)
CREATE OR REPLACE VIEW thelook.v_dim_date AS
WITH cte_bounds AS (
    SELECT
        DATE_TRUNC('year', MIN((created_at AT TIME ZONE 'UTC')::DATE))::DATE AS min_date,
        (DATE_TRUNC('year', MAX((created_at AT TIME ZONE 'UTC')::DATE)) + INTERVAL '1 year - 1 day')::DATE AS max_date
    FROM thelook.orders
),
cte_complete_scope AS (
    -- Exclude truncated boundary months (partial first/last months)
    SELECT
        DATE '2019-02-01' AS complete_start_date,
        DATE '2022-05-31' AS complete_end_date
)
SELECT
    d::DATE AS date_key,
    EXTRACT(YEAR FROM d)::INT AS year_num,
    EXTRACT(QUARTER FROM d)::INT AS quarter_num,
    'Q' || EXTRACT(QUARTER FROM d)::INT || ' ' || EXTRACT(YEAR FROM d)::INT AS year_quarter,
    EXTRACT(MONTH FROM d)::INT AS month_num,
    TO_CHAR(d, 'YYYY-MM') AS year_month,
    TO_CHAR(d, 'Mon YYYY') AS month_label,
    DATE_TRUNC('month', d)::DATE AS month_start_date,
    CASE
        WHEN d::DATE BETWEEN s.complete_start_date AND s.complete_end_date THEN 1
        ELSE 0
    END AS is_complete_month
FROM cte_bounds AS b
CROSS JOIN cte_complete_scope AS s
CROSS JOIN LATERAL GENERATE_SERIES(b.min_date, b.max_date, INTERVAL '1 day') AS d;


-- Reconciliation check: v_fact_orders vs v_fact_order_items (expected delta = 0)
WITH cte_orders_check AS (
    SELECT
        'v_fact_orders' AS view_name,
        COUNT(*) AS row_count,
        SUM(is_valid_net_order) AS valid_net_orders,
        ROUND(SUM(gross_revenue), 2) AS gross_revenue,
        ROUND(SUM(net_revenue), 2) AS net_revenue,
        ROUND(SUM(cogs), 2) AS cogs,
        ROUND(SUM(gross_profit), 2) AS gross_profit,
        SUM(returned_item_count) AS returned_items,
        SUM(shipped_or_completed_item_count) AS shipped_or_completed_items
    FROM thelook.v_fact_orders
),
cte_items_check AS (
    SELECT
        'v_fact_order_items' AS view_name,
        COUNT(*) AS row_count,
        COUNT(DISTINCT CASE WHEN is_valid_net_item = 1 THEN order_id END) AS valid_net_orders,
        ROUND(SUM(CASE WHEN is_valid_gross_item = 1 THEN sale_price ELSE 0 END), 2) AS gross_revenue,
        ROUND(SUM(CASE WHEN is_valid_net_item = 1 THEN sale_price ELSE 0 END), 2) AS net_revenue,
        ROUND(SUM(CASE WHEN is_valid_net_item = 1 THEN cost ELSE 0 END), 2) AS cogs,
        ROUND(SUM(CASE WHEN is_valid_net_item = 1 THEN item_gross_profit ELSE 0 END), 2) AS gross_profit,
        SUM(is_returned_item) AS returned_items,
        SUM(is_shipped_or_completed_item) AS shipped_or_completed_items
    FROM thelook.v_fact_order_items
)
SELECT * FROM cte_orders_check
UNION ALL
SELECT * FROM cte_items_check;
