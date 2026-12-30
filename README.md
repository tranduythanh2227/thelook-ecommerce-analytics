# TheLook eCommerce — Sales, Profitability & Product Affinity Analytics

Phân tích end-to-end hiệu suất doanh thu, biên lợi nhuận và hành vi mua kèm trên bộ dữ liệu **TheLook eCommerce** (Kaggle: `daichiuchigashima/thelook-ecommerce`) dành cho team **Category Management** và **Finance**.

- **Tech Stack:** PostgreSQL 18 (CTEs, Window Functions, Star Schema Views) • Power BI Desktop (Dual-Fact Star Schema, PBIP/TMDL, 29 DAX Measures) • Data Quality & Reconciliation Framework
- **Phạm vi dữ liệu chuẩn:** `2019-02-01` → `2022-05-31` (**40 tháng đầy đủ**, đã loại 2 tháng cắt ngang `2019-01` & `2022-06`)
- **Tài liệu kỹ thuật chi tiết:** [Data Quality Report](docs/dq_report.md) • [KPI Dictionary](docs/kpi_dictionary.md) • [Power BI Build Guide](powerbi/powerbi_build_guide.md)

---

## 1. Executive Summary (40 tháng đầy đủ: `2019-02` → `2022-05`)

| KPI | Kết quả thực tế | Tóm tắt điều hành |
| :--- | ---: | :--- |
| **Valid Net Orders** | **88,521** | Trên `118,031` đơn (loại `14.99%` Cancelled & `10.06%` Returned) |
| **Gross Revenue** | **$8,663,732.27** | Loại `Cancelled`, bao gồm giá trị hàng hoàn trả |
| **Net Revenue** | **$7,635,212.09** | Thất thoát **-$1,028,520.18** do hoàn trả (`Returned`) |
| **COGS** | **$3,673,441.19** | Giá vốn tương ứng tập item hợp lệ (`Valid Net`) |
| **Gross Profit** | **$3,961,770.90** | Đối soát lệch **`$0.00`** giữa `v_fact_orders` và `v_fact_order_items` |
| **Gross Margin %** | **51.89%** | Ổn định `51.7% – 52.2%` (`SUM(Gross Profit) / SUM(Net Revenue)`) |
| **AOV (Net)** | **$86.25** | Đi ngang quanh `$83 – $89`, chưa đóng góp vào tăng trưởng |
| **Return Rate %** | **15.44%** | `Returned Items / (Shipped + Complete + Returned Items)` |
| **Multi-SKU Order Share** | **29.92%** | `26,484 / 88,521` đơn mua `>= 2` SKU (`70.08%` đơn chỉ mua 1 SKU) |

---

## 2. Business Questions & Executive Insights

Dự án trả lời 4 câu hỏi trọng tâm: **(BQ1)** Xu hướng & mùa vụ theo thời gian; **(BQ2)** Phân rã tăng trưởng doanh thu (*Order Volume Effect* vs *AOV Effect*); **(BQ3)** Ma trận ABC kết hợp rủi ro biên lợi nhuận & hoàn hàng; **(BQ4)** Market Basket Analysis (MBA) đề xuất Cross-sell / Bundle.

### Insight 1 — Tăng trưởng lệ thuộc >96% vào Order Volume; AOV đi ngang (BQ1 & BQ2)
- **Key Finding:** Net Revenue tăng **+136.45% YoY** từ FY 2020 (`$1.33M`) lên FY 2021 (`$3.14M`) với **Order Volume Effect = `+$1.75M` (`96.62%`)** và **AOV Effect chỉ `+$61.1K` (`3.38%`)**. Sang YTD Jan–May 2022 (`$2.80M`, **+185.82% YoY**), **Volume Effect = `100.57%`** còn **AOV Effect âm `-0.57%` (`-$10.3K`)**.
- **Business Impact:** Đà tăng trưởng phụ thuộc nặng vào lưu lượng đơn mới (`Search` chiếm **`70.20%`** doanh thu), trong khi **`70.08%`** đơn chỉ mua 1 SKU và AOV đứng yên ở `$86.25`.
- **Actionable Recommendation:** Áp dụng ngưỡng **Free Shipping / Tiered Voucher mốc `$100–$110`** (cao hơn AOV 15%–25%) để kéo `Multi-SKU Order Share` từ `29.9% → 34.0%`; mở rộng kênh **Email** (AOV cao nhất `$88.08`, hiện chỉ `4.93%` share) và **Facebook** (GM cao nhất `52.12%`).

