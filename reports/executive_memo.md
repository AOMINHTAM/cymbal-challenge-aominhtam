# Executive Memo: Chẩn đoán Bất thường AOV & Đề xuất Chính sách Giá B2B

**Kính gửi:** Giám đốc Tài chính (CFO) & Ban Điều hành Kinh doanh — Cymbal Pets  
**Người lập:** Nhóm Phân tích Dữ liệu (`cymbal-challenge-aominhtam`)  
**GCP Project đối soát:** `gen-lang-client-0575563774`  
**Nguồn sự thật:** `cymbal_pets_mart.fct_customer_orders` & `models/semantic/metrics.yml` (`retail_aov`)

---

## 1. Tóm tắt Điều hành (Executive Summary)

Kết quả đối soát liên dịch vụ (BigQuery + Cloud SQL Postgres + GCS) trên **1,066,301 đơn hàng** (`2024-01` đến `2025-02`) cho thấy hiện tượng **AOV toàn hệ thống giảm `-6.68%` trong tháng 01/2025** (từ **\$110.10** tháng 12/2024 xuống **\$102.74**) dù tổng doanh thu thuần vẫn tăng nhẹ lên **\$12,476,072.76** (`+2.76%` MoM):

* **Khách lẻ (B2C Retail) hoàn toàn ổn định:** Trong suốt năm 2024 (`1,041,301` đơn B2C tổng giai đoạn), `retail_aov` dao động ổn định quanh **\$110.14** (`\$109.61` – `\$110.72`). Riêng tháng 01/2025, phân khúc B2C có **`96,439` đơn** (`79.41%`), doanh thu **\$10,583,105.40**, **`retail_aov = \$109.74`** — không hề suy giảm sức mua bán lẻ.
* **Nguyên nhân gốc rễ từ 100 tài khoản B2B mới & mã `BIGORDER25`:** Trong tháng 01/2025 xuất hiện **`25,000` đơn B2B** (chiếm **`20.59%`** tổng số đơn nhưng chỉ đóng góp **`15.17%`** doanh thu = **\$1,892,967.36**, **`b2b_aov = \$75.72`**).
  * Truy vết trực tiếp từ bảng `fct_customer_orders` chứng minh **100 khách hàng B2B mới** đã đặt **`23,007` đơn** dùng mã **`BIGORDER25`** (trung bình **`230.07` đơn/khách/tháng**, AOV chỉ **\$75.93**, tổng **\$1,746,893.35**) và `1,993` đơn không mã (AOV **\$73.29**), cao gấp **>22 lần** tần suất đặt trung bình của khách lẻ (`11.33` đơn/khách trong cả giai đoạn).
  * Lý do: Chiến dịch `BIGORDER25` trong `promo_events.json` (giảm `25%` cho B2B) chỉ yêu cầu `min_order_quantity = 2` mà **không có ngưỡng giá trị đơn tối thiểu (`Min Order $`)**, dẫn tới hành vi chia nhỏ đơn hàng làm tăng chi phí xử lý/giao nhận (*fulfillment*) và kéo tụt AOV toàn sàn.

---

## 2. Kết quả Dự phóng 30 Ngày (`AI.FORECAST`, Khoảng tin cậy 95%)

Chạy trực tiếp hàm **`AI.FORECAST`** trong BigQuery (`sql/04_forecast.sql`, `horizon => 30`, `confidence_level => 0.95`, `42,038,098` bytes quét ở bước dry-run) cho giai đoạn **2025-02-17 đến 2025-03-18**:

