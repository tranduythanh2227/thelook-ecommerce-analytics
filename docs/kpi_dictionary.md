# KPI Dictionary & Analytical Framework — TheLook eCommerce

Tài liệu chuẩn hóa định nghĩa chỉ số (KPI), **Grain**, bộ lọc hợp lệ (Global Scope) và công thức phân tích thống nhất 1:1 giữa **PostgreSQL (`sql/02_fact_views.sql`, `sql/analysis/*.sql`)** và **Power BI (`powerbi/measures.dax`, `_Measures.tmdl`)** cho dự án `thelook_ecommerce_analytics`.

---

## 1. Phạm vi dữ liệu & Quy tắc lọc toàn cục (Global Scope & Data Rules)

| Quy tắc | Định nghĩa chuẩn | Ghi chú áp dụng |
| :--- | :--- | :--- |
| **Core Tables** | `orders`, `order_items`, `products`, `users` | Không sử dụng `events`, `inventory_items`, `distribution_centers`. |
| **Date Basis** | `orders.created_at` (quy về `UTC DATE` cho `v_dim_date`) | Mốc thời gian ghi nhận chính; bắt buộc không dùng `order_items.created_at` vì DQ Check phát hiện `36,058` dòng (`19.93%`) bị lỗi `order_items.created_at > shipped_at`. `v_dim_date` phủ trọn năm lịch (`2019-01-01` → `2022-12-31`, 1,461 ngày) để chuẩn Time Intelligence. |
| **Complete Period Filter** | **`2019-02-01` → `2022-05-31` (40 tháng đầy đủ)** | Đã lọc bỏ 2 tháng bị cắt ngang qua `sql/01_dq_check.sql`: `2019-01` (bắt đầu `2019-01-12`, 30 đơn) và `2022-06` (kết thúc `2022-06-08`, 6,862 đơn). Cố định qua `is_complete_month = 1`. |
| **Valid Gross Status** | `item_status <> 'Cancelled'` / `is_valid_gross_item = 1` | Dùng khi tính Gross Revenue / Gross Orders (bao gồm đơn đã trả hàng). |
| **Valid Net Status** | `item_status NOT IN ('Cancelled', 'Returned')` / `is_valid_net_item = 1` (`is_valid_net_order = 1` suy ra từ `net_item_count > 0`) | Dùng khi tính **Net Orders**, **Net Revenue**, **COGS**, **Gross Profit**, **AOV**. Suy ra `is_valid_net_order` từ `net_item_count > 0` vừa khớp 100% dữ liệu TheLook hiện tại vừa an toàn nếu mở rộng sang tập dữ liệu có partial return. |
| **Return Definition** | `item_status = 'Returned'` / `is_returned_item = 1` | Bộ dữ liệu không có bảng `refund` riêng; xác định hoàn trả qua `status`. |
| **Implied Discount *(Assumption)*** | `CASE WHEN retail_price > sale_price THEN retail_price - sale_price ELSE 0 END` | **Giả định phân tích** vì dataset không có cột `discount` tách riêng. Kết quả DQ Check xác nhận `sale_price = retail_price` trên 100% item (`Implied Discount = 0`). |

---

## 2. Core E-commerce KPIs (Đồng bộ 1:1 với `powerbi/measures.dax`)