### Insight 2 — Nhóm A chiếm 76.59% doanh thu nhưng rò rỉ lợi nhuận ở 2 nhóm rõ rệt (BQ3)
- **Key Finding:** Trong 12 ngành **Group A**: **`Jeans`** (`$884.7K`, GM **`46.49%`**), **`Tops & Tees`** (`$352.4K`, GM **`44.00%`**), **`Swim`** (`$464.3K`, GM **`49.12%`**), **`Fashion Hoodies & Sweatshirts`** (`$456.2K`, GM **`48.10%`**) và **`Intimates`** (`$317.5K`, GM **`46.78%`**, Ret `15.68%`) đều dưới ngưỡng biên `50%`; trong khi **`Outerwear & Coats`** (`$914.5K`, Ret **`16.05%`**) và **`Shorts`** (`$350.3K`, Ret **`16.62%`**) có tỷ lệ hoàn cao nhất nhóm A.
- **Business Impact:** Hoàn hàng `15.44%` làm mất **`$1.03M`** Gross Revenue; biên lợi nhuận bị nén sâu (`-5.4` đến `-7.9` điểm % so với trung bình `51.89%`) ở các ngành chủ lực.
- **Actionable Recommendation:** Đàm phán lại COGS / bậc giá cho Top SKU `Jeans`, `Tops & Tees`, `Swim` (chỉ `+2 điểm %` GM trên `Jeans` + `Tops & Tees` mang thêm **`~$24.7K`** Gross Profit); chuẩn hóa bảng size đo thực tế cho `Outerwear & Coats` và `Shorts` (mục tiêu Return Rate `< 14.5%`); đẩy hiển thị cho nhóm biên cao như `Suits & Sport Coats` (`59.86%`), `Active` (`58.11%`), `Blazers & Jackets` (`62.09%`) và `Accessories` (`60.00%`).

### Insight 3 — MBA phát hiện Simpson's Paradox theo `Department`: Định vị lại giả thuyết Bundle (BQ4)
- **Key Finding:** Cấp SKU quá phân mảnh (`max = 2` đơn/cặp trên `29,120` SKU) nên nâng Grain lên Category (`BQ4B`, `>= 100` đơn), thu được `Overall Lift = 1.21x–1.30x` (vd `Dresses + Intimates`: `458` đơn, `1.235x`; `Dresses + Socks & Hosiery`: `145` đơn, `1.304x`; `Pants + Underwear`: `350` đơn, `1.228x`). Tuy nhiên, khi kiểm định tách lớp theo `Department` (`BQ4C`), vì có **`0` đơn hỗn hợp Nam+Nữ** (`Women = 44,084`, `Men = 44,437`), **`Within-Department Lift` giảm còn `0.61x–0.65x` (`< 1.0`)**.
- **Business Impact:** `Overall Lift > 1.0` là **Simpson's Paradox** do biến nhiễu giới tính nhân đôi mẫu số `N` — chứng minh giỏ hàng synthetic TheLook sinh item độc lập. Nếu vội tung chiết khấu bundle theo Lift ảo sẽ làm loãng biên lợi nhuận.
- **Actionable Recommendation:** Chuẩn hóa quy tắc bắt buộc chạy **Department-Stratified MBA (`BQ4C`)** trên dữ liệu production; đưa 3 cụm có volume đồng xuất hiện lớn + biên cao (`Dresses/Blazers + Socks & Hosiery [59.87%]`, `Suits & Sport Coats [59.86%] + Socks/Accessories [60.00%]`, `Pants/Socks + Underwear`) vào **A/B Test 4 tuần** (widget *"Complete the Look"*) tại Top 3 thị trường (`China 34.2%`, `US 22.3%`, `Brasil 14.8%` = `71.4%` doanh thu).

