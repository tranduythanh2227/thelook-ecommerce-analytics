# Data Quality & Technical Reconciliation Report — TheLook eCommerce

Tài liệu kiểm định kỹ thuật chuyên sâu thực thi qua [sql/01_dq_check.sql](../sql/01_dq_check.sql) và chuẩn hóa tại [sql/02_fact_views.sql](../sql/02_fact_views.sql) trước khi tính KPI, phân tích kinh doanh ([sql/analysis/](../sql/analysis/)) và xây dựng Semantic Model trên Power BI.

- **Tài liệu liên quan:** [Tổng quan dự án (README)](../README.md) • [Từ điển KPI & Grain (kpi_dictionary.md)](kpi_dictionary.md)

---

## 1. Executive DQ Audit Summary

| Hạng mục kiểm định | Trạng thái | Tóm tắt phát hiện chính | Tác động trực tiếp đến mô hình & phân tích |
| :--- | :---: | :--- | :--- |
| **PK Uniqueness & Referential Integrity** | **PASS** | `0` trùng PK, `0` khóa ngoại mồ côi, `0` lệch `orders.num_of_item` vs `COUNT(order_items.id)` | An toàn tuyệt đối cho quan hệ `1-to-Many` trong SQL & Power BI Star Schema |
| **Price, Cost & Status Sync** | **PASS** | `0` dòng `sale_price <= 0`, `cost <= 0`, `cost > sale_price`; `0` dòng lệch `status` giữa `orders` và `order_items` | 100% item có Gross Profit dương; không phát sinh partial return trên tập dữ liệu hiện tại |
| **Period Completeness (Incomplete Months)** | **FLAGGED** | Tháng `2019-01` (30 đơn, từ ngày 12) và `2022-06` (6,862 đơn, hết ngày 08) bị cắt ngang | Gắn cờ `is_complete_month = 1`, chốt chuẩn **40 tháng đầy đủ (`2019-02-01` → `2022-05-31`)** |
| **Timestamp Logic (`order_items`)** | **FLAGGED** | **`36,058` item (`19.93%`)** bị lỗi `order_items.created_at > order_items.shipped_at`; bảng `orders` có `0` lỗi | Loại bỏ `order_items.created_at`, dùng duy nhất **`orders.created_at` (UTC)** làm Date Basis |
| **Product Metadata NULLs** | **FLAGGED** | `2` SKU (`0.01%`) thiếu `name`; `24` SKU (`0.08%`) thiếu `brand` | Chuẩn hóa bằng `COALESCE` thành `'Unknown Product'` / `'Unknown Brand'` trong `v_dim_products` |
| **Discount, Cost Scope & Synthetic Artifacts** | **LIMITATION** | `sale_price = retail_price` trên 100% dòng (`Implied Discount = 0`); `0` đơn hỗn hợp `Women`+`Men`; không có CAC / Reverse Logistics | Ghi nhận giới hạn phạm vi Gross Margin và bổ sung kiểm định **Simpson's Paradox (`BQ4C`)** |

---

## 2. Dataset Profiling & Scope Selection

### 2.1. Quy mô & Phạm vi 4 bảng cốt lõi (`01_dq_check.sql` — Mục 1.1)

| Bảng gốc (`schema: thelook`) | Tổng số dòng | `MIN(created_at)` | `MAX(created_at)` | Grain (1 dòng đại diện) |
| :--- | ---: | :--- | :--- | :--- |
| `thelook.users` | 100,000 | `2019-01-02 00:01:00 UTC` | `2022-06-07 19:18:03 UTC` | 1 dòng / `id` (user) |
| `thelook.products` | 29,120 | *(Không có cột timestamp)* | *(Không có cột timestamp)* | 1 dòng / `id` (SKU) |
| `thelook.orders` | 124,923 | `2019-01-12 12:17:00 UTC` | `2022-06-08 19:18:03 UTC` | 1 dòng / `order_id` |
| `thelook.order_items` | 180,952 | `2019-01-12 08:40:38 UTC` | `2022-06-12 18:18:58 UTC` | 1 dòng / `id` (`order_item_id`) |

