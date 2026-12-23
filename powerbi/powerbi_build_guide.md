# Hướng dẫn dựng Star Schema & Dashboard Power BI Desktop

Tài liệu hướng dẫn mở trực tiếp **Power BI Project (`.pbip`)** hoặc kết nối lại từ **PostgreSQL (`schema: thelook`)** và cấu hình trọn vẹn **2 trang Dashboard** chuẩn Portfolio.

---

## Cách nhanh nhất: Mở trực tiếp `TheLook_Ecommerce.pbip` & Đổi tham số đường dẫn (1 bước)

1. Mở file `powerbi/TheLook_Ecommerce.pbip` bằng **Power BI Desktop**.
2. Vào **Home → Transform data → Edit parameters** → chỉnh tham số **`DataFolderPath`** (định nghĩa trong `TheLook_Ecommerce.SemanticModel/definition/expressions.tmdl`) trỏ tới thư mục `data\processed` trên máy của bạn (ví dụ `C:\path\to\thelook_ecommerce_analytics\data\processed`).
3. Bấm **OK → Apply changes → Refresh** để nạp đồng bộ cả 7 file CSV sạch (`v_dim_date` 1,461 ngày trọn năm lịch `2019–2022`, `v_fact_orders`, `v_fact_order_items`, `v_dim_products`, `v_dim_users`, `bridge_steps`, `mba_category_pairs`).

---

## Cách dựng lại từ đầu qua PostgreSQL (`schema: thelook`)

### Bước 1: Chạy SQL & Nạp 5 Views chuẩn

1. Từ thư mục gốc của repo, chạy lần lượt bằng `psql`:
   ```bash
   psql -U postgres -d <database_name> -f sql/00_load_data.sql
   psql -U postgres -d <database_name> -f sql/01_dq_check.sql
   psql -U postgres -d <database_name> -f sql/02_fact_views.sql
   ```
2. Mở **Power BI Desktop → Get Data → PostgreSQL database → Import mode**, chọn đúng **5 Views** trong schema `thelook`:
   - `v_fact_orders` *(Fact — Grain: 1 row / `order_id`, gồm `net_item_count` & `is_valid_net_order` an toàn partial return)*
   - `v_fact_order_items` *(Fact — Grain: 1 row / `order_item_id`)*
   - `v_dim_date` *(Dimension — Grain: 1 row / `date_key`, phủ trọn năm lịch `2019-01-01` → `2022-12-31`)*
   - `v_dim_products` *(Dimension — Grain: 1 row / `product_id`)*
   - `v_dim_users` *(Dimension — Grain: 1 row / `user_id`)*
3. **Nạp bảng `mba_category_pairs` (25 dòng, thang thập phân chuẩn):** Dùng **Get Data → PostgreSQL → Advanced options (SQL statement)** dán nguyên văn truy vấn **BQ4B** trong `sql/analysis/03_mba_affinity.sql` (các cột `support_pct`, `confidence_a_to_b_pct`, `confidence_b_to_a_pct` đã ở dạng thập phân như `0.1220` để khớp trực tiếp định dạng `0.00%` trong Power BI; không cần nối Relationship).

---

### Bước 2: Thiết lập Star Schema & Date Table (Model View)

Xem sơ đồ chuẩn tại [star_schema.png](../assets/star_schema.png).

1. **Tắt Auto Date/Time** (File → Options → Data Load → bỏ chọn *Auto date/time*) và **Mark as Date Table** cho `v_dim_date` theo cột `date_key`.
2. **Thiết lập 5 Relationships (100% Many-to-One `*:1`, Single Direction):**
   - `v_fact_orders[order_date]` (`*`) → `v_dim_date[date_key]` (`1`) — *Single*
   - `v_fact_order_items[order_date]` (`*`) → `v_dim_date[date_key]` (`1`) — *Single*
   - `v_fact_orders[user_id]` (`*`) → `v_dim_users[user_id]` (`1`) — *Single*
   - `v_fact_order_items[user_id]` (`*`) → `v_dim_users[user_id]` (`1`) — *Single*
   - `v_fact_order_items[product_id]` (`*`) → `v_dim_products[product_id]` (`1`) — *Single*
3. **Không nối trực tiếp** `v_fact_orders` với `v_fact_order_items` để tránh ambiguity và Double Counting.
4. **Report-Level Filter:** Kéo `v_dim_date[is_complete_month]` vào **Filters on all pages** và chọn **`1`** (chốt phạm vi 40 tháng đầy đủ `2019-02` → `2022-05`).

---

### Bước 3: Tạo bảng `_Measures` & Nạp 29 Công thức DAX

