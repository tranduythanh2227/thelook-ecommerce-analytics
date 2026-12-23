-- Multi-level Market Basket Analysis and Simpson's Paradox diagnostic (BQ4).
-- Scope: valid net items within complete months only (is_complete_month = 1, is_valid_net_item = 1).

-- BQ4A: SKU-level MBA diagnostic (sparse SKU catalog motivates category rollup in BQ4B)
WITH cte_valid_order_products AS (
    SELECT DISTINCT
        order_id,
        product_id
    FROM thelook.v_fact_order_items
    WHERE is_complete_month = 1
      AND is_valid_net_item = 1
),
cte_multi_sku_orders AS (
    SELECT order_id
    FROM cte_valid_order_products
    GROUP BY order_id
    HAVING COUNT(product_id) >= 2
),
cte_filtered_op AS (
    SELECT
        v.order_id,
        v.product_id
    FROM cte_valid_order_products AS v
    INNER JOIN cte_multi_sku_orders AS m
        ON v.order_id = m.order_id
),
cte_total_orders AS (
    SELECT COUNT(DISTINCT order_id) AS total_orders
    FROM cte_valid_order_products
),
cte_sku_orders AS (
    SELECT
        product_id,
        COUNT(DISTINCT order_id) AS sku_order_count
    FROM cte_valid_order_products
    GROUP BY product_id
),
cte_sku_pairs AS (
    SELECT
        a.product_id AS product_a_id,
        b.product_id AS product_b_id,
        COUNT(DISTINCT a.order_id) AS pair_order_count
    FROM cte_filtered_op AS a
    INNER JOIN cte_filtered_op AS b
        ON a.order_id = b.order_id
       AND a.product_id < b.product_id -- Avoid reverse-duplicate pairs (A-B vs B-A)
    GROUP BY a.product_id, b.product_id
    HAVING COUNT(DISTINCT a.order_id) >= 2 -- Diagnostic threshold for sparse SKU pairs
)
SELECT
    sp.product_a_id,
    pa.product_name AS product_a_name,
    pa.category AS category_a,
    sp.product_b_id,
    pb.product_name AS product_b_name,
    pb.category AS category_b,
    sp.pair_order_count,
    ROUND(sp.pair_order_count::NUMERIC / NULLIF(t.total_orders, 0), 6) AS support_pct,
    ROUND(sp.pair_order_count::NUMERIC / NULLIF(sa.sku_order_count, 0), 4) AS confidence_a_to_b_pct,
    ROUND(
        (sp.pair_order_count::NUMERIC * t.total_orders)
        / NULLIF(sa.sku_order_count * sb.sku_order_count, 0),
        2
    ) AS lift
FROM cte_sku_pairs AS sp
CROSS JOIN cte_total_orders AS t
LEFT JOIN cte_sku_orders AS sa
    ON sp.product_a_id = sa.product_id
LEFT JOIN cte_sku_orders AS sb
    ON sp.product_b_id = sb.product_id
LEFT JOIN thelook.v_dim_products AS pa
    ON sp.product_a_id = pa.product_id
LEFT JOIN thelook.v_dim_products AS pb
    ON sp.product_b_id = pb.product_id
ORDER BY sp.pair_order_count DESC, lift DESC
LIMIT 15;


-- BQ4B: Category-level MBA affinity (overall, top 25 pairs)
-- Support and confidence remain in decimal scale to align directly with Power BI 0.00% format.
WITH cte_valid_order_categories AS (
    SELECT DISTINCT
        f.order_id,
        p.category
    FROM thelook.v_fact_order_items AS f
    LEFT JOIN thelook.v_dim_products AS p
        ON f.product_id = p.product_id
    WHERE f.is_complete_month = 1
      AND f.is_valid_net_item = 1
),
cte_multi_cat_orders AS (
    SELECT order_id
    FROM cte_valid_order_categories
    GROUP BY order_id
    HAVING COUNT(category) >= 2
),
cte_filtered_oc AS (
    SELECT
        v.order_id,
        v.category
    FROM cte_valid_order_categories AS v
    INNER JOIN cte_multi_cat_orders AS m
        ON v.order_id = m.order_id
),
cte_total_orders AS (
    SELECT COUNT(DISTINCT order_id) AS total_orders
    FROM cte_valid_order_categories
),
cte_cat_orders AS (
    SELECT
        category,
        COUNT(DISTINCT order_id) AS cat_order_count
    FROM cte_valid_order_categories
    GROUP BY category
),
cte_cat_pairs AS (
    SELECT
        a.category AS category_a,
        b.category AS category_b,
        COUNT(DISTINCT a.order_id) AS pair_order_count
    FROM cte_filtered_oc AS a
    INNER JOIN cte_filtered_oc AS b
        ON a.order_id = b.order_id
       AND a.category < b.category -- Avoid reverse-duplicate pairs (A-B vs B-A)
    GROUP BY a.category, b.category
    HAVING COUNT(DISTINCT a.order_id) >= 100 -- Filter low-volume pair noise
)
SELECT
    cp.category_a,
    cp.category_b,
    cp.pair_order_count,
    ROUND(cp.pair_order_count::NUMERIC / NULLIF(t.total_orders, 0), 5) AS support_pct,
    ROUND(cp.pair_order_count::NUMERIC / NULLIF(ca.cat_order_count, 0), 4) AS confidence_a_to_b_pct,
    ROUND(cp.pair_order_count::NUMERIC / NULLIF(cb.cat_order_count, 0), 4) AS confidence_b_to_a_pct,
    ROUND(
        (cp.pair_order_count::NUMERIC * t.total_orders)
        / NULLIF(ca.cat_order_count * cb.cat_order_count, 0),
        3
    ) AS lift