---

## 3. Data Model & Dashboard Showcase

### 3.1. Dual-Fact Star Schema (Anti-Double Counting)
Mô hình 8 bảng với 5 quan hệ **Many-to-One (`*:1`), Single Direction** (không nối trực tiếp giữa `v_fact_orders` và `v_fact_order_items`), `v_dim_date` phủ trọn năm lịch `2019–2022` và bảng `_Measures` chuyên biệt chứa 29 DAX Measures.

![Power BI Star Schema Data Model](assets/star_schema.png)

### 3.2. Trang 1 — Executive Revenue & Margin Bridge
Theo dõi 6 KPI cốt lõi, xu hướng 40 tháng liên tục không thanh cuộn, Waterfall **Revenue Bridge động** tự động khớp giao điểm tháng đầy đủ giữa các năm, cùng cơ cấu Top 6 Country và Traffic Source.

![Page 1 Executive Revenue and Margin Bridge](assets/dashboard_page1_executive_bridge.png)

### 3.3. Trang 2 — Category/SKU Profitability (ABC) & Market Basket Bundles
Ma trận Scatter 26 ngành hàng (*Net Revenue* vs *Gross Margin %*, kích thước bong bóng = *Return Rate %*), bảng phân loại ABC chi tiết và bảng Top 25 cặp Category mua chung gồm đầy đủ `Conf A→B` & `Conf B→A`.

![Page 2 SKU Profitability and Bundle Insights](assets/dashboard_page2_sku_affinity.png)

---

## 4. Key Data Assumptions & Limitations

- **Date Basis (`orders.created_at` UTC):** Không dùng `order_items.created_at` do phát hiện `36,058` item (`19.93%`) bị lỗi `created_at > shipped_at`, trong khi bảng `orders` có `0` lỗi chuỗi thời gian.
- **Complete Months Scope (`is_complete_month = 1`):** Loại bỏ 2 tháng cắt ngang (`2019-01` bắt đầu ngày 12; `2022-06` kết thúc ngày 08), giữ đúng 40 tháng đầy đủ (`2019-02` → `2022-05`).
- **Implied Discount = 0 & Refund qua `status`:** Dataset không có bảng hoàn tiền hay cột chiết khấu tách riêng; `sale_price = retail_price` trên 100% giao dịch nên không tách được hiệu ứng khuyến mãi.
- **Synthetic Data Artifacts & Profit Scope:** Dữ liệu mô phỏng có tăng trưởng hàm mũ nhân tạo, phân tách cứng 50/50 theo giới tính (`Within-Department Lift < 1.0`), và chưa có chi phí Marketing (CAC) / Reverse Logistics nên chỉ đo hiệu quả đến tầng **Gross Margin %**.

👉 **[Xem báo cáo kiểm định dữ liệu & đối soát kỹ thuật chi tiết tại docs/dq_report.md](docs/dq_report.md)**

---

## 5. Repository Structure & Quick Start

