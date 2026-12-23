-- Category and SKU ABC revenue classification with margin and return risk screening (BQ3).
-- Scope: complete months only (is_complete_month = 1, excluding truncated boundary months).

-- BQ3A: Category ABC classification with dynamic return-rate benchmark
WITH cte_category_kpis AS (
    SELECT
        p.category,
        COUNT(DISTINCT CASE WHEN f.is_valid_net_item = 1 THEN f.order_id END) AS net_orders,
        SUM(CASE WHEN f.is_valid_net_item = 1 THEN f.sale_price ELSE 0 END) AS net_revenue,
        SUM(CASE WHEN f.is_valid_net_item = 1 THEN f.cost ELSE 0 END) AS cogs,
        SUM(CASE WHEN f.is_valid_net_item = 1 THEN f.item_gross_profit ELSE 0 END) AS gross_profit,
        SUM(f.is_returned_item) AS returned_items,
        SUM(f.is_shipped_or_completed_item) AS shipped_or_completed_items
    FROM thelook.v_fact_order_items AS f
    LEFT JOIN thelook.v_dim_products AS p
        ON f.product_id = p.product_id
    WHERE f.is_complete_month = 1
    GROUP BY p.category
),
cte_abc AS (
    SELECT
        category,
        net_orders,
        net_revenue,
        cogs,
        gross_profit,
        100.0 * gross_profit / NULLIF(net_revenue, 0) AS gross_margin_pct,
        100.0 * returned_items::NUMERIC / NULLIF(shipped_or_completed_items, 0) AS return_rate_pct,
        100.0 * SUM(returned_items) OVER ()::NUMERIC
            / NULLIF(SUM(shipped_or_completed_items) OVER (), 0) AS overall_return_rate_pct,
        100.0 * net_revenue / NULLIF(SUM(net_revenue) OVER (), 0) AS revenue_share_pct,
        100.0 * SUM(net_revenue) OVER (
            ORDER BY net_revenue DESC, category ASC
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) / NULLIF(SUM(net_revenue) OVER (), 0) AS cumulative_rev_share_pct
    FROM cte_category_kpis
)
SELECT
    category,
    CASE
        WHEN cumulative_rev_share_pct <= 80.0 THEN 'A'
        WHEN cumulative_rev_share_pct <= 95.0 THEN 'B'
        ELSE 'C'
    END AS abc_class,
    net_orders,
    ROUND(net_revenue, 2) AS net_revenue,
    ROUND(revenue_share_pct, 2) AS revenue_share_pct,
    ROUND(cumulative_rev_share_pct, 2) AS cumulative_rev_share_pct,
    ROUND(gross_margin_pct, 2) AS gross_margin_pct,
    ROUND(return_rate_pct, 2) AS return_rate_pct,
    ROUND(overall_return_rate_pct, 2) AS overall_return_rate_benchmark_pct,
    CASE
        WHEN cumulative_rev_share_pct <= 80.0 AND gross_margin_pct < 50.0 AND return_rate_pct > overall_return_rate_pct
            THEN 'Priority: Low Margin & High Return'
        WHEN cumulative_rev_share_pct <= 80.0 AND gross_margin_pct < 50.0
            THEN 'Watch: Group A Low Margin'
        WHEN cumulative_rev_share_pct <= 80.0 AND return_rate_pct > overall_return_rate_pct
            THEN 'Watch: Group A High Return'
        ELSE 'Normal / Star'
    END AS risk_flag
FROM cte_abc
ORDER BY net_revenue DESC, category ASC;


-- BQ3B: SKU-level Group A watchlist (low margin or high return rate)
WITH cte_sku_kpis AS (
    SELECT
        p.product_id,
        p.product_name,
        p.category,
        p.brand,
        SUM(CASE WHEN f.is_valid_net_item = 1 THEN f.sale_price ELSE 0 END) AS net_revenue,
        SUM(CASE WHEN f.is_valid_net_item = 1 THEN f.item_gross_profit ELSE 0 END) AS gross_profit,
        SUM(f.is_returned_item) AS returned_items,
        SUM(f.is_shipped_or_completed_item) AS shipped_or_completed_items
    FROM thelook.v_fact_order_items AS f
    LEFT JOIN thelook.v_dim_products AS p
        ON f.product_id = p.product_id
    WHERE f.is_complete_month = 1
    GROUP BY p.product_id, p.product_name, p.category, p.brand
    HAVING SUM(CASE WHEN f.is_valid_net_item = 1 THEN f.sale_price ELSE 0 END) > 0
),
cte_sku_abc AS (
    SELECT
        *,
        100.0 * gross_profit / NULLIF(net_revenue, 0) AS gross_margin_pct,
        100.0 * returned_items::NUMERIC / NULLIF(shipped_or_completed_items, 0) AS return_rate_pct,
        100.0 * SUM(net_revenue) OVER (
            ORDER BY net_revenue DESC, product_id ASC
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) / NULLIF(SUM(net_revenue) OVER (), 0) AS cumulative_rev_share_pct
    FROM cte_sku_kpis
)
SELECT
    product_id,
    product_name,
    category,
    brand,
    'A' AS abc_class,
    ROUND(net_revenue, 2) AS net_revenue,
    ROUND(gross_margin_pct, 2) AS gross_margin_pct,
    returned_items,
    shipped_or_completed_items,
    ROUND(return_rate_pct, 2) AS return_rate_pct
FROM cte_sku_abc
WHERE cumulative_rev_share_pct <= 80.0
  AND (gross_margin_pct < 45.0 OR (shipped_or_completed_items >= 5 AND return_rate_pct >= 30.0))
ORDER BY net_revenue DESC, product_id ASC
LIMIT 25;
