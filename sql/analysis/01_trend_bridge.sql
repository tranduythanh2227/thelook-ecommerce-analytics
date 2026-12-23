-- Time-series KPI trends, multi-SKU order share, and revenue bridge analysis (BQ1-BQ2).
-- Scope: complete months only (is_complete_month = 1, excluding truncated boundary months).

-- BQ1A: Monthly KPI trend (MoM & YoY growth)
WITH cte_monthly_kpis AS (
    SELECT
        order_month,
        SUM(is_valid_net_order) AS net_orders,
        SUM(gross_revenue) AS gross_revenue,
        SUM(net_revenue) AS net_revenue,
        SUM(cogs) AS cogs,
        SUM(gross_profit) AS gross_profit,
        SUM(gross_profit) / NULLIF(SUM(net_revenue), 0) AS gross_margin_ratio,
        SUM(net_revenue) / NULLIF(SUM(is_valid_net_order), 0) AS aov,
        SUM(returned_item_count)::NUMERIC
            / NULLIF(SUM(shipped_or_completed_item_count), 0) AS return_rate_ratio
    FROM thelook.v_fact_orders
    WHERE is_complete_month = 1
    GROUP BY order_month
)
SELECT
    TO_CHAR(order_month, 'YYYY-MM') AS year_month,
    net_orders,
    ROUND(gross_revenue, 2) AS gross_revenue,
    ROUND(net_revenue, 2) AS net_revenue,
    ROUND(cogs, 2) AS cogs,
    ROUND(gross_profit, 2) AS gross_profit,
    ROUND(100.0 * gross_margin_ratio, 2) AS gross_margin_pct,
    ROUND(aov, 2) AS aov,
    ROUND(100.0 * return_rate_ratio, 2) AS return_rate_pct,
    ROUND(
        100.0 * (net_revenue - LAG(net_revenue, 1) OVER (ORDER BY order_month))
        / NULLIF(LAG(net_revenue, 1) OVER (ORDER BY order_month), 0),
        2
    ) AS mom_net_rev_growth_pct,
    ROUND(
        100.0 * (net_revenue - LAG(net_revenue, 12) OVER (ORDER BY order_month))
        / NULLIF(LAG(net_revenue, 12) OVER (ORDER BY order_month), 0),
        2
    ) AS yoy_net_rev_growth_pct
FROM cte_monthly_kpis
ORDER BY order_month;


-- BQ1B: Yearly KPI summary
SELECT
    EXTRACT(YEAR FROM order_date)::INT AS order_year,
    COUNT(DISTINCT order_month) AS complete_months_included,
    SUM(is_valid_net_order) AS net_orders,
    ROUND(SUM(gross_revenue), 2) AS gross_revenue,
    ROUND(SUM(net_revenue), 2) AS net_revenue,
    ROUND(SUM(cogs), 2) AS cogs,
    ROUND(SUM(gross_profit), 2) AS gross_profit,
    ROUND(100.0 * SUM(gross_profit) / NULLIF(SUM(net_revenue), 0), 2) AS gross_margin_pct,
    ROUND(SUM(net_revenue) / NULLIF(SUM(is_valid_net_order), 0), 2) AS aov,
    ROUND(
        100.0 * SUM(returned_item_count)::NUMERIC
        / NULLIF(SUM(shipped_or_completed_item_count), 0),
        2
    ) AS return_rate_pct
FROM thelook.v_fact_orders
WHERE is_complete_month = 1
GROUP BY 1
ORDER BY 1;