```text
thelook-ecommerce-analytics/
├── assets/                           # Ảnh chụp thực tế Star Schema & 2 trang Dashboard Power BI Desktop
│   ├── star_schema.png
│   ├── dashboard_page1_executive_bridge.png
│   └── dashboard_page2_sku_affinity.png
├── data/
│   ├── raw/                          # 4 file CSV gốc TheLook (Read-only, ignored by git)
│   └── processed/                    # 7 bảng Star Schema sạch cho Power BI PBIP (ignored by git)
├── docs/
│   ├── dq_report.md                  # Báo cáo kiểm định chất lượng dữ liệu & đối soát kỹ thuật chi tiết
│   └── kpi_dictionary.md             # Từ điển KPI, Grain & công thức SQL/DAX chuẩn 1:1
├── notebook/                         # Khảo sát EDA sơ bộ & lập kế hoạch phạm vi dữ liệu
│   ├── 01_first_eda.ipynb            # EDA 7 bảng CSV gốc & phát hiện đặc tính synthetic
│   ├── 02_planning.ipynb             # Chốt phạm vi 4 bảng cốt lõi & kế hoạch BQ1–BQ4
│   └── images/                       # Sơ đồ ERD & Star Schema tham chiếu
├── powerbi/
│   ├── TheLook_Ecommerce.pbip        # Power BI Project chuẩn Git (dùng parameter DataFolderPath)
│   ├── TheLook_Ecommerce.SemanticModel/ # Star Schema (definition/*.tmdl, expressions.tmdl) & 29 DAX Measures
│   ├── TheLook_Ecommerce.Report/     # 2 trang Dashboard tương tác (PBIR definition/)
│   ├── measures.dax                  # Bộ 29 công thức DAX chuẩn (khớp 1:1 _Measures.tmdl)
│   └── powerbi_build_guide.md        # Hướng dẫn mở PBIP (đổi DataFolderPath) & dựng Dashboard
├── sql/
│   ├── 00_load_data.sql              # DDL CREATE TABLE cho 4 bảng lõi trong schema thelook
│   ├── 01_dq_check.sql               # 6 nhóm truy vấn Data Quality Check
│   ├── 02_fact_views.sql             # 5 Star Schema Views + Reconciliation Check ($0.00 variance)
│   └── analysis/                     # 4 module truy vấn phân tích kinh doanh (BQ1 → BQ5)
│       ├── 01_trend_bridge.sql       # BQ1A–1D (Trend, Yearly/Quarterly QoQ, Multi-SKU) & BQ2A–2B (Bridge)
│       ├── 02_abc_profitability.sql  # BQ3A–3B (Category ABC & SKU Risk Watchlist)
│       ├── 03_mba_affinity.sql       # BQ4A–4C (SKU/Category MBA & Simpson's Paradox)
│       └── 04_region_channel_mix.sql # BQ5A–5B (Country & Traffic Source Mix)
├── .gitignore
├── LICENSE
└── README.md
```

### Quy trình chạy lại trên máy cá nhân (PostgreSQL + Power BI)

1. **Chuẩn bị dữ liệu:** Tải dataset từ Kaggle và đặt 4 file CSV (`users`, `products`, `orders`, `order_items`) vào `data/raw/`.
2. **Nạp dữ liệu PostgreSQL:** Tạo database `thelook`, chạy [sql/00_load_data.sql](sql/00_load_data.sql) rồi import 4 file CSV từ `data/raw/` vào đúng 4 bảng (qua pgAdmin hoặc `\copy`).
3. **Kiểm định & Tạo Views:** Chạy lần lượt [sql/01_dq_check.sql](sql/01_dq_check.sql) và [sql/02_fact_views.sql](sql/02_fact_views.sql) (xác nhận bước Reconciliation cuối file lệch `$0.00`).
4. **Phân tích SQL:** Chạy lần lượt 4 file trong [sql/analysis/](sql/analysis/) (`01_trend_bridge.sql` → `04_region_channel_mix.sql`) cho các truy vấn BQ1 → BQ5.
5. **Mở Power BI Dashboard:**
   - **Xem nhanh:** Xem ảnh chụp Star Schema và 2 trang Dashboard thực tế ngay tại thư mục `assets/` *(file nhị phân `.pbix` không được commit lên Git để giữ repo gọn nhẹ)*.
   - **Tái lập qua `.pbip`:** Export 5 Views + kết quả **BQ4B** (`mba_category_pairs.csv`) vào `data/processed/` (kèm file 3 dòng `bridge_steps.csv`), mở [powerbi/TheLook_Ecommerce.pbip](powerbi/TheLook_Ecommerce.pbip), đổi tham số `DataFolderPath` và bấm **Refresh** *(hoặc kết nối thẳng PostgreSQL theo [powerbi_build_guide.md](powerbi/powerbi_build_guide.md))*.