**Lý do lược bỏ 3 bảng ngoài phạm vi:**
- `events` (384 MB clickstream): Phục vụ Conversion Funnel / Session analytics — nằm ngoài phạm vi tài chính & danh mục của Phase 1.
- `inventory_items` (92 MB): Lặp lại denormalized metadata của `products` (kèm lỗi `product_brand = NaN` đã phát hiện trong EDA) và chỉ cần cho bài toán Inventory Aging.
- `distribution_centers` (10 kho mẫu đều đặt tại Mỹ): Không phục vụ trực tiếp KPI doanh thu/lợi nhuận và mang tính bất cân xứng địa lý so với tập khách hàng toàn cầu.

### 2.2. Phân bố trạng thái (`status`) & Đối chiếu đồng bộ (`01_dq_check.sql` — Mục 1.3 & 5.3)

| Trạng thái (`status`) | `orders` (đơn) | Tỷ trọng `orders` | `order_items` (item) | Tỷ trọng `order_items` | Phân loại nghiệp vụ |
| :--- | ---: | ---: | ---: | ---: | :--- |
| `Shipped` | 37,654 | 30.14% | 54,681 | 30.22% | Valid Gross & Valid Net |
| `Complete` | 31,028 | 24.84% | 45,010 | 24.87% | Valid Gross & Valid Net |
| `Processing` | 24,948 | 19.97% | 35,941 | 19.86% | Valid Gross & Valid Net |
| `Cancelled` | 18,723 | 14.99% | 27,133 | 14.99% | Excluded (Invalid) |
| `Returned` | 12,570 | 10.06% | 18,187 | 10.05% | Valid Gross / Excluded from Net |
| **Tổng cộng** | **124,923** | **100.00%** | **180,952** | **100.00%** | **`0` dòng lệch `oi.status <> o.status` (Khớp 100%)** |

---

## 3. DQ Findings Matrix & Deep-Dive Analysis

### 3.1. Ma trận kiểm định tổng hợp (`sql/01_dq_check.sql`)

| Mục SQL | Nhóm kiểm tra | Quy tắc kiểm định | Số bản ghi ảnh hưởng | % Tổng | Trạng thái / Mức độ |
| :---: | :--- | :--- | ---: | ---: | :--- |
| `1.2` | **Period Completeness** | Tháng đầu `2019-01` (từ `2019-01-12`) | 30 đơn | 0.02% | **FLAGGED (High)** |
| `1.2` | **Period Completeness** | Tháng cuối `2022-06` (đến `2022-06-08`) | 6,862 đơn | 5.49% | **FLAGGED (High)** |
| `2` | **PK Uniqueness** | Trùng `order_id`, `order_items.id`, `products.id`, `users.id` | 0 | 0.00% | **PASS** |
| `3.1–3.4` | **NULL Critical Columns** | NULL ở PK/FK, `status`, `created_at`, `sale_price`, `cost`, `category`, `country`, `traffic_source` | 0 | 0.00% | **PASS** |
| `3.3` | **NULL Product Metadata** | `products.name IS NULL` / `products.brand IS NULL` | 2 / 24 SKU | 0.01% / 0.08% | **FLAGGED (Low)** |
| `4` | **Price & Cost Logic** | `sale_price <= 0`, `cost <= 0`, `retail_price <= 0`, `cost > sale_price` | 0 | 0.00% | **PASS** |
| `4` | **Implied Discount** | `ABS(retail_price - sale_price) > 0.01` | 0 | 0.00% | **LIMITATION** |
| `5.1` | **Date Logic (`orders`)** | `created > shipped`, `shipped > delivered`, `delivered > returned`, sai timestamp vs `status` | 0 | 0.00% | **PASS** |
| `5.2` | **Date Logic (`order_items`)** | `order_items.created_at > order_items.shipped_at` | **36,058 item** | **19.93%** | **FLAGGED (High)** |
| `5.3` | **Status Sync** | `order_items.status <> orders.status` trên cùng `order_id` | 0 item | 0.00% | **PASS** |
| `6.1` | **Referential Integrity** | Orphan FKs (`order_id`, `product_id`, `user_id`) & đơn không có item | 0 | 0.00% | **PASS** |
| `6.2` | **Item Count Reconciliation** | `orders.num_of_item <> COUNT(order_items.id)` | 0 đơn | 0.00% | **PASS** |