| Kịch bản vận hành | Giả định chính sách | AOV dự báo 30 ngày (`forecast_aov`) | Khoảng tin cậy 95% (`lower` – `upper`) | Phân tích tác động |
| :--- | :--- | :---: | :---: | :--- |
| **Kịch bản 1: `1_baseline_keep_voucher`** | Giữ nguyên điều kiện mã B2B (không có ngưỡng `$` tối thiểu) | **\$110.13 – \$110.51**<br>*(Ngày đầu `\$110.51`, ngày cuối `\$110.27`)* | **`\$105.89` – `\$114.87`**<br>*(VD 2025-02-17: `[106.61, 114.68]`; 2025-03-18: `[106.05, 114.80]`)* | Do tháng 02/2025 chiến dịch kết thúc nên nền AOV hồi về ~\$110.3, nhưng biên độ rủi ro cận dưới xuống tới **\$105.89** và nếu tái mở mã B2B không ngưỡng tối thiểu sẽ lặp lại cú sốc giảm **-6.68%** AOV như tháng 01/2025. |
| **Kịch bản 2: `2_intervention_b2b_min_150`** | Áp ngưỡng **Min Order $\ge$ \$150** cho đơn khuyến mãi B2B (gộp đơn nhỏ) | **\$110.07 – \$110.91**<br>*(Ngày đầu `\$110.91`, ngày cuối `\$110.07`)* | **`\$106.27` – `\$115.90`**<br>*(VD 2025-02-17: `[106.78, 115.90]`; 2025-03-18: `[106.39, 114.81]`)* | Nâng mặt bằng cận dưới 95% cao hơn (`\$106.27` vs `\$105.89`), trần kỳ vọng đạt **\$115.90**, và loại bỏ hoàn toàn độ nhiễu `-6.68%` từ đơn B2B xé lẻ nếu chiến dịch chạy tiếp. |

---

## 3. Kế hoạch Hành động Định lượng (Quantitative Next Steps)

| # | Hành động cụ thể | Ngưỡng kích hoạt & KPI mục tiêu | Tác động ước tính (`$`, `%`) | Bộ phận phụ trách | Thời hạn |
| :-: | :--- | :--- | :--- | :--- | :--- |
| **1** | **Siết điều kiện mã khuyến mãi B2B (`BIGORDER25` / chiến dịch B2B kế tiếp)** | Bổ sung điều kiện **`min_order_amount >= \$150`** (thay vì chỉ `min_order_quantity = 2`) và giới hạn tần suất dùng mã theo tuần/tháng cho mỗi `customer_id`. | Nâng `b2b_aov` từ **\$75.72** lên **$\ge$ \$150 (`+98%`)**; cắt giảm **$\ge$ 50%** số lượng đơn B2B xé lẻ (từ `25,000` xuống $\le 12,500$ đơn cho cùng mức doanh thu **\$1.89M**), xóa bỏ cú sốc **-6.68%** AOV toàn sàn. | **Pricing & Promotion Ops** + **Engineering (Checkout)** | Ngay lập tức (Tuần 1) |
| **2** | **Chính sách chiết khấu bậc thang cho 100 tài khoản B2B trọng điểm** | Chuyển 100 khách B2B (`customer_id` 100001–100100) sang gói giá theo giá trị giỏ hàng: **\$150–\$299** (giảm 15%), **$\ge$ \$300** (giảm 25%). | Bảo toàn **\$1.75M–\$1.89M/tháng** doanh thu B2B đồng thời giảm mạnh chi phí vận hành/đóng gói trên mỗi đơn hàng. | **B2B Sales & Account Management** | Tuần 2 |
| **3** | **Khóa chặt Metric Governance & Cảnh báo Tự động** | Dùng **`retail_aov`** làm KPI chuẩn cho B2C trên `metrics.yml`; đặt cảnh báo nếu `b2b_order_share > 15%` hoặc `b2b_aov < \$100` hoặc `orders_per_customer > 20/tháng`. | Đảm bảo **100%** báo cáo BI & AI Agent không bị pha loãng chỉ số; chặn lỗi fan-out 1:N ngay trên CI/CD (`dbt build` exit = 0). | **Data Engineering & Analytics** | Đã triển khai trong `dbt_project/` |

---

## 4. Bằng chứng Kiểm chứng Kỹ thuật (`logs/`)
* **Task 01 (`sql/01_metrics_check.sql`):** Dry run hợp lệ, tiêu tốn **`128,994,122` bytes** (~123.0 MB) nhờ loại bỏ `SELECT *` và lọc ngày sớm.
* **Task 04 (`sql/04_forecast.sql`):** Dry run hợp lệ trên bảng mart `fct_customer_orders`, tiêu tốn **`42,038,098` bytes** (~40.1 MB).
* **Task 02 (`dbt build`):** Toàn bộ mô hình `stg_customers`, `stg_orders`, `fct_customer_orders`, `metricflow_time_spine`, unit test chống fan-out và bộ kiểm thử `unique`/`not_null` trên `order_id` đã kiểm chứng thực tế tại `logs/dbt_run_results.json` và `logs/ci_run.log`.