FROM cte_cat_pairs AS cp
CROSS JOIN cte_total_orders AS t
LEFT JOIN cte_cat_orders AS ca
    ON cp.category_a = ca.category
LEFT JOIN cte_cat_orders AS cb
    ON cp.category_b = cb.category
WHERE (cp.pair_order_count::NUMERIC * t.total_orders)
      / NULLIF(ca.cat_order_count * cb.cat_order_count, 0) > 1.0
ORDER BY lift DESC, cp.pair_order_count DESC
LIMIT 25;


-- BQ4C: Department-stratified MBA (Simpson's Paradox check across Women vs Men)
-- Controls for department confounding by comparing overall lift against within-department lift.
WITH cte_order_dept_cat AS (
    SELECT DISTINCT
        p.department,
        f.order_id,
        p.category
    FROM thelook.v_fact_order_items AS f
    LEFT JOIN thelook.v_dim_products AS p
        ON f.product_id = p.product_id
    WHERE f.is_complete_month = 1
      AND f.is_valid_net_item = 1
),
cte_all_total AS (
    SELECT COUNT(DISTINCT order_id) AS total_orders
    FROM cte_order_dept_cat
),
cte_all_cat_cnt AS (
    SELECT
        category,
        COUNT(DISTINCT order_id) AS cat_order_count
    FROM cte_order_dept_cat
    GROUP BY category
),
cte_all_pairs AS (
    SELECT
        a.category AS category_a,
        b.category AS category_b,
        COUNT(DISTINCT a.order_id) AS overall_pair_orders
    FROM cte_order_dept_cat AS a
    INNER JOIN cte_order_dept_cat AS b
        ON a.order_id = b.order_id
       AND a.category < b.category
    GROUP BY a.category, b.category
    HAVING COUNT(DISTINCT a.order_id) >= 100
),
cte_overall_metrics AS (
    SELECT
        ap.category_a,
        ap.category_b,
        ap.overall_pair_orders,
        (ap.overall_pair_orders::NUMERIC * t.total_orders)
            / NULLIF(ca.cat_order_count * cb.cat_order_count, 0) AS overall_lift
    FROM cte_all_pairs AS ap
    CROSS JOIN cte_all_total AS t
    LEFT JOIN cte_all_cat_cnt AS ca
        ON ap.category_a = ca.category
    LEFT JOIN cte_all_cat_cnt AS cb
        ON ap.category_b = cb.category
),
cte_dept_total AS (
    SELECT
        department,
        COUNT(DISTINCT order_id) AS dept_total_orders
    FROM cte_order_dept_cat
    GROUP BY department
),
cte_dept_cat_cnt AS (
    SELECT
        department,
        category,
        COUNT(DISTINCT order_id) AS dept_cat_orders
    FROM cte_order_dept_cat
    GROUP BY department, category
),
cte_dept_pairs AS (
    SELECT
        a.department,
        a.category AS category_a,
        b.category AS category_b,
        COUNT(DISTINCT a.order_id) AS dept_pair_orders
    FROM cte_order_dept_cat AS a
    INNER JOIN cte_order_dept_cat AS b
        ON a.department = b.department
       AND a.order_id = b.order_id
       AND a.category < b.category
    GROUP BY a.department, a.category, b.category
    HAVING COUNT(DISTINCT a.order_id) >= 100
)
SELECT
    dp.department,
    dp.category_a,
    dp.category_b,
    dp.dept_pair_orders AS pair_order_count,
    ROUND(dp.dept_pair_orders::NUMERIC / NULLIF(dt.dept_total_orders, 0), 5) AS dept_support,
    ROUND(dp.dept_pair_orders::NUMERIC / NULLIF(dca.dept_cat_orders, 0), 4) AS dept_conf_a_to_b,
    ROUND(dp.dept_pair_orders::NUMERIC / NULLIF(dcb.dept_cat_orders, 0), 4) AS dept_conf_b_to_a,
    ROUND(om.overall_lift, 3) AS overall_lift,
    ROUND(
        (dp.dept_pair_orders::NUMERIC * dt.dept_total_orders)
        / NULLIF(dca.dept_cat_orders * dcb.dept_cat_orders, 0),
        3
    ) AS within_dept_lift,
    ROUND(
        (
            (dp.dept_pair_orders::NUMERIC * dt.dept_total_orders)
            / NULLIF(dca.dept_cat_orders * dcb.dept_cat_orders, 0)
        ) - om.overall_lift,
        3
    ) AS lift_delta_simpsons_bias
FROM cte_dept_pairs AS dp
INNER JOIN cte_dept_total AS dt
    ON dp.department = dt.department
INNER JOIN cte_dept_cat_cnt AS dca
    ON dp.department = dca.department
   AND dp.category_a = dca.category
INNER JOIN cte_dept_cat_cnt AS dcb
    ON dp.department = dcb.department
   AND dp.category_b = dcb.category
INNER JOIN cte_overall_metrics AS om
    ON dp.category_a = om.category_a
   AND dp.category_b = om.category_b
WHERE om.overall_lift > 1.0
ORDER BY om.overall_lift DESC, dp.dept_pair_orders DESC
LIMIT 25;