---

### 3.2. Phân tích chuyên sâu từng phát hiện (Hiện tượng → Rủi ro → Xử lý SQL → Kết quả)

#### A. Period Completeness — Tháng bị cắt ngang (`2019-01` & `2022-06`)
- **Hiện tượng & Số liệu:** `2019-01` chỉ có dữ liệu từ `2019-01-12` (`30` đơn, `0.02%`); `2022-06` dừng đột ngột tại `2022-06-08` (`6,862` đơn, chỉ bằng ~54.6% so với `12,572` đơn của `2022-05`).
- **Rủi ro nếu không xử lý:** Gây méo nghiêm trọng tăng trưởng MoM (tăng ảo cực lớn ở `2019-02` và sụt giảm giả `-45%` ở `2022-06`), làm lệch kết luận Revenue Bridge và xu hướng Q2/2022.
- **Cách xử lý trong `sql/02_fact_views.sql`:** Gom mốc `DATE '2019-02-01'` và `DATE '2022-05-31'` vào CTE `cte_complete_scope` tại cả 3 views (`v_fact_orders`, `v_fact_order_items`, `v_dim_date`) để sinh cờ `is_complete_month = 1`. Riêng `v_dim_date` vẫn phủ trọn năm lịch (`2019-01-01` → `2022-12-31`, `1,461` ngày) để các hàm Time Intelligence (`SAMEPERIODLASTYEAR`) hoạt động chuẩn.
- **Kết quả sau xử lý:** Cố định phạm vi phân tích chuẩn **40 tháng đầy đủ** (`1,216` ngày lịch, `118,031` tổng đơn, `88,521` Valid Net Orders) qua `WHERE is_complete_month = 1` trong SQL và Report-level Filter trên Power BI.

#### B. Timestamp Anomaly — Lỗi chuỗi thời gian trên `order_items`
- **Hiện tượng & Số liệu:** Truy vấn Mục `5.2` phát hiện **`36,058` item (`19.93%`)** có `order_items.created_at > order_items.shipped_at` (thậm chí `MAX(order_items.created_at) = 2022-06-12` vượt quá ngày kết thúc của bảng `orders` là `2022-06-08`). Ngược lại, bảng `orders` có **`0` lỗi** trên mọi mốc thời gian.
- **Rủi ro nếu không xử lý:** Dùng `order_items.created_at` để nhóm doanh thu theo tháng/ngày sẽ làm lệch mốc ghi nhận giữa `v_fact_orders` và `v_fact_order_items`, gây sai số đối soát theo kỳ và gán nhầm giao dịch sang tháng kế tiếp.
- **Cách xử lý trong `sql/02_fact_views.sql`:** Loại bỏ hoàn toàn `order_items.created_at`; thống nhất kế thừa `(o.created_at AT TIME ZONE 'UTC')::DATE AS order_date` và `DATE_TRUNC('month', o.created_at AT TIME ZONE 'UTC')::DATE AS order_month` từ bảng `thelook.orders` cho cả hai Fact Views.
- **Kết quả sau xử lý:** 100% giao dịch khớp cùng một trục thời gian `v_dim_date[date_key]` (`0` orphan date keys; chênh lệch kỳ tháng giữa 2 Fact Views = `$0.00`).

#### C. Price, Cost & Implied Discount
- **Hiện tượng & Số liệu:** `0` dòng có giá/giá vốn âm hoặc biên gộp âm (`sale_price`: `$0.02–$999.00`; `cost`: `$0.01–$557.15`). Tuy nhiên, kiểm tra `ABS(p.retail_price - oi.sale_price) > 0.01` trả về **`0` dòng** — tức `sale_price = retail_price` trên **100% item** (`Implied Discount = 0`).
- **Rủi ro nếu không xử lý:** Giả định rằng biến động AOV hoặc biên lợi nhuận đến từ khuyến mãi/giảm giá sẽ dẫn đến kết luận sai bản chất dữ liệu.
- **Cách xử lý trong `sql/02_fact_views.sql`:** Giữ sẵn cột `implied_discount` (giá trị `0` trên tập TheLook) trong `v_fact_order_items` để sẵn sàng cấu trúc mở rộng; đồng thời minh bạch giới hạn thiếu dữ liệu Discount, Marketing (CAC) và Reverse Logistics nên chỉ đánh giá lợi nhuận đến tầng **Gross Profit / Gross Margin %**.
- **Kết quả sau xử lý:** Toàn bộ khuyến nghị cho team Finance/Category tập trung đúng vào cấu trúc giá vốn (COGS), tỷ lệ hoàn hàng và cơ cấu giỏ hàng (Multi-SKU/Bundle).

