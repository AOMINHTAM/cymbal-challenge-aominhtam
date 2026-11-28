# Cymbal Pets — Metrics & KPI Specification (`docs/metrics_spec.md`)

Tài liệu này chuẩn hóa định nghĩa nghiệp vụ, công thức tính toán, độ mịn dữ liệu (*grain*) và quy tắc đối soát đa nguồn cho toàn bộ chỉ số kinh doanh cốt lõi của **Cymbal Pets**, làm nguồn sự thật duy nhất (*Single Source of Truth*) cho truy vấn SQL, tầng `dbt` mart, tầng Semantic Layer và AI Agent.

---

## 1. Kiến trúc Nguồn dữ liệu & Quy tắc Đối soát (Multi-Source Lineage)

| Nguồn dữ liệu | Hệ thống | Bảng / Tệp | Khóa chính / Khóa ngoại | Vai trò & Lưu ý kỹ thuật quan trọng |
| :--- | :--- | :--- | :--- | :--- |
| **BigQuery** | Analytical DWH | `cymbal_pets.orders` | PK: `order_id`<br>FK: `customer_id`, `promo_code` | Lưu lịch sử ~1.9M đơn hàng (`order_date`, `order_type`, `promo_code`, `payment_method`). |
| **BigQuery** | Analytical DWH | `cymbal_pets.order_items` | PK: `order_item_id`<br>FK: `order_id`, `product_id` | Lưu chi tiết dòng hàng. **Lưu ý:** Cột `price` là **tổng tiền của cả dòng hàng** (`unit_price * quantity` đã trừ chiết khấu), tuyệt đối **không** nhân thêm `quantity` khi tính doanh thu. |
| **Cloud SQL (Postgres)** | Operational DB | `customers`, `products` | PK: `customer_id`, `product_id` | Lưu 92k+ hồ sơ khách hàng (`customer_type`: `'Individual'` vs `'Business'`, `signup_date`, `loyalty_member`) và giá vốn `cost`. Truy vấn liên kết từ BigQuery thông qua Federated Connection `EXTERNAL_QUERY('<PROJECT_ID>.us.cymbal-pets-cloudsql', ...)`. |
| **Cloud Storage (GCS)** | Raw Bucket | `gs://<PROJECT_ID>-cymbal-pets-raw/promo_events.json` | Key: `promo_code` (`promo_id`) | Lưu cấu hình chiến dịch khuyến mãi (`discount_type`, `discount_value`, `start_date`, `end_date`, `target_segment`, `min_order_quantity`). **Cảnh báo:** Quan hệ giữa `orders` và `promo_events` có thể là `N:1` hoặc `N:M` (một mã có nhiều đợt/bản ghi), bắt buộc khử trùng `promo_events` trước khi `LEFT JOIN` để chống **Fan-out**. |

---

## 2. Bộ KPI Cốt lõi & Công thức Chuẩn hóa

**Grain chuẩn của toàn bộ hệ thống báo cáo đơn hàng:** `1 dòng = 1 order_id` duy nhất (đã tổng hợp `order_items` trước khi nối và khử trùng `promo_events`).

### 2.1. Net Revenue (Doanh thu thuần)
* **Định nghĩa:** Tổng giá trị doanh thu thực thu từ các dòng hàng trong đơn hàng hợp lệ.
* **Công thức:**
  $$\text{Net Revenue} = \sum_{i \in \text{order\_items}} \text{price}_i$$
* **Điều kiện kiểm chứng:** Tổng `SUM(net_revenue)` trên bảng mart `fct_customer_orders` phải khớp **100%** với `SUM(oi.price)` trên `cymbal_pets.order_items` trong cùng khoảng ngày `order_date`.

### 2.2. Average Order Value — AOV (Giá trị đơn hàng trung bình toàn hệ thống)
* **Định nghĩa:** Giá trị doanh thu thuần trung bình trên mỗi đơn hàng duy nhất.
* **Tử số:** `SUM(net_revenue)`
* **Mẫu số:** `COUNT(DISTINCT order_id)` (tương đương `COUNT(order_id)` khi grain đã khóa chặt 1 dòng / `order_id`).
* **Công thức:**
  $$\text{AOV} = \frac{\text{SUM(net\_revenue)}}{\text{COUNT(DISTINCT order\_id)}}$$

