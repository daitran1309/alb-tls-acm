# Báo cáo tuần 3 – Phần Nguyễn Minh Trí

**Sinh viên:** Nguyễn Minh Trí – 24110359  
**Đề tài:** ALB TLS với AWS Certificate Manager  
**Region:** us-east-1

## 1. Kiểm tra bảo mật

### 1.1. Xác thực chứng chỉ TLS

Sử dụng chứng chỉ công khai `app.crt` để xác thực chứng chỉ tự ký của ALB. Lệnh OpenSSL kiểm tra kết nối TLS và trả về `Verify return code: 0 (ok)`. Việc này xác nhận chứng chỉ được tin cậy theo tệp CA đã cung cấp trong bài lab.

Minh chứng: [Kiểm tra chứng chỉ](02-cacert-verify-ok.png) · [Kết quả OpenSSL](02b-openssl-verify-ok.png).

### 1.2. Kiểm tra Security Group

Security Group của ALB cho phép kết nối TCP 80 và 443 từ Internet (`0.0.0.0/0`). Security Group của EC2 chỉ cho phép cổng TCP 80 từ Security Group của ALB, không cho phép truy cập HTTP trực tiếp từ Internet. Cách cấu hình này buộc truy cập web đi qua ALB.

Minh chứng: [AWS CLI](03-sg-cli.png) · [ALB Security Group](03-alb-security-group.png) · [EC2 Security Group](04a-web-security-group.png).

### 1.3. Kiểm thử truy cập trực tiếp EC2

Thử gửi HTTP đến địa chỉ IP public của EC2 từ CloudShell. Kết nối bị hết thời gian chờ, cho thấy truy cập trực tiếp từ nguồn ngoài Security Group của ALB không được cho phép.

Minh chứng: [Truy cập IP bị chặn](06-direct-ip-blocked.png).

### 1.4. Kiểm tra khóa riêng trong Git

Kiểm tra các file được Git theo dõi để đảm bảo khóa riêng không xuất hiện trong mã nguồn. Repo thiết lập `.gitignore` để loại trừ các file khóa, chứng chỉ và thông tin xác thực AWS.

Minh chứng: [Kết quả kiểm tra Git](07-git-no-keys.png).

### 1.5. Điểm yếu và lý do chấp nhận trong bài lab

| Điểm yếu | Lý do chấp nhận trong bài lab | Hạn chế và hướng cải thiện |
|---|---|---|
| ALB mở 80/443 với 0.0.0.0/0 | ALB là điểm truy cập công khai; HTTP 80 chuyển hướng sang HTTPS 443. | Có thể áp dụng AWS WAF hoặc giới hạn nguồn truy cập nếu yêu cầu nghiệp vụ cho phép. |
| EC2 có IP public | EC2 cần kết nối Internet cài Apache; không dùng NAT Gateway để giảm chi phí. Inbound chỉ nhận HTTP từ SG của ALB. | Khi triển khai thực tế, đặt máy chủ trong private subnet nếu có điều kiện. |
| Chỉ có một EC2 | Tiết kiệm credit của Learner Lab. | Có điểm lỗi đơn; cân nhắc nhiều EC2 ở các Availability Zone và Auto Scaling. |
| Chứng chỉ tự ký, private key không mã hóa bằng mật khẩu | Dùng cho domain nội bộ của bài lab; ACM yêu cầu khóa riêng không mã hóa khi import. | Cần hạn chế quyền truy cập khóa; môi trường thực tế nên dùng chứng chỉ phù hợp được CA tin cậy và quy trình quản lý khóa. |

## 2. Kiểm thử CloudWatch Alarm

### 2.1. Cấu hình Alarm

File [monitoring-alarm.yaml](../../infra/monitoring-alarm.yaml) tạo alarm `alb-tls-no-healthy-hosts`, theo dõi metric `HealthyHostCount` của ALB và target group.

| Tham số | Giá trị |
|---|---|
| Namespace | AWS/ApplicationELB |
| Metric | HealthyHostCount |
| Statistic | Minimum |
| Period | 60 giây |
| EvaluationPeriods / DatapointsToAlarm | 1 / 1 |
| Điều kiện | HealthyHostCount < 1 |
| TreatMissingData | missing |

Khi không còn target khỏe, alarm chuyển sang ALARM. Khi target khỏe trở lại, alarm chuyển về OK sau khi CloudWatch nhận và đánh giá dữ liệu mới.