#### D. Product Metadata NULLs
- **Hiện tượng & Số liệu:** Bảng `products` có `2` SKU (`0.01%`) thiếu `name` và `24` SKU (`0.08%`) thiếu `brand`.
- **Rủi ro nếu không xử lý:** Xuất hiện nhãn `(Blank)` trong các bảng, Matrix và Slicer của Power BI hoặc làm sót dòng khi lọc/nhóm theo thương hiệu.
- **Cách xử lý trong `sql/02_fact_views.sql`:** Dùng `COALESCE(name, 'Unknown Product') AS product_name` và `COALESCE(brand, 'Unknown Brand') AS brand` trong `thelook.v_dim_products`.
- **Kết quả sau xử lý:** `0` giá trị NULL ở thuộc tính mô tả sản phẩm trên toàn bộ `29,120` SKU trong mô hình Power BI.

#### E. Integrity Checks (PK, FK & Item Count Reconciliation)
- **Hiện tượng & Số liệu:** `0` bản ghi trùng khóa chính trên 4 bảng; `0` khóa ngoại mồ côi (`order_items → orders`, `order_items → products`, `orders → users`); `0` đơn hàng không có item; và `124,923 / 124,923` đơn (`100%`) khớp tuyệt đối `orders.num_of_item = COUNT(order_items.id)`.
- **Rủi ro nếu không xử lý:** Nếu bỏ qua bước kiểm tra này trước khi `JOIN`, duplicate keys sẽ gây Fan-out (nhân bản doanh thu) còn orphan keys sẽ làm mất doanh thu khi `INNER JOIN`.
- **Cách xử lý trong `sql/02_fact_views.sql`:** Vẫn chủ động sử dụng `LEFT JOIN` từ Fact sang Dimension kết hợp pre-aggregate CTE theo chuẩn phòng thủ dữ liệu (defensive SQL).
- **Kết quả sau xử lý:** Bảo toàn 100% số dòng (`124,923` orders / `180,952` items) và thiết lập an toàn 5 quan hệ `*:1` Single Direction trên Power BI.

---

## 4. Synthetic Data Artifacts & Analytical Caveats

Quá trình khảo sát EDA (`notebook/01_first_eda.ipynb`) và kiểm định phân tích ([sql/analysis/03_mba_affinity.sql](../sql/analysis/03_mba_affinity.sql)) ghi nhận các đặc trưng dữ liệu giả lập ảnh hưởng trực tiếp tới cách diễn giải insight:

1. **Tăng trưởng hàm mũ nhân tạo & Mùa vụ đơn giản:** Số đơn tăng liên tục qua các năm (FY 2020: `15,554` → FY 2021: `36,061` → 5 tháng đầu 2022: `32,623`), trong khi Gross Margin % (`51.7%–52.2%`) và AOV (`$83–$89`) phẳng một cách bất thường so với bán lẻ thời trang thực tế.
2. **Phân tách cứng 50/50 theo giới tính & Simpson's Paradox trong MBA (`BQ4C`):**
   - Trong `88,521` Valid Net Orders (40 tháng đầy đủ), có **`0` đơn hàng hỗn hợp** chứa cả sản phẩm `Women` và `Men` (`Women = 44,084` đơn; `Men = 44,437` đơn).
   - Khi chạy Market Basket Analysis gộp toàn sàn (`BQ4B`, `N = 88,521`), các cặp Category thuần 1 giới bị **biến nhiễu giới tính (`department`)** nhân đôi mẫu số `N`, đẩy `Overall Lift` lên **`1.21x – 1.30x`**.
   - Khi tách lớp theo đúng `department` (`BQ4C`), **`Within-Department Lift` rơi xuống `0.61x – 0.65x` (`< 1.0`)** (và mức cao nhất trên toàn bộ 209 cặp nội bộ đạt `>= 100` đơn chỉ là `0.750` ở `Women: Accessories + Swim`):

