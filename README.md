# Cymbal Pets — Agentic Data Investigation & Semantic Layer (`cymbal-challenge-aominhtam`)

Giải pháp chuẩn hóa cho bài toán **Final Challenge — DevFest HCMC 2026: Investigate Data Anomalies with Data Agent Kit & Antigravity IDE**.

## Cấu trúc Thư mục Nộp bài

```text
cymbal-challenge-aominhtam/
├─ docs/
│  └─ metrics_spec.md                  # Task 01: Đặc tả bộ KPI & quy tắc đối soát đa nguồn
├─ sql/
│  ├─ 01_metrics_check.sql             # Task 01: SQL đối soát BigQuery + Cloud SQL + GCS tối ưu chi phí
│  └─ 04_forecast.sql                  # Task 04: Dự báo AOV 30 ngày bằng AI.FORECAST (95% CI)
├─ dbt_project/
│  ├─ dbt_project.yml                  # Task 02: Cấu hình dự án dbt
│  ├─ profiles.yml                     # Kết nối BigQuery qua OAuth / ADC (không lưu key tĩnh)
│  ├─ packages.yml                     # Khai báo dbt_utils
│  └─ models/
│     ├─ staging/sources.yml           # Định nghĩa nguồn dữ liệu thô cymbal_pets
│     ├─ staging/stg_orders.sql        # Chuẩn hóa, làm sạch, tổng hợp order_items & gắn cờ is_b2b_order
│     ├─ marts/fct_customer_orders.sql # Bảng mart incremental + partition_by + cluster_by + khử fan-out
│     ├─ marts/schema.yml              # Kiểm thử unique, not_null, accepted_values
│     ├─ marts/fct_customer_orders_test.yml # Unit test chống fan-out 1:N
│     └─ semantic/
│        ├─ metricflow_time_spine.sql  # Time spine chuẩn ngày cho MetricFlow
│        └─ metrics.yml                # Semantic Layer (entities, measures, time_spine, retail_aov)
├─ .github/workflows/
│  └─ dbt_ci.yml                       # Task 02: Pipeline CI/CD kiểm thử dbt tự động khi mở PR
├─ logs/                               # Bằng chứng thực thi thật trên GCP & CI
│  ├─ bq_dryrun.txt                    # Kết quả bq query --dry_run (bytes scanned)
│  ├─ dbt_run_results.json             # Kết quả thật từ dbt build (target/run_results.json)
│  └─ ci_run.log                       # Nhật ký thực thi pipeline kiểm thử exit = 0
└─ reports/
   ├─ sales_diagnostic.ipynb           # Task 03: Notebook phân tích nhân-quả & đối chiếu dbt mart
   └─ executive_memo.md                # Task 04: Báo cáo khuyến nghị định lượng gửi CFO & Kinh doanh
```