-- BQ1C: Quarterly KPI trend (QoQ growth)
WITH cte_quarterly_kpis AS (
    SELECT
        DATE_TRUNC('quarter', order_date)::DATE AS quarter_start_date,
        EXTRACT(YEAR FROM order_date)::INT || '-Q' || EXTRACT(QUARTER FROM order_date)::INT AS year_quarter,
        COUNT(DISTINCT order_month) AS complete_months_included,
        SUM(is_valid_net_order) AS net_orders,
        SUM(net_revenue) AS net_revenue,
        SUM(gross_profit) AS gross_profit,
        SUM(gross_profit) / NULLIF(SUM(net_revenue), 0) AS gross_margin_ratio,
        SUM(net_revenue) / NULLIF(SUM(is_valid_net_order), 0) AS aov,
        SUM(returned_item_count)::NUMERIC
            / NULLIF(SUM(shipped_or_completed_item_count), 0) AS return_rate_ratio
    FROM thelook.v_fact_orders
    WHERE is_complete_month = 1
    GROUP BY 1, 2
)
SELECT
    year_quarter,
    complete_months_included,
    CASE WHEN complete_months_included = 3 THEN 1 ELSE 0 END AS is_full_quarter,
    net_orders,
    ROUND(net_revenue, 2) AS net_revenue,
    ROUND(gross_profit, 2) AS gross_profit,
    ROUND(100.0 * gross_margin_ratio, 2) AS gross_margin_pct,
    ROUND(aov, 2) AS aov,
    ROUND(100.0 * return_rate_ratio, 2) AS return_rate_pct,
    ROUND(
        100.0 * (net_revenue - LAG(net_revenue, 1) OVER (ORDER BY quarter_start_date))
        / NULLIF(LAG(net_revenue, 1) OVER (ORDER BY quarter_start_date), 0),
        2
    ) AS qoq_net_rev_growth_pct
FROM cte_quarterly_kpis
ORDER BY quarter_start_date;


-- BQ1D: Multi-SKU vs single-SKU order share
WITH cte_order_sku_cnt AS (
    SELECT
        order_id,
        COUNT(DISTINCT product_id) AS distinct_sku_count
    FROM thelook.v_fact_order_items
    WHERE is_complete_month = 1
      AND is_valid_net_item = 1
    GROUP BY order_id
)
SELECT
    COUNT(*) AS total_valid_net_orders,
    COUNT(*) FILTER (WHERE distinct_sku_count >= 2) AS multi_sku_orders,
    COUNT(*) FILTER (WHERE distinct_sku_count = 1) AS single_sku_orders,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE distinct_sku_count >= 2)::NUMERIC
        / NULLIF(COUNT(*), 0),
        2
    ) AS multi_sku_order_share_pct,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE distinct_sku_count = 1)::NUMERIC
        / NULLIF(COUNT(*), 0),
        2
    ) AS single_sku_order_share_pct
FROM cte_order_sku_cnt;


-- BQ2A: Monthly revenue bridge (Order Volume Effect vs AOV Effect)
WITH cte_monthly AS (
    SELECT
        order_month,
        SUM(is_valid_net_order) AS orders,
        SUM(net_revenue) AS net_revenue,
        SUM(net_revenue) / NULLIF(SUM(is_valid_net_order), 0) AS aov
    FROM thelook.v_fact_orders
    WHERE is_complete_month = 1
    GROUP BY order_month
),
cte_lag AS (
    SELECT
        order_month,
        orders,
        net_revenue,
        aov,
        LAG(orders) OVER (ORDER BY order_month) AS prev_orders,
        LAG(net_revenue) OVER (ORDER BY order_month) AS prev_net_revenue,
        LAG(aov) OVER (ORDER BY order_month) AS prev_aov
    FROM cte_monthly
),
cte_bridge AS (
    SELECT
        order_month,
        orders,
        prev_orders,
        net_revenue,
        prev_net_revenue,
        aov,
        prev_aov,
        (net_revenue - prev_net_revenue) AS net_revenue_change,
        (orders - prev_orders) * prev_aov AS order_volume_effect,
        orders * (aov - prev_aov) AS aov_effect
    FROM cte_lag
    WHERE prev_orders IS NOT NULL
)
SELECT
    TO_CHAR(order_month, 'YYYY-MM') AS year_month,
    prev_orders,
    orders AS curr_orders,
    ROUND(prev_net_revenue, 2) AS prev_net_revenue,
    ROUND(net_revenue, 2) AS curr_net_revenue,
    ROUND(net_revenue_change, 2) AS net_revenue_change,
    ROUND(order_volume_effect, 2) AS order_volume_effect,
    ROUND(aov_effect, 2) AS aov_effect,
    ROUND(100.0 * order_volume_effect / NULLIF(net_revenue_change, 0), 2) AS volume_effect_share_pct,
    ROUND(100.0 * aov_effect / NULLIF(net_revenue_change, 0), 2) AS aov_effect_share_pct,
    ROUND(net_revenue_change - (order_volume_effect + aov_effect), 4) AS reconciliation_diff