Minh chứng: [Triển khai alarm](08-alarm-stack-deployed.png) · [Trạng thái OK ban đầu](09-alarm-state-ok.png).

### 2.2. Mô phỏng sự cố

Trên EC2, dừng Apache bằng lệnh:

```bash
sudo systemctl stop httpd
```

ALB health check không nhận được phản hồi phù hợp của web server. Target bị đánh giá không khỏe và CloudWatch Alarm chuyển sang ALARM.

Minh chứng: [Dừng Apache](09a-apache-stopped.png) · [Alarm phát hiện sự cố](09-alarm-in-alarm.png).

### 2.3. Khôi phục và kiểm tra lịch sử

```bash
sudo systemctl start httpd
```

Sau khi Apache khởi động lại, ALB health check thành công, website hoạt động trở lại và Alarm chuyển sang OK.

Minh chứng: [Khởi động Apache](10a-apache-started.png) · [Alarm trở về OK](10b-alarm-ok.png) · [Website được khôi phục](10c-website-recovered.png) · [Biểu đồ](11a-cloudwatch-alarm-graph.png) · [Lịch sử Alarm](11b-cloudwatch-alarm-history.png).

## 3. Script triển khai và dọn dẹp

- [deploy-all.sh](../../scripts/deploy-all.sh): tạo network, import chứng chỉ ACM, dựng compute, dashboard và alarm; lấy thông tin ALB/target group từ CloudFormation.
- [cleanup.sh](../../scripts/cleanup.sh): xóa theo thứ tự phụ thuộc monitoring → compute → ACM → network; liệt kê tài nguyên còn lại.
- [README.md](../../README.md): hướng dẫn thiết lập, triển khai, kiểm thử và dọn dẹp, có ghi rõ điều kiện cần trước khi chạy.

Kiểm tra tĩnh bằng Bash đối với nội dung hai script trên GitHub:

```text
cleanup.sh: OK
deploy-all.sh: OK
```

Kết quả trên chỉ xác nhận cú pháp shell, không xác nhận thao tác AWS đã được thực thi thành công. Template dashboard của thành viên Đại cần được bổ sung trước khi kiểm thử triển khai toàn bộ. Cần kiểm tra phạm vi chứng chỉ và kết quả xóa stack trước khi sử dụng cleanup thực tế.

### 3.1. Giải thích các điểm cần nắm khi vấn đáp

1. **Thứ tự xóa:** cần xóa compute trước vì ALB listener còn sử dụng chứng chỉ ACM và các tài nguyên compute còn phụ thuộc VPC, subnet, security group của stack network.
2. **`${ALB_ARN#*loadbalancer/}`:** cú pháp Bash loại bỏ phần đầu ARN đến chuỗi loadbalancer/, trả về tên đầy đủ dạng app/tên-alb/id dùng trong dimension CloudWatch.
3. **Minimum và ngưỡng 1:** với một EC2, giá trị 0 thể hiện không còn target khỏe; Minimum cho phép phát hiện giá trị thấp nhất trong chu kỳ đo.
4. **`--no-fail-on-empty-changeset`:** không coi việc không có thay đổi CloudFormation là lỗi khi triển khai lại.
5. **Chứng chỉ trước compute:** listener HTTPS của ALB cần ARN chứng chỉ ACM khi được tạo.

## 4. Liên kết commit và nội dung cần bổ sung

- Commit minh chứng và code của Trí: [734da45](https://github.com/daitran1309/alb-tls-acm/commit/734da451409ff98fd26537e2ebfe7a5b4d8be12c).
- [Credit trước thực hiện](00-budget-before.png). Ảnh `12-budget-after.png` hiện có được chụp trước lần dọn dẹp cuối nên chưa thay thế minh chứng credit sau cleanup.
- Phần dùng chung: bổ sung kết quả dựng lại, dọn lần 1, dọn lần cuối, credit sau khi kết thúc lab, thời gian thực tế và link commit tương ứng.
- Worklog cá nhân: sinh viên bổ sung giờ bắt đầu và kết thúc thực tế, cùng tên công cụ AI đúng như khai báo trên hệ thống. Không tự ước lượng hoặc điền kết quả chưa thực hiện.

Tài liệu này chỉ ghi phần Trí phụ trách; phần tích hợp end-to-end, Dashboard và tổng hợp báo cáo nhóm sẽ được ghép cùng phần của Đại.