1. Tạo bảng `_Measures` (hoặc đồng bộ trực tiếp từ `TheLook_Ecommerce.SemanticModel/definition/tables/_Measures.tmdl`) với đầy đủ **29 Measures** khớp 1:1 file [measures.dax](./measures.dax):
   - **`1. Core KPIs` (11):** `Net Orders`, `Gross Revenue`, `Net Revenue`, `COGS`, `Gross Profit`, `Gross Margin %`, `AOV`, `Returned Items`, `Shipped or Completed Items`, `Return Rate %`, `Lost Revenue from Returns`.
   - **`2. Item KPIs` (5):** `Item Net Revenue`, `Item COGS`, `Item Gross Profit`, `Item Gross Margin %`, `Item Return Rate %`.
   - **`3. Revenue Bridge` (8):**
     - *Waterfall Chart:* `Bridge Step Value` (tự động giao điểm tháng đầy đủ chung giữa năm chọn & năm trước; trả `BLANK()` khi chọn 2019) và `Bridge Dynamic Title` (gắn vào `Visual Title → fx` của Waterfall Chart).
     - *KPI Card Tooltips / Đối chiếu YoY:* `Net Revenue PY`, `Net Orders PY`, `AOV PY`, `YoY Net Revenue Change`, `YoY Order Volume Effect`, `YoY AOV Effect` *(tận dụng `v_dim_date` phủ trọn năm lịch cho `SAMEPERIODLASTYEAR`)*.
   - **`4. ABC Analysis` (3):** `Category Revenue Share %`, `Category Cumulative Share %`, `Category ABC Class` *(đều có guard `HASONEVALUE(v_dim_products[category])`)*.
   - **`5. Visual Formatting` (2):** `Category ABC Color` *(gắn vào Scatter Plot `Markers → Color → fx`, vì Power BI Scatter Legend không nhận Measure)* và `GM Risk Font Color` *(gắn vào Table ABC `GM % → Font color → fx`: đỏ `< 50%`, xanh `>= 55%`)*.
2. **Chuẩn `formatString` (en-US):**
   - Tiền tệ (`$#,0.00`): tất cả measures tiền tệ (`Net Revenue`, `Gross Revenue`, `COGS`, `Gross Profit`, `AOV`, `Lost Revenue from Returns`, `Item Net Revenue`, `Item COGS`, `Item Gross Profit`, `Bridge Step Value`, các measures `PY`/`YoY` tiền tệ).
   - Phần trăm (`0.00%`): `Gross Margin %`, `Return Rate %`, `Item Gross Margin %`, `Item Return Rate %`, `Category Revenue Share %`, `Category Cumulative Share %`.
   - Số nguyên (`#,0`): `Net Orders`, `Net Orders PY`, `Returned Items`, `Shipped or Completed Items`.

---

### Bước 4: Thiết kế 2 Trang Dashboard

#### Trang 1 — Executive Revenue & Bridge
*(Bố cục tham chiếu: [dashboard_page1_executive_bridge.png](../assets/dashboard_page1_executive_bridge.png))*

- **Slicers (Header):** `v_dim_date[year_num]`, `v_dim_users[country]`, `v_dim_users[traffic_source]`.
- **6 KPI Cards (Hàng trên):** `[Net Revenue]`, `[Gross Profit]`, `[Gross Margin %]`, `[Net Orders]`, `[AOV]`, `[Return Rate %]` *(có thể kéo `[Net Revenue PY]`, `[YoY Net Revenue Change]`, `[Net Orders PY]`, `[AOV PY]` vào Tooltips của KPI Card)*.
- **Visual 1 (Combo Chart — Trái giữa):** X-axis `v_dim_date[year_month]` *(Sort by `month_start_date`)*; Column Y `[Net Revenue]`; Line Y `[Gross Margin %]`.
- **Visual 2 (Waterfall Chart — Phải giữa):** Bảng phụ `BridgeSteps` (3 dòng sắp xếp theo `step_order`), Y-axis `[Bridge Step Value]`, và gắn `[Bridge Dynamic Title]` vào **Title → Conditional formatting (`fx`)**.
- **Visual 3 & 4 (Clustered Bar Charts — Hàng dưới):**
  - Trái: `[Net Revenue]` theo `v_dim_users[country]` *(tùy chọn lọc Top N = 6 theo `[Net Revenue]`)*.
  - Phải: `[Net Revenue]` theo `v_dim_users[traffic_source]` *(có thể bổ sung `[AOV]`, `[Gross Margin %]` vào Tooltips)*.

#### Trang 2 — SKU & Bundle Insights
*(Bố cục tham chiếu: [dashboard_page2_sku_affinity.png](../assets/dashboard_page2_sku_affinity.png))*

- **Slicers:** `v_dim_date[year_num]`, `v_dim_products[department]`, `v_dim_products[category]`.
- **Visual 1 (Scatter Chart — Trái trên):** Details `v_dim_products[category]`; X `[Item Net Revenue]`; Y `[Item Gross Margin %]` *(có thể thêm Constant Reference Line tại `51.89%`)*; Size `[Item Return Rate %]`.
- **Visual 2 (Table / Matrix — Trái dưới):** `v_dim_products[category]`, `[Category ABC Class]`, `[Item Net Revenue]`, `[Category Revenue Share %]`, `[Item Gross Margin %]`, `[Item Return Rate %]` *(khuyến nghị bật Conditional Formatting trên `Item Gross Margin %` và `Item Return Rate %`)*.
- **Visual 3 (Table — Phải):** Nguồn tĩnh `mba_category_pairs` (Top 25 từ BQ4B, không chịu ảnh hưởng của Slicers Trang 2): `category_a`, `category_b`, `pair_order_count`, `support_pct`, `confidence_a_to_b_pct`, `confidence_b_to_a_pct`, `lift` *(sắp xếp theo `lift DESC`; lưu ý ghi chú rõ bảng tĩnh 40 tháng & kết quả kiểm định phân tầng theo Department ở BQ4C)*.