FROM cte_bridge
ORDER BY order_month;


-- BQ2B: YoY revenue bridge (full-year and YTD comparisons)
WITH cte_period_agg AS (
    SELECT
        'FY 2020 vs FY 2021' AS comparison_name,
        CASE
            WHEN order_date BETWEEN DATE '2020-01-01' AND DATE '2020-12-31' THEN 'PREV'
            WHEN order_date BETWEEN DATE '2021-01-01' AND DATE '2021-12-31' THEN 'CURR'
        END AS period_type,
        SUM(is_valid_net_order) AS orders,
        SUM(net_revenue) AS net_revenue,
        SUM(net_revenue) / NULLIF(SUM(is_valid_net_order), 0) AS aov
    FROM thelook.v_fact_orders
    WHERE is_complete_month = 1
      AND order_date BETWEEN DATE '2020-01-01' AND DATE '2021-12-31'
    GROUP BY 1, 2
    UNION ALL
    SELECT
        'YTD Jan-May 2021 vs 2022' AS comparison_name,
        CASE
            WHEN order_date BETWEEN DATE '2021-01-01' AND DATE '2021-05-31' THEN 'PREV'
            WHEN order_date BETWEEN DATE '2022-01-01' AND DATE '2022-05-31' THEN 'CURR'
        END AS period_type,
        SUM(is_valid_net_order) AS orders,
        SUM(net_revenue) AS net_revenue,
        SUM(net_revenue) / NULLIF(SUM(is_valid_net_order), 0) AS aov
    FROM thelook.v_fact_orders
    WHERE is_complete_month = 1
      AND (
          (order_date BETWEEN DATE '2021-01-01' AND DATE '2021-05-31')
          OR (order_date BETWEEN DATE '2022-01-01' AND DATE '2022-05-31')
      )
    GROUP BY 1, 2
),
cte_pivoted AS (
    SELECT
        comparison_name,
        MAX(CASE WHEN period_type = 'PREV' THEN orders END) AS prev_orders,
        MAX(CASE WHEN period_type = 'CURR' THEN orders END) AS curr_orders,
        MAX(CASE WHEN period_type = 'PREV' THEN net_revenue END) AS prev_net_revenue,
        MAX(CASE WHEN period_type = 'CURR' THEN net_revenue END) AS curr_net_revenue,
        MAX(CASE WHEN period_type = 'PREV' THEN aov END) AS prev_aov,
        MAX(CASE WHEN period_type = 'CURR' THEN aov END) AS curr_aov
    FROM cte_period_agg
    GROUP BY comparison_name
),
cte_bridge AS (
    SELECT
        comparison_name,
        prev_orders,
        curr_orders,
        prev_net_revenue,
        curr_net_revenue,
        (curr_net_revenue - prev_net_revenue) AS net_revenue_change,
        (curr_orders - prev_orders) * prev_aov AS order_volume_effect,
        curr_orders * (curr_aov - prev_aov) AS aov_effect
    FROM cte_pivoted
)
SELECT
    comparison_name,
    prev_orders,
    curr_orders,
    ROUND(prev_net_revenue, 2) AS prev_net_revenue,
    ROUND(curr_net_revenue, 2) AS curr_net_revenue,
    ROUND(net_revenue_change, 2) AS net_revenue_change,
    ROUND(100.0 * net_revenue_change / NULLIF(prev_net_revenue, 0), 2) AS yoy_growth_pct,
    ROUND(order_volume_effect, 2) AS order_volume_effect,
    ROUND(aov_effect, 2) AS aov_effect,
    ROUND(100.0 * order_volume_effect / NULLIF(net_revenue_change, 0), 2) AS volume_contribution_pct,
    ROUND(100.0 * aov_effect / NULLIF(net_revenue_change, 0), 2) AS aov_contribution_pct,
    ROUND(net_revenue_change - (order_volume_effect + aov_effect), 4) AS reconciliation_diff
FROM cte_bridge;