| Department | Cặp Category (`A + B`) | Pair Orders | Overall Lift (`N = 88,521`) | Within-Dept Lift (`Women/Men`) | Lift Delta (Simpson's Bias) |
| :--- | :--- | ---: | ---: | ---: | ---: |
| Women | `Pants & Capris` + `Plus` | 102 | 1.305 | **0.650** | -0.655 |
| Women | `Dresses` + `Socks & Hosiery` | 145 | 1.304 | **0.649** | -0.654 |
| Women | `Intimates` + `Skirts` | 184 | 1.295 | **0.645** | -0.650 |
| Women | `Blazers & Jackets` + `Intimates` | 279 | 1.265 | **0.630** | -0.635 |
| Men | `Socks` + `Suits & Sport Coats` | 221 | 1.255 | **0.630** | -0.625 |
| Women | `Dresses` + `Intimates` | 458 | 1.235 | **0.615** | -0.620 |
| Men | `Pants` + `Underwear` | 350 | 1.228 | **0.617** | -0.612 |

3. **Ý nghĩa quản trị:** `Within-Department Lift < 1.0` chứng minh các item trong giỏ hàng TheLook được sinh ngẫu nhiên độc lập (cộng hưởng với `70.08%` đơn chỉ mua 1 SKU). Do đó, báo cáo không dùng `Overall Lift` làm bằng chứng organic affinity, mà chỉ định vị các cặp volume lớn + biên cao làm **giả thuyết ưu tiên cho A/B Testing** và chốt quy tắc bắt buộc phân tầng theo `department` trên dữ liệu thật.
4. **Dấu hiệu synthetic khác:** Tên/địa chỉ Mỹ gắn với quốc gia Japan/Brasil, nhiều user trùng tọa độ/mã bưu chính, cột `gender` khác chuẩn giữa 2 bảng (`Male/Female` ở `orders` vs `M/F` ở `users`), và giá trị `retail_price`/`cost` có sai số float (`150.410004`) → được lưu bằng kiểu `NUMERIC` trong PostgreSQL.

---

## 5. Anti-Double Counting & Reconciliation Proof

### 5.1. Cơ chế chống Double Counting & An toàn Partial Return (`sql/02_fact_views.sql`)

- **Bài toán lệch Grain:** `thelook.orders` (1 dòng / `order_id`) quan hệ `1-to-Many` với `thelook.order_items` (nhiều dòng / `order_id`). Nếu `JOIN` thẳng rồi cộng các chỉ số cấp đơn sẽ gây **Fan-out / Double Counting**.
- **Giải pháp trong `v_fact_orders`:** Tạo CTE `cte_order_items_agg` để `LEFT JOIN` `order_items` với `products` (`N:1`) và `GROUP BY oi.order_id` về đúng grain `1 row / order_id` trước khi `LEFT JOIN` (`1:1`) ngược vào `thelook.orders`.
- **An toàn với Partial Return:** Dù TheLook hiện có `0` đơn hoàn trả từng phần, `cte_order_items_agg` vẫn tính sẵn `net_item_count` (`status NOT IN ('Cancelled', 'Returned')`) và suy ra `is_valid_net_order = CASE WHEN COALESCE(agg.net_item_count, 0) > 0 THEN 1 ELSE 0 END` — đảm bảo đồng bộ tuyệt đối giữa tử số `net_revenue` và mẫu số `Net Orders` (chống méo AOV nếu mở rộng sang dữ liệu thực tế có partial return).
- **Thiết kế Power BI:** Giữ 2 Fact Views tách biệt (không nối trực tiếp nhau); chỉ nối từ 3 bảng Dimension (`v_dim_date`, `v_dim_users`, `v_dim_products`) xuống Fact theo quan hệ `1-to-Many` Single Direction.

### 5.2. Bảng đối soát toàn diện (`v_fact_orders` vs `v_fact_order_items`)

Kiểm chứng trực tiếp bằng truy vấn Mục 4 của [sql/02_fact_views.sql](../sql/02_fact_views.sql) và đối soát Exact Decimal trên dữ liệu đã xử lý:

| Phạm vi đối soát | View | Rows | Valid Net Orders | Net Items | Gross Revenue | Net Revenue | COGS | Gross Profit | Returned Items | Shipped/Comp Items |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Toàn bộ dữ liệu** | `v_fact_orders` | 124,923 | 93,630 | 135,632 | $9,154,398.07 | $8,067,638.53 | $3,881,912.73 | $4,185,725.80 | 18,187 | 117,878 |
| **Toàn bộ dữ liệu** | `v_fact_order_items` | 180,952 | 93,630 | 135,632 | $9,154,398.07 | $8,067,638.53 | $3,881,912.73 | $4,185,725.80 | 18,187 | 117,878 |
| **Variance (All)** | **Chênh lệch** | **Khớp Grain** | **0** | **0** | **$0.00** | **$0.00** | **$0.00** | **$0.00** | **0** | **0** |
| **40 tháng đầy đủ** | `v_fact_orders` | 118,031 | 88,521 | 128,178 | $8,663,732.27 | $7,635,212.09 | $3,673,441.19 | $3,961,770.90 | 17,206 | 111,444 |
| **40 tháng đầy đủ** | `v_fact_order_items` | 170,900 | 88,521 | 128,178 | $8,663,732.27 | $7,635,212.09 | $3,673,441.19 | $3,961,770.90 | 17,206 | 111,444 |
| **Variance (40m)** | **Chênh lệch** | **Khớp Grain** | **0** | **0** | **$0.00** | **$0.00** | **$0.00** | **$0.00** | **0** | **0** |

---

## 6. Final Data Governance Rules

Mọi truy vấn trong [sql/analysis/](../sql/analysis/) và toàn bộ 29 measures trong Power BI tuân thủ bất biến 6 quy tắc sau (xem công thức SQL/DAX chi tiết tại [docs/kpi_dictionary.md](kpi_dictionary.md)):

| # | Quy tắc quản trị dữ liệu | Định nghĩa áp dụng bắt buộc |
| :-: | :--- | :--- |
| **1** | **Single Date Basis** | Dùng duy nhất `(orders.created_at AT TIME ZONE 'UTC')::DATE` làm `order_date` cho cả 2 Fact Views; tuyệt đối không dùng `order_items.created_at`. |
| **2** | **Complete Months & Full Calendar** | Cố định phạm vi phân tích `is_complete_month = 1` (`2019-02-01` → `2022-05-31`, 40 tháng); bảng `v_dim_date` luôn phủ trọn năm lịch (`2019-01-01` → `2022-12-31`, 1,461 ngày) cho Time Intelligence. |
| **3** | **Valid Status Separation** | **Gross Revenue:** loại `Cancelled`; **Net Revenue / COGS / Gross Profit / Net Orders / AOV:** loại `Cancelled` & `Returned` (`is_valid_net_order` suy từ `net_item_count > 0`); **Return Rate %:** mẫu số chỉ gồm `Shipped`, `Complete`, `Returned`. |
| **4** | **Ratio Aggregation Rule** | Mọi tỷ lệ (`Gross Margin %`, `AOV`, `Return Rate %`) bắt buộc tính `SUM(Numerator) / NULLIF(SUM(Denominator), 0)` trong SQL và `DIVIDE(..., ..., 0)` trong DAX — không dùng `AVG()` / `AVERAGEX()` trên tỷ lệ từng dòng. |
| **5** | **NULL & Precision Hygiene** | Chuẩn hóa NULL siêu dữ liệu sản phẩm thành `'Unknown Product'` / `'Unknown Brand'`; lưu toàn bộ giá trị tiền tệ bằng `NUMERIC` (PostgreSQL) / `Decimal` để bảo toàn đối soát `$0.00`. |
| **6** | **MBA Stratification Rule** | Luôn dedup `DISTINCT (order_id, item)`, lọc `a < b`, áp ngưỡng `Pair Order Count >= 100` và đối chiếu kiểm định phân tầng theo `department` (`BQ4C`) để loại Simpson's Paradox trước khi đề xuất bundle. |
