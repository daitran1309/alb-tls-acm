# Báo cáo Tuần 2: Managing TLS Certificates for an ALB with AWS Certificate Manager

## Thông tin chung

| Mục | Nội dung |
|---|---|
| **Môn học / Lớp** | Cloud Computing – Đợt 2, HK1 2026–2027 |
| **Nhóm đề tài** | Security & Compliance |
| **Sinh viên 1** | Trần Phước Đại – `24110190` |
| **Sinh viên 2** | Nguyễn Minh Trí – `24110359` |
| **Giảng viên hướng dẫn** | Huỳnh Xuân Phụng |
| **Thời gian** | Tuần 2/4 · Cập nhật ngày 18/12/2026 |
| **GitHub Repository** | [daitran1309/alb-tls-acm](https://github.com/daitran1309/alb-tls-acm) |
| **AWS Learner Lab** | Đại – `3814-9217-8085` · Trí – `7498-7024-4811` · Region `us-east-1` (N. Virginia) |

---

## 1. Mục tiêu và phạm vi (Introduction)

Tuần 2 tập trung vào sáu công việc đã đề ra ở [Mục 6 của báo cáo Tuần 1](../Tuan1/week1-report.md). Nhóm kiểm tra đường truyền HTTP từ ALB đến EC2 trước khi thêm chứng chỉ, bật HTTPS và chuyển hướng HTTP sang HTTPS. Cách làm này giúp phân biệt lỗi ở máy chủ web với lỗi trong quá trình bắt tay TLS.

**Kết quả chính** — Web server trả về trang demo qua HTTPS. Khi bật chuyển hướng, yêu cầu HTTP nhận mã `301`, sau đó nhận `200` khi theo đường dẫn HTTPS. Từ EC2, tên `app.lab.internal` phân giải được trong VPC. OpenSSL kết nối thành công với TLS 1.2 và 1.3, còn TLS 1.0 và 1.1 bị từ chối. Chứng chỉ tự ký vẫn gây cảnh báo xác thực.

## 2. Kiến trúc và lựa chọn dịch vụ (Architecture & Design)

### 2.1. Luồng xử lý sau khi bật chuyển hướng

```mermaid
flowchart LR
    V["Máy khách trong VPC"] -->|Tra cứu app.lab.internal| D["Route 53 Private Hosted Zone"]
    D -.->|A Alias| A["ALB internet-facing"]
    C["Máy khách"] -->|HTTP 80| H["Listener 80"]
    H -->|301 và Location| C
    C -->|HTTPS 443| A
    A --> S["Listener 443"]
    M["ACM · app.lab.internal"] -.->|Chứng chỉ| S
    S -->|HTTP 80| T["Target group"]
    T --> E["EC2 · Apache"]
```

Listener 80 trả về địa chỉ HTTPS để máy khách gửi yêu cầu mới. Listener 443 kết thúc phiên TLS tại ALB, sau đó chuyển yêu cầu qua HTTP đến EC2. Vì vậy, phạm vi mã hóa của mô hình là đoạn từ máy khách đến ALB. Private Hosted Zone giới hạn phạm vi phân giải tên nội bộ, còn ALB vẫn có thuộc tính `internet-facing`.

### 2.2. Các thành phần triển khai

| Thành phần | Cấu hình và lý do lựa chọn |
|---|---|
| VPC và Security Group | Kế thừa [hạ tầng mạng Tuần 1](../../infra/network.yaml). ALB sử dụng hai subnet thuộc hai AZ. Security Group của EC2 chỉ nhận HTTP cổng 80 từ Security Group của ALB. |
| EC2 và target group | Một máy `t3.micro` chạy Amazon Linux 2023 và Apache. Trang chủ in hostname để xác định máy trả lời. ALB kiểm tra đường dẫn `/` qua HTTP. Một máy chủ đủ cho bài thử, chưa có dự phòng ở tầng web. |
| ACM và ALB | ACM lưu chứng chỉ nhập từ OpenSSL. Listener 443 dùng policy `ELBSecurityPolicy-TLS13-1-2-2021-06` để giới hạn các phiên bản TLS. |
| Route 53 | Bản ghi A Alias trong zone `lab.internal` trỏ đến DNS của ALB. Nhóm có thể dùng tên khớp với chứng chỉ mà không cần cố định địa chỉ IP của ALB. |

## 3. Triển khai hạ tầng và khả năng tái lập (Implementation & Automation)

### 3.1. Dựng web server và ALB

Từ thư mục gốc của repository, sử dụng AWS CloudShell tại `us-east-1`. Nếu stack `alb-tls-network` đã tồn tại, dùng lại các Outputs của stack trong cùng tài khoản. Ví dụ dưới đây sử dụng MSSV của Đại cho tag `Owner`.

```bash
export AWS_DEFAULT_REGION=us-east-1
OWNER=24110190
aws cloudformation deploy --stack-name alb-tls-network \
  --template-file infra/network.yaml --parameter-overrides Owner="$OWNER"

network_output() {
  aws cloudformation describe-stacks --stack-name alb-tls-network \
    --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue | [0]" --output text
}
params=("Owner=$OWNER")
for key in VpcId Subnets AlbSgId WebSgId ZoneId; do
  params+=("$key=$(network_output "$key")")
done
deploy_compute() {
  aws cloudformation deploy --stack-name alb-tls-compute \
    --template-file infra/compute.yaml --parameter-overrides "${params[@]}" \
    "CertificateArn=$1" "EnableRedirect=$2"
}
deploy_compute "" false
ALB=$(aws cloudformation describe-stacks --stack-name alb-tls-compute \
  --query "Stacks[0].Outputs[?OutputKey=='AlbDns'].OutputValue | [0]" --output text)
curl -i "http://$ALB/"
```

Trong [compute.yaml](../../infra/compute.yaml), `UserData` cài `httpd`, ghi hostname vào `index.html` và khởi động dịch vụ. Chờ target chuyển sang `Healthy` trước khi kiểm tra HTTP. Bản ghi Alias được tạo ngay cùng stack, độc lập với điều kiện bật HTTPS.

### 3.2. Tạo chứng chỉ và bật HTTPS

[make-cert.sh](../../scripts/make-cert.sh) tạo khóa RSA 2048 bit và chứng chỉ tự ký dùng SHA-256, hiệu lực 365 ngày. CN và SAN đều chứa `app.lab.internal`. Script in thông tin chứng chỉ, nhập chứng chỉ và khóa vào ACM tại `us-east-1`, sau đó trả về ARN.

```bash
bash scripts/make-cert.sh "$OWNER"
read -r -p "Nhập CertificateArn vừa nhận: " ARN
deploy_compute "$ARN" false
curl -ki "https://$ALB/"
```

### 3.3. Bật chuyển hướng và kiểm tra DNS

Khi có ARN, điều kiện `HasCert` tạo listener 443. Điều kiện `DoRedirect` chỉ bật chuyển hướng khi đồng thời có chứng chỉ và `EnableRedirect=true`. Trong bước giữa, cả hai listener đều chuyển tiếp đến target group.

```bash
deploy_compute "$ARN" true
curl -kIL "http://$ALB/"
```

Từ phiên Session Manager trên EC2 trong VPC liên kết với private zone, kiểm tra riêng kết quả DNS và phản hồi ứng dụng.

```bash
nslookup app.lab.internal
curl -ki https://app.lab.internal/
```

## 4. Bảo mật và tuân thủ Learner Lab (Security & Lab Compliance)

- EC2 sử dụng `LabInstanceProfile`. Template gắn tag `Project` và `Owner` cho EC2, ALB và target group. Script import cũng gắn hai tag cho chứng chỉ.
- [Quy tắc loại trừ của Git](../../.gitignore) bao gồm `*.key` và `*.crt`. Khóa riêng `app.key` do script tạo không có mật khẩu. Chỉ lưu khóa tại nơi được kiểm soát và không đưa nội dung khóa vào minh chứng.
- Tùy chọn `curl -k` bỏ qua xác thực chứng chỉ trong bài thử. Phản hồi `200` chứng minh ứng dụng trả lời qua HTTPS. Để kiểm tra cả danh tính máy chủ, có thể dùng `curl --cacert app.crt https://app.lab.internal/` từ máy phân giải được tên nội bộ và có bản chứng chỉ tương ứng.

## 5. Minh chứng triển khai Tuần 2 (Evidence)

Nhóm tổng hợp kết quả từ hai tài khoản Learner Lab. Ảnh 05 và các phép thử TLS dùng ALB có DNS chứa `582420869` của Trí. Ảnh 08 và 09b ghi nhận ALB có DNS chứa `830131290` của Đại. Các địa chỉ và hostname chỉ có ý nghĩa trong lần triển khai tương ứng.

| Ảnh gốc | Phụ trách | Kết quả quan sát |
|---|---|---|
| [01-http-ok.png](./01-http-ok.png) | Đại | CloudShell nhận trang `ALB TLS demo` qua HTTP và trạng thái `healthy`. |
| [02-target-healthy.png](./02-target-healthy.png) | Đại | Target group có một EC2 ở cổng 80, trạng thái `Healthy`. |
| [03-openssl-cert.png](./03-openssl-cert.png) | Trí | Subject và issuer cùng là `CN=app.lab.internal`. SAN đúng tên DNS. Hiệu lực từ 18/12/2026 đến 18/12/2027 (GMT). |
| [04-acm-imported.png](./04-acm-imported.png) | Trí | ACM hiển thị `Imported`, `Issued` và `In use: No` tại thời điểm chụp trước khi gắn listener. |
| [05-https-ok.png](./05-https-ok.png) | Trí | `curl -k -i` trả `HTTP/2 200` và nội dung trang Apache. |
| [06-listeners.png](./06-listeners.png) | Trí | ALB hoạt động với hai listener cùng forward đến target group. |
| [06b-security-policy.png](./06b-security-policy.png) | Trí | Listener 443 chọn đúng policy và chứng chỉ ACM của `app.lab.internal`. |
| [07-browser-certificate-warning.png](./07-browser-certificate-warning.png) | Trí | Trình duyệt báo kết nối không riêng tư khi truy cập bằng DNS của ALB. Tên này cũng khác SAN của chứng chỉ. |
| [08-redirect-301.png](./08-redirect-301.png) | Đại | `curl -kIL` nhận `301 Moved Permanently`, `Location` trỏ đến HTTPS cổng 443, sau đó nhận `HTTP/2 200`. |
| [08b-redirect-rule.png](./08b-redirect-rule.png) | Đại | Quy tắc mặc định của listener `HTTP:80` trên `alb-tls-alb` chuyển hướng sang `HTTPS:443` với mã `HTTP_301`. |
| [09-route53-record.png](./09-route53-record.png) | Đại | Hosted zone `lab.internal` có loại `Private`. |
| [09b-route53-record-details.png](./09b-route53-record-details.png) | Đại | Bản ghi A của `app.lab.internal` bật Alias và trỏ đến ALB. |
| [10a-openssl-certificate-test.png](./10a-openssl-certificate-test.png) | Trí | OpenSSL nhận chứng chỉ RSA 2048 bit, chữ ký SHA-256 với RSA, mã xác thực 18. |
| [10b-openssl-tls-handshake.png](./10b-openssl-tls-handshake.png) | Trí | Phiên TLS 1.3 dùng `TLS_AES_128_GCM_SHA256` và trao đổi khóa X25519. |
| [11a-tls12-success.png](./11a-tls12-success.png) | Trí | TLS 1.2 kết nối thành công với `ECDHE-RSA-AES128-GCM-SHA256`. |
| [11b-tls13-success.png](./11b-tls13-success.png) | Trí | TLS 1.3 kết nối thành công với `TLS_AES_128_GCM_SHA256`. |
| [11c-tls11-rejected.png](./11c-tls11-rejected.png) | Trí | TLS 1.1 bị từ chối với `alert protocol version` (70). |
| [11d-tls10-rejected.png](./11d-tls10-rejected.png) | Trí | TLS 1.0 bị từ chối với `alert protocol version` (70). |
| [12-private-dns-https-test.png](./12-private-dns-https-test.png) | Đại | Trên EC2, DNS `10.0.0.2` trả hai địa chỉ cho `app.lab.internal`. Phản hồi `HTTP/2 200` chứa đúng hostname `ip-10-0-1-99.ec2.internal`. |

### 5.1. Cấu hình và kiểm tra chuyển hướng HTTP sang HTTPS

![Ảnh 08b – Quy tắc chuyển hướng mặc định của listener HTTP trên cổng 80](./08b-redirect-rule.png)

Ảnh 08b cho thấy ALB dùng đích `HTTPS://#{host}:443/#{path}?#{query}`. Quy tắc này giữ nguyên tên máy chủ, đường dẫn và chuỗi truy vấn khi chuyển yêu cầu sang HTTPS trên cổng 443.

![Chuỗi phản hồi HTTP 301 và HTTPS 200](./08-redirect-301.png)

Trong ảnh 08, phản hồi đầu tiên do `awselb/2.0` trả về. Tùy chọn `-L` khiến curl theo địa chỉ trong header `Location`. Phản hồi thứ hai có header `server: Apache/2.4.72 (Amazon Linux)`, cho thấy yêu cầu HTTPS đã tới web server qua ALB.

### 5.2. Kiểm tra phiên bản TLS và chứng chỉ

![Kết quả bắt tay TLS 1.3 và cảnh báo xác thực](./10b-openssl-tls-handshake.png)

Để lặp lại phép thử, dùng DNS của ALB làm đích kết nối và gửi tên `app.lab.internal` qua SNI. Ví dụ với TLS 1.2 và 1.3 trên CloudShell:

```bash
for version in -tls1_2 -tls1_3; do
  openssl s_client -connect "$ALB:443" -servername app.lab.internal \
    "$version" -brief </dev/null
done
```

Hai ảnh 11c và 11d ghi nhận cảnh báo số 70 khi yêu cầu TLS 1.1 và 1.0. Kết quả bốn phép thử phù hợp với policy ở ảnh 06b. Mã 18 trong ảnh 10b có ý nghĩa khác. Phiên TLS 1.3 đã được thiết lập nhưng OpenSSL không tin cậy chứng chỉ tự ký theo cấu hình mặc định.

### 5.3. Kiểm tra từ trong VPC

![Phân giải DNS và phản hồi HTTPS từ EC2](./12-private-dns-https-test.png)

Ảnh 12 cho thấy máy chủ DNS trả về hai địa chỉ cho cùng một tên. Nội dung trang web chứa hostname của EC2 đang mở phiên Session Manager, phù hợp với cách tạo trang chủ trong `UserData`.

---

## 6. Kế hoạch Tuần 3

**Mục tiêu theo đề bài** là tích hợp toàn bộ luồng, áp dụng các biện pháp bảo mật, giám sát bằng CloudWatch và tự động hóa việc dựng lại hệ thống bằng IaC.

**Phân công dự kiến** — A là Trần Phước Đại, B là Nguyễn Minh Trí. Mỗi thành viên **chạy trọn các bước trong tài khoản Learner Lab của mình**. Cột “Người làm” ghi người chịu trách nhiệm chính về commit và nội dung báo cáo của từng mục. Thời gian dự kiến bao gồm kiểm thử, chụp minh chứng và viết báo cáo để mỗi thành viên đạt tối thiểu 8 giờ/tuần.

| # | Công việc | Người làm | Giờ | Hoàn thành khi |
|---|---|---|---:|---|
| 1 | **Tích hợp end-to-end.** Từ EC2 qua Session Manager, chạy `nslookup app.lab.internal` và `curl -sSIL --cacert app.crt http://app.lab.internal/`. Tạo tải bằng vòng lặp `curl`. | A | 3 | DNS trả về địa chỉ IP. Phản hồi đầu có mã `301` và `Location: https://app.lab.internal:443/`. Phản hồi cuối có mã `200`. |
| 2 | **Bảo mật.** Kiểm tra SG của ALB nhận cổng 80/443 và SG của web chỉ nhận cổng 80 từ SG của ALB. Kiểm tra chứng chỉ bằng `--cacert`, rà soát khóa riêng trong Git và thử truy cập trực tiếp IP công cộng của EC2 từ bên ngoài ALB. | B | 2 | curl xác thực thành công, OpenSSL trả `Verify return code: 0 (ok)` khi dùng `-CAfile app.crt`. Lệnh `git ls-files -- '*.key' '*.pem'` không trả kết quả. Lệnh `curl -m 5 http://<IP-EC2>/` hết thời gian chờ. Báo cáo có bảng các điểm yếu còn lại. |
| 3 | **Dashboard CloudWatch.** Khai báo `RequestCount`, `TargetResponseTime` và `HealthyHostCount` trong `infra/monitoring.yaml`. Dùng dimension `LoadBalancer` cho ALB và kết hợp `LoadBalancer` với `TargetGroup` cho sức khỏe target. | A | 2 | Dashboard hiển thị số liệu sau khi tạo tải và chờ khoảng 2–3 phút. |
| 4 | **Cảnh báo CloudWatch.** Trong cùng template, đặt cảnh báo khi `HealthyHostCount` có giá trị `Minimum < 1` với chu kỳ 60 giây. Chạy `sudo systemctl stop httpd`, chờ cảnh báo rồi chạy `sudo systemctl start httpd`. | B | 1,5 | Có ảnh trạng thái **ALARM**, trạng thái **OK** sau khi khôi phục và lịch sử chuyển trạng thái. |
| 5 | **Tự động hóa.** Viết `scripts/deploy-all.sh` theo thứ tự mạng → compute → chứng chỉ → HTTPS → redirect → monitoring. Viết `scripts/cleanup.sh` và hướng dẫn triển khai, dọn dẹp trong `README.md`. | B | 2 | Chạy `deploy-all.sh` trên môi trường trống, nhận đủ Outputs mà không cần thao tác thủ công trên AWS Console. |
| 6 | **Kiểm tra khả năng tái lập.** Dọn tài nguyên theo thứ tự bên dưới, chạy lại `deploy-all.sh` từ đầu, ghi nhận Outputs và thời gian triển khai. | Cả hai | 1,5 mỗi người | Các stack và chứng chỉ thử nghiệm được xóa thành công. Hệ thống dựng lại được trong cả hai tài khoản. |
| 7 | **Minh chứng và báo cáo.** Chụp ảnh, commit mã nguồn, viết worklog Tuần 3 và hoàn thiện các mục Bảo mật, Kiểm thử và Giám sát. | Cả hai | 2 mỗi người | Có đủ ảnh trong `evidence/week3/`, commit của cả hai thành viên và worklog Tuần 3. |

**Tổng thời gian dự kiến** của Đại là **8,5 giờ**, của Trí là **9 giờ**.

### 6.1. Sản phẩm cuối tuần theo checkpoint

- Kết quả kiểm thử toàn bộ luồng từ DNS đến phản hồi HTTPS (mục 1).
- Cấu hình Security Group theo nguyên tắc tối thiểu quyền, TLS tại ALB và kết quả kiểm tra bảo mật (mục 2).
- Dashboard, alarm CloudWatch và ảnh thử nghiệm cảnh báo (mục 3, 4).
- Bộ mã triển khai và hướng dẫn dựng lại hệ thống gồm `infra/monitoring.yaml`, `scripts/deploy-all.sh`, `scripts/cleanup.sh` và `README.md` (mục 5, 6).
- Worklog Tuần 3 của từng thành viên (mục 7).

### 6.2. Nội dung bảo mật trong báo cáo

TLS kết thúc tại ALB, mã hóa lưu lượng từ máy khách đến ALB. EC2 sử dụng `LabInstanceProfile` có sẵn, không tạo thêm IAM role. Nhóm sẽ đối chiếu quyền truy cập của từng Security Group và lập bảng đánh giá ba điểm cần lưu ý gồm SG của ALB mở cổng 80/443 cho `0.0.0.0/0`, hệ thống chỉ có một EC2 và EC2 có IP công cộng.

Ứng dụng không dùng mật khẩu hoặc API key nên nhóm chưa cần triển khai Secrets Manager cho các thông tin này. Khi nhập chứng chỉ vào ACM, nhóm giữ bản khóa riêng `app.key` trên CloudShell và không đưa khóa lên Git. Trước khi kiểm thử trên EC2, mỗi thành viên chỉ sao chép chứng chỉ công khai `app.crt` tương ứng với ALB trong tài khoản của mình.

### 6.3. Rủi ro và lưu ý

- Tạo tải trước khi chụp dashboard và dự trù 2–3 phút để CloudWatch cập nhật số liệu.
- Dọn tài nguyên sau mỗi buổi thực hành để hạn chế chi phí ALB và EC2. Xóa stack `monitoring` trước, sau đó xóa stack `compute`, chứng chỉ ACM thử nghiệm và cuối cùng là stack `network`. Chờ từng stack xóa xong trước khi tiếp tục.
- Không commit `*.key` hoặc `*.pem`. Giữ nguyên ảnh chụp, không cắt hoặc chỉnh sửa, hiển thị rõ Account ID, Region và ngày giờ.

## 7. Phân công và thời gian thực hiện

Đại phụ trách **7 ảnh** và Trí phụ trách **12 ảnh**. Mục 5 ghi người phụ trách từng ảnh. Mục 8 ghi tác giả commit, kể cả khi một thành viên tải lên ảnh của cả nhóm.

| Phần | Công việc | Phụ trách | Đại (giờ ước tính) | Trí (giờ ước tính) |
|---|---|---|---:|---:|
| 0 | Chuẩn bị môi trường Learner Lab, kiểm tra region và Outputs của stack mạng | Cả hai | 1.0 | 1.0 |
| 1 | Tạo EC2, ALB và target group, kiểm tra HTTP và trạng thái target | Đại | 4.0 | — |
| 2 | Tạo chứng chỉ tự ký và nhập vào ACM | Trí | — | 2.5 |
| 3 | Cấu hình listener 443, chọn policy và kiểm tra HTTPS trên trình duyệt | Trí | — | 2.0 |
| 4 | Cấu hình chuyển hướng và kiểm tra chuỗi phản hồi 301 → 200 | Đại | 1.5 | — |
| 5 | Tạo bản ghi A Alias, kiểm tra DNS và HTTPS từ EC2 | Đại | 1.5 | — |
| 6 | Kiểm tra chứng chỉ, bắt tay TLS và thử lần lượt TLS 1.0 đến 1.3 | Trí | — | 2.5 |
| 7 | Dọn dẹp tài nguyên **(chưa thực hiện)** | Cả hai | — | — |
| – | Tổng hợp ảnh và cập nhật mã nguồn trên GitHub | Cả hai | 0.5 | 0.5 |
| | **Tổng ước tính** | | **8.5** | **8.5** |

Tại thời điểm cập nhật báo cáo, cả hai thành viên **chưa dọn tài nguyên**. Tổng giờ chỉ tính các phần đã thực hiện.

## 8. Commit và khả năng đối chiếu công việc

| Commit ngày 18/12/2026 | Tác giả trên Git | Phần việc đối chiếu |
|---|---|---|
| [`84c60f3`](https://github.com/daitran1309/alb-tls-acm/commit/84c60f3c82eaf8f069dcd6c988ed03dc94d9594c) | Tri Nguyen | Nguyễn Minh Trí phụ trách `scripts/make-cert.sh` để tạo chứng chỉ tự ký và nhập vào ACM. |
| [`f9fc889`](https://github.com/daitran1309/alb-tls-acm/commit/f9fc88997db2c8648960bd67e178a0c889e8c260) | Tri Nguyen | Thêm 19 ảnh minh chứng Tuần 2. |
| [`33389ac`](https://github.com/daitran1309/alb-tls-acm/commit/33389aca440b342b89d7a64837458a33c4ad27a1) | daitran1309 | Trần Phước Đại phụ trách và commit `infra/compute.yaml`, cập nhật 7 ảnh minh chứng và `.gitignore`. |
| [`27857e9`](https://github.com/daitran1309/alb-tls-acm/commit/27857e9f0f2076ef192df468cbac75101505d48e) | daitran1309 | Thêm báo cáo Tuần 2 và cập nhật ảnh 08b minh chứng quy tắc chuyển hướng HTTP 301. |

## 9. Khai báo sử dụng AI

| Công cụ | Nội dung hỗ trợ | Căn cứ đối chiếu |
|---|---|---|
| Claude | Lập kế hoạch và hướng dẫn các bước triển khai, kiểm thử trên AWS Learner Lab. | Cấu hình trong template, script OpenSSL và kết quả thực hành ở Mục 5. |
| OpenAI Codex | Soạn báo cáo theo rubric và mẫu Tuần 1, tổng hợp minh chứng, đối chiếu commit và ước tính thời lượng theo phân công của nhóm. | 19 ảnh minh chứng, lịch sử Git và bảng phân công của nhóm. Thời lượng cần được hai thành viên xác nhận. |

## 10. Tài liệu tham khảo

1. Huỳnh Xuân Phụng – *AWS Hands-on Project: Student Guide & Evaluation Rubric*, Mục 3 và Phụ lục A, B.
2. [Báo cáo Tuần 1 và kế hoạch triển khai](../Tuan1/week1-report.md).
3. [Template mạng](../../infra/network.yaml), [template compute](../../infra/compute.yaml) và [script tạo chứng chỉ](../../scripts/make-cert.sh).
4. AWS Documentation – [Importing certificates into AWS Certificate Manager](https://docs.aws.amazon.com/acm/latest/userguide/import-certificate.html) và [Create an HTTPS listener](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-https-listener.html).

---

## Phụ lục A – Weekly Worklog chi tiết

Ngày làm việc được suy ra từ thời điểm chụp ảnh và lịch sử Git. Giờ công là **ước tính theo từng nhiệm vụ**. Mỗi thành viên cần đối chiếu với thời gian thực tế để xác nhận mức tối thiểu 8 giờ/người/tuần theo rubric.

### Trần Phước Đại – 24110190 · Tuần 2

| Ngày | Công việc | Giờ ước tính | Dịch vụ / công cụ | Minh chứng |
|---|---|---:|---|---|
| 17/12 | Chuẩn bị môi trường Learner Lab, kiểm tra region và Outputs của stack mạng | 1.0 | CloudFormation, VPC | [Template mạng](../../infra/network.yaml) |
| 17/12 | Tạo EC2, ALB và target group, kiểm tra HTTP và trạng thái target | 4.0 | EC2, ALB | [01](./01-http-ok.png), [02](./02-target-healthy.png) |
| 18/12 | Cấu hình chuyển hướng và kiểm tra chuỗi phản hồi 301 → 200 | 1.5 | ALB, CloudShell | [08](./08-redirect-301.png), [08b](./08b-redirect-rule.png) |
| 18/12 | Tạo bản ghi A Alias, kiểm tra DNS và HTTPS từ EC2 | 1.5 | Route 53, EC2 | [09](./09-route53-record.png), [09b](./09b-route53-record-details.png), [12](./12-private-dns-https-test.png) |
| 18/12 | Tổng hợp ảnh và cập nhật mã nguồn trên GitHub | 0.5 | GitHub | `33389ac` |
| **Tổng ước tính** | | **8.5** | | |

### Nguyễn Minh Trí – 24110359 · Tuần 2

| Ngày | Công việc | Giờ ước tính | Dịch vụ / công cụ | Minh chứng |
|---|---|---:|---|---|
| 18/12 | Chuẩn bị môi trường Learner Lab, kiểm tra region và Outputs của stack mạng | 1.0 | CloudFormation, VPC | [Template mạng](../../infra/network.yaml) |
| 18/12 | Tạo chứng chỉ tự ký và nhập vào ACM | 2.5 | OpenSSL, ACM | [03](./03-openssl-cert.png), [04](./04-acm-imported.png) |
| 18/12 | Cấu hình listener 443, chọn policy và kiểm tra HTTPS trên trình duyệt | 2.0 | ALB, ACM | [05](./05-https-ok.png), [06](./06-listeners.png), [06b](./06b-security-policy.png), [07](./07-browser-certificate-warning.png) |
| 18/12 | Kiểm tra chứng chỉ, bắt tay TLS và thử lần lượt TLS 1.0 đến 1.3 | 2.5 | OpenSSL, ALB | [10a](./10a-openssl-certificate-test.png), [10b](./10b-openssl-tls-handshake.png), [11a](./11a-tls12-success.png), [11b](./11b-tls13-success.png), [11c](./11c-tls11-rejected.png), [11d](./11d-tls10-rejected.png) |
| 18/12 | Tổng hợp ảnh và cập nhật mã nguồn trên GitHub | 0.5 | GitHub | `84c60f3`, `f9fc889` |
| **Tổng ước tính** | | **8.5** | | |
