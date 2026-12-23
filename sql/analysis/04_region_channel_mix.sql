-- Country and traffic source revenue/margin mix for executive overview (BQ5).
-- Scope: complete months only (is_complete_month = 1, excluding truncated boundary months).

-- BQ5A: Performance by country
SELECT
    u.country,
    SUM(f.is_valid_net_order) AS net_orders,
    ROUND(SUM(f.net_revenue), 2) AS net_revenue,
    ROUND(
        100.0 * SUM(f.net_revenue) / NULLIF(SUM(SUM(f.net_revenue)) OVER (), 0),
        2
    ) AS revenue_share_pct,
    ROUND(100.0 * SUM(f.gross_profit) / NULLIF(SUM(f.net_revenue), 0), 2) AS gross_margin_pct,
    ROUND(SUM(f.net_revenue) / NULLIF(SUM(f.is_valid_net_order), 0), 2) AS aov
FROM thelook.v_fact_orders AS f
LEFT JOIN thelook.v_dim_users AS u
    ON f.user_id = u.user_id
WHERE f.is_complete_month = 1
GROUP BY u.country
ORDER BY net_revenue DESC;


-- BQ5B: Performance by traffic source
SELECT
    u.traffic_source,
    SUM(f.is_valid_net_order) AS net_orders,
    ROUND(SUM(f.net_revenue), 2) AS net_revenue,
    ROUND(
        100.0 * SUM(f.net_revenue) / NULLIF(SUM(SUM(f.net_revenue)) OVER (), 0),
        2
    ) AS revenue_share_pct,
    ROUND(100.0 * SUM(f.gross_profit) / NULLIF(SUM(f.net_revenue), 0), 2) AS gross_margin_pct,
    ROUND(SUM(f.net_revenue) / NULLIF(SUM(f.is_valid_net_order), 0), 2) AS aov
FROM thelook.v_fact_orders AS f
LEFT JOIN thelook.v_dim_users AS u
    ON f.user_id = u.user_id
WHERE f.is_complete_month = 1
GROUP BY u.traffic_source
ORDER BY net_revenue DESC;