### 2.3. Retail AOV (`retail_aov` — KPI trọng tâm Semantic Layer)
* **Định nghĩa:** Giá trị đơn hàng trung bình của riêng nhóm **Khách hàng cá nhân / Bán lẻ (B2C)**, loại trừ hoàn toàn nhiễu từ đơn hàng bán buôn B2B.
* **Điều kiện phân loại B2C (`NOT is_b2b_order`):** `COALESCE(o.order_type, '') != 'B2B-Wholesale'` AND `COALESCE(c.customer_type, 'Individual') != 'Business'`.
* **Tử số:** `SUM(CASE WHEN NOT is_b2b_order THEN net_revenue ELSE 0 END)`
* **Mẫu số:** `COUNT(DISTINCT CASE WHEN NOT is_b2b_order THEN order_id END)`
* **Công thức:**
  $$\text{retail\_aov} = \frac{\text{SUM(net\_revenue)} \mid_{\text{is\_b2b\_order = FALSE}}}{\text{COUNT(order\_id)} \mid_{\text{is\_b2b\_order = FALSE}}}$$

### 2.4. B2B Wholesale AOV (`b2b_aov`)
* **Định nghĩa:** Giá trị đơn hàng trung bình của riêng nhóm **Khách hàng doanh nghiệp (B2B)**.
* **Điều kiện phân loại B2B (`is_b2b_order = TRUE`):** `o.order_type = 'B2B-Wholesale'` OR `c.customer_type = 'Business'`.
* **Công thức:**
  $$\text{b2b\_aov} = \frac{\text{SUM(net\_revenue)} \mid_{\text{is\_b2b\_order = TRUE}}}{\text{COUNT(order\_id)} \mid_{\text{is\_b2b\_order = TRUE}}}$$

### 2.5. Tỷ trọng B2B / B2C (Order Share & Revenue Share)
* **Tỷ trọng đơn hàng B2B (`b2b_order_share`):**
  $$\text{b2b\_order\_share} = \frac{\text{COUNT(DISTINCT order\_id)} \mid_{\text{is\_b2b\_order = TRUE}}}{\text{COUNT(DISTINCT order\_id)}}$$
* **Tỷ trọng đơn hàng B2C (`b2c_order_share`):** `1 - b2b_order_share`
* **Tỷ trọng doanh thu B2B (`b2b_revenue_share`):**
  $$\text{b2b\_revenue\_share} = \frac{\text{SUM(net\_revenue)} \mid_{\text{is\_b2b\_order = TRUE}}}{\text{SUM(net\_revenue)}}$$
* **Tỷ trọng doanh thu B2C (`b2c_revenue_share`):** `1 - b2b_revenue_share`

### 2.6. Promo Rate (Tỷ lệ đơn hàng sử dụng mã khuyến mãi)
* **Định nghĩa:** Tỷ lệ phần trăm số đơn hàng có áp dụng mã khuyến mãi (`promo_code IS NOT NULL AND TRIM(promo_code) != ''`).
* **Tử số:** `COUNT(DISTINCT CASE WHEN has_promo THEN order_id END)`
* **Mẫu số:** `COUNT(DISTINCT order_id)`
* **Công thức:**
  $$\text{promo\_rate} = \frac{\text{COUNT(DISTINCT order\_id)} \mid_{\text{promo\_code IS NOT NULL}}}{\text{COUNT(DISTINCT order\_id)}}$$

---

## 3. Quy tắc Bảo toàn Dữ liệu & Tối ưu Chi phí BigQuery
1. **Chống Fan-out (1:N Join Trap):** Không bao giờ join trực tiếp `orders` với `order_items` rồi tính `COUNT(order_id)` hoặc join trực tiếp với `promo_events` mà chưa khử trùng. Luôn tổng hợp `order_items` về mức `order_id` trước và dùng `QUALIFY ROW_NUMBER()` cho bảng khuyến mãi.
2. **Tối ưu Query SQL:**
   - Cấm tuyệt đối `SELECT *` trên các bảng dữ liệu lớn (`orders`, `order_items`).
   - Áp dụng **Column Pruning** (chỉ đọc đúng cột cần thiết) và **Early Partition/Date Filter** ngay từ CTE đầu tiên.
   - Kiểm chứng dung lượng quét (`totalBytesProcessed`) bằng `bq query --dry_run` lưu tại `logs/bq_dryrun.txt`.
