# ALB TLS với AWS Certificate Manager

Đề tài môn Cloud Computing, HK1 2026-2027. Region: `us-east-1` (AWS Academy Learner Lab, sử dụng `LabInstanceProfile`).

## Kiến trúc tóm tắt

Client → ALB (HTTP 80 chuyển hướng 301 sang HTTPS 443; HTTPS sử dụng chứng chỉ tự ký import vào ACM và TLS policy `ELBSecurityPolicy-TLS13-1-2-2021-06`) → EC2 chạy Apache (HTTP 80, chỉ nhận kết nối từ Security Group của ALB).

Route 53 private hosted zone `lab.internal` chứa bản ghi alias `app.lab.internal` trỏ đến ALB. CloudWatch Alarm giám sát số lượng target khỏe; Dashboard là phần giám sát bổ sung.

## Cấu trúc

| Đường dẫn | Nội dung |
|---|---|
| `infra/network.yaml` | VPC, hai public subnet, route table, security group và private hosted zone |
| `infra/compute.yaml` | EC2, target group, ALB, listener 80/443 và bản ghi DNS |
| `infra/monitoring-dashboard.yaml` | Dashboard CloudWatch (cần bổ sung trước khi chạy toàn bộ script) |
| `infra/monitoring-alarm.yaml` | Alarm khi HealthyHostCount nhỏ hơn 1 |
| `scripts/make-cert.sh` | Tạo chứng chỉ tự ký RSA 2048, SAN app.lab.internal và import vào ACM |
| `scripts/deploy-all.sh` | Dựng lại hệ thống theo thứ tự network → ACM → compute → dashboard → alarm |
| `scripts/cleanup.sh` | Dọn dẹp monitoring → compute → ACM → network |
| `docs/` | Sơ đồ, báo cáo và ảnh minh chứng theo tuần |
| `docs/tuan03/` | Minh chứng kiểm thử và giám sát tuần 3 |

## Triển khai (AWS CloudShell)

Khởi động Learner Lab, chọn region `us-east-1`, mở CloudShell và lấy mã nguồn:

```bash
git clone https://github.com/daitran1309/alb-tls-acm.git
cd alb-tls-acm
OWNER=24110359 # Thay bằng MSSV của người thực hiện
bash -n scripts/deploy-all.sh && bash -n scripts/cleanup.sh && echo OK
```

Chỉ triển khai toàn bộ sau khi có `infra/monitoring-dashboard.yaml` và đã sẵn sàng tạo tài nguyên AWS có thể phát sinh chi phí:

```bash
bash scripts/deploy-all.sh "$OWNER"
```

Nếu đã tải các file YAML và SH vào cùng thư mục CloudShell, dùng:

```bash
INFRA=. SCRIPTS=. bash deploy-all.sh "$OWNER"
```

Kết quả mong đợi: DNS của ALB, ID EC2, ARN chứng chỉ, `Target: healthy`, HTTP 301 và nội dung website. Nếu script lỗi giữa chừng, kiểm tra tài nguyên đã tạo trước khi chạy lại; có thể truyền `CERT_ARN` của chứng chỉ đã import để tránh tạo thêm chứng chỉ.

## Kiểm tra

Kết nối EC2 bằng Session Manager. Chép chứng chỉ công khai `app.crt` vào EC2 (không chép private key).

```bash
nslookup app.lab.internal
curl -sSIL --cacert app.crt http://app.lab.internal/
curl -s --cacert app.crt https://app.lab.internal/
echo | openssl s_client -connect app.lab.internal:443 -servername app.lab.internal -CAfile app.crt 2>/dev/null | grep 'Verify return code'
```

Kết quả mong đợi: HTTP 301 → HTTPS 200, trang web Apache hiển thị và OpenSSL trả về `Verify return code: 0 (ok)`.

CloudWatch → Alarms → `alb-tls-no-healthy-hosts`: kiểm tra ALARM khi dừng Apache và OK sau khi khôi phục. Dashboard: CloudWatch → Dashboards → `alb-tls-dashboard` (sau khi đã triển khai).

## Dọn dẹp

Chỉ chạy sau khi thu thập đủ ảnh minh chứng, xác nhận đúng tài khoản Learner Lab, region, các stack và chứng chỉ thuộc dự án; cần kiểm tra/review script trước khi thực thi vì thao tác này xóa tài nguyên.

```bash
bash scripts/cleanup.sh
```

Script xóa lần lượt `alb-tls-alarm`, `alb-tls-dashboard`, `alb-tls-compute`, chứng chỉ ACM của domain `app.lab.internal` và `alb-tls-network`, sau đó liệt kê tài nguyên còn lại. Phiên bản hiện tại lọc chứng chỉ theo domain, chưa lọc theo tag Owner; không chạy nếu có chứng chỉ trùng domain thuộc dự án khác. Nếu stack chưa xóa thành công, phải xử lý lỗi trước khi tiếp tục dọn tài nguyên phụ thuộc. Có thể sử dụng `KEEP_NETWORK=1 bash scripts/cleanup.sh` nếu chỉ muốn giữ stack network.

## Bảo mật

- Không commit AWS credentials, `*.pem`, `*.ppk` hoặc `*.key`. Khóa riêng `app.key` chỉ lưu trong môi trường lab, không đưa vào repo.
- Security Group của EC2 chỉ cho phép HTTP từ Security Group của ALB; ALB mở HTTP và HTTPS công khai.
- Chứng chỉ tự ký có thể gây cảnh báo trên trình duyệt. Dùng `--cacert app.crt` để kiểm tra xác thực, không dùng `-k` thay cho xác thực chứng chỉ.
- TLS kết thúc tại ALB; kết nối từ ALB đến EC2 dùng HTTP trong phạm vi VPC.

## Báo cáo

- [Minh chứng và nội dung báo cáo phần Trí – tuần 3](docs/tuan03/bao-cao-phan-tri.md).