| KPI (Tên Measure) | Định nghĩa nghiệp vụ | Công thức SQL (PostgreSQL) | Công thức DAX (Power BI — `_Measures`) | Grain tính toán | Lưu ý chống sai số |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Net Orders** | Tổng số đơn hàng hợp lệ (có ít nhất 1 item không bị `Cancelled`/`Returned`). | `SUM(is_valid_net_order)` trên `v_fact_orders` *(hoặc `COUNT(DISTINCT CASE WHEN is_valid_net_item = 1 THEN order_id END)`)* | `CALCULATE(DISTINCTCOUNT(v_fact_orders[order_id]), v_fact_orders[is_valid_net_order] = 1)` | Order (`order_id`) | Không `COUNT(*)` trên bảng item vì 1 đơn có nhiều item (Double Counting). |
| **Gross Revenue** | Tổng giá trị bán ra của các item chưa bị hủy (`item_status <> 'Cancelled'`, gồm cả item về sau bị hoàn). | `SUM(gross_revenue)` trên `v_fact_orders` *(hoặc `SUM(CASE WHEN is_valid_gross_item = 1 THEN sale_price ELSE 0 END)`)* | `SUM(v_fact_orders[gross_revenue])` | Pre-agg Order (`order_id`) | Tách bạch rõ với Net Revenue để đo `Lost Revenue from Returns`. |
| **Net Revenue** | Doanh thu thuần từ các item hợp lệ (`item_status NOT IN ('Cancelled', 'Returned')`). | `SUM(net_revenue)` trên `v_fact_orders` *(Item-level: `SUM(CASE WHEN is_valid_net_item = 1 THEN sale_price ELSE 0 END)`)* | `SUM(v_fact_orders[net_revenue])`<br>*(Drill Category/SKU: `Item Net Revenue = CALCULATE(SUM(v_fact_order_items[sale_price]), v_fact_order_items[is_valid_net_item] = 1)`)* | Pre-agg Order / Order Item (`id`) | Dùng `v_fact_orders` cho Executive/Bridge/Channel; dùng `Item Net Revenue` (`v_fact_order_items`) khi cắt theo `v_dim_products`. |
| **COGS** | Tổng giá vốn hàng bán tương ứng với các item tạo ra Net Revenue. | `SUM(cogs)` trên `v_fact_orders` *(Item-level: `SUM(CASE WHEN is_valid_net_item = 1 THEN cost ELSE 0 END)`)* | `SUM(v_fact_orders[cogs])`<br>*(Drill Category/SKU: `Item COGS = CALCULATE(SUM(v_fact_order_items[cost]), v_fact_order_items[is_valid_net_item] = 1)`)* | Pre-agg Order / Order Item (`id`) | Luôn áp dụng cùng tập lọc Valid Net Status với Net Revenue. |
| **Gross Profit** | Lợi nhuận gộp sau khi trừ giá vốn hàng bán. | `SUM(gross_profit)` *(hoặc `SUM(sale_price) - SUM(cost)`)* | `[Net Revenue] - [COGS]`<br>*(Item-level: `[Item Net Revenue] - [Item COGS]`)* | Order / Order Item | Kiểm tra DQ với trường hợp `cost > sale_price` (0 dòng trên TheLook). |
| **Gross Margin %** | Tỷ suất lợi nhuận gộp trên doanh thu thuần. | `SUM(gross_profit) / NULLIF(SUM(net_revenue), 0)` | `DIVIDE([Gross Profit], [Net Revenue], 0)`<br>*(Item-level: `DIVIDE([Item Gross Profit], [Item Net Revenue], 0)`)* | Aggregated Level | **Bắt buộc** tính `SUM / SUM`; **tuyệt đối không** dùng `AVG()` / `AVERAGEX()` tỷ lệ từng dòng. |
| **AOV** *(Average Order Value)* | Giá trị doanh thu thuần trung bình trên mỗi đơn hàng hợp lệ. | `SUM(net_revenue) / NULLIF(SUM(is_valid_net_order), 0)` | `DIVIDE([Net Revenue], [Net Orders], 0)` | Order (`order_id`) | Dùng đúng tử số `Net Revenue` và mẫu số `Net Orders` để khớp đẳng thức Revenue Bridge. |
| **Return Rate %** | Tỷ lệ item bị hoàn trả trên tổng số item đã rời kho (`item_status IN ('Shipped', 'Complete', 'Returned')`). | `SUM(returned_item_count)::NUMERIC / NULLIF(SUM(shipped_or_completed_item_count), 0)` | `DIVIDE([Returned Items], [Shipped or Completed Items], 0)`<br>*(Item-level: `Item Return Rate %` trên `v_fact_order_items[is_returned_item]` / `is_shipped_or_completed_item`)* | Order Item (`id`) | Mẫu số chỉ tính các item đã rời kho (`Shipped`, `Complete`, `Returned`), loại `Cancelled` & `Processing`. |

---

## 3. Advanced Analytical Frameworks

### 3.1. Revenue Bridge (Phân rã biến động doanh thu tuần tự)

Dùng để trả lời câu hỏi biến động Net Revenue giữa kỳ hiện tại ($t$) và kỳ trước ($t-1$) đến từ tăng/giảm số lượng đơn hàng hay tăng/giảm giá trị trung bình đơn hàng:

- **Order Volume Effect:**
  $$\text{Order Volume Effect} = (\text{Net Orders}_{\text{Current}} - \text{Net Orders}_{\text{Previous}}) \times \text{AOV}_{\text{Previous}}$$
- **AOV Effect:**
  $$\text{AOV Effect} = \text{Net Orders}_{\text{Current}} \times (\text{AOV}_{\text{Current}} - \text{AOV}_{\text{Previous}})$$
- **Net Revenue Change (Kiểm soát khớp tổng):**
  $$\Delta \text{Net Revenue} = \text{Net Revenue}_{\text{Current}} - \text{Net Revenue}_{\text{Previous}} = \text{Order Volume Effect} + \text{AOV Effect}$$

> **Nguyên tắc kiểm chứng & Comparable Period:** Sai số `reconciliation_diff` giữa `(Order Volume Effect + AOV Effect)` và `(Net Revenue_Current - Net Revenue_Previous)` phải bằng `0`. Trong Power BI, `Bridge Step Value` tự động tính giao điểm các tháng đầy đủ chung (`_MinMonth .. _MaxMonth`) giữa năm chọn và năm liền trước (ví dụ `2020` so `Feb–Dec` 2020 vs `Feb–Dec` 2019; `2022` so `Jan–May` 2022 vs `Jan–May` 2021; `2019` trả `BLANK()`).

---

### 3.2. ABC Analysis (Phân loại đóng góp doanh thu)

Phân nhóm Category / SKU theo tỷ trọng đóng góp tích lũy vào **Net Revenue** (sắp xếp giảm dần bằng Window Function `SUM() OVER (ORDER BY net_revenue DESC, category ASC)`):

| Nhóm | Tỷ trọng doanh thu tích lũy | Ý nghĩa quản trị |
| :--- | :--- | :--- |
| **Group A** | $0\% \rightarrow 80\%$ | Nhóm sản phẩm chủ lực tạo phần lớn doanh thu — ưu tiên kiểm soát Gross Margin % (`< 50%`) và Return Rate % (`>` mức trung bình toàn sàn tính động). |
| **Group B** | $> 80\% \rightarrow 95\%$ | Nhóm đóng góp trung bình — tiềm năng tối ưu giá bán hoặc đẩy bán chéo. |
| **Group C** | $> 95\% \rightarrow 100\%$ | Nhóm đuôi dài (long-tail) — rà soát hiệu quả tồn kho và biên lợi nhuận. |

---

### 3.3. Market Basket Analysis (MBA — Phân tích giỏ hàng & Kiểm định Simpson's Paradox)

- **Input Grain:** Tập `DISTINCT (order_id, product_id)` hoặc `DISTINCT (order_id, category)` đã lọc `is_complete_month = 1` & `is_valid_net_item = 1`, chỉ giữ các đơn hàng có **từ 2 sản phẩm / ngành hàng khác nhau trở lên**.
- **Chống trùng cặp ngược chiều:** Self-Join với điều kiện `a.category < b.category` (hoặc `a.product_id < b.product_id`) để mỗi cặp $(A, B)$ chỉ xuất hiện đúng 1 lần.
- **Các chỉ số cốt lõi (xuất dạng thập phân trong SQL BQ4B/BQ4C để đồng bộ 1:1 với Power BI `0.00%`):**
  - `Pair Order Count` ($N_{AB}$): Số đơn hàng chứa đồng thời cả $A$ và $B$.
  - $\text{Support}(A, B) = \frac{N_{AB}}{N_{\text{total\_orders}}}$
  - $\text{Confidence}(A \rightarrow B) = \frac{N_{AB}}{N_A}$ *(xác suất mua $B$ khi đã mua $A$)*
  - $\text{Lift}(A \rightarrow B) = \frac{\text{Confidence}(A \rightarrow B)}{\text{Support}(B)} = \frac{N_{AB} \times N_{\text{total\_orders}}}{N_A \times N_B}$
- **Nâng cấp Grain & Kiểm định phân tầng theo `Department` (`BQ4C`):**
  1. Ở cấp SKU (`BQ4A`), `max(Pair Order Count) = 2` trên `29,120` SKU → nâng Grain lên cấp Category (`BQ4B`, ngưỡng `Pair Order Count >= 100`, `LIMIT 25`).
  2. Vì toàn bộ đơn hàng TheLook phân tách tuyệt đối theo giới tính (`0` đơn hỗn hợp; `Women = 44,084` đơn; `Men = 44,437` đơn), **bắt buộc kiểm định thêm `BQ4C` (Department-Stratified MBA)** để loại biến nhiễu giới tính (**Simpson's Paradox**): các cặp có `Overall Lift = 1.21x–1.30x` trên toàn sàn giảm về **`Within-Department Lift = 0.61x–0.65x` (`< 1.0`)** khi tính trong đúng tập đơn từng giới.
