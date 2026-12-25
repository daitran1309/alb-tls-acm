# Báo cáo Tuần 3: Managing TLS Certificates for an ALB with AWS Certificate Manager

## Thông tin chung

| Mục | Nội dung |
|---|---|
| **Môn học / Lớp** | Cloud Computing – Đợt 2, HK1 2026–2027 |
| **Nhóm đề tài** | Security & Compliance |
| **Sinh viên 1** | Trần Phước Đại – `24110190` |
| **Sinh viên 2** | Nguyễn Minh Trí – `24110359` |
| **Giảng viên hướng dẫn** | Huỳnh Xuân Phụng |
| **Thời gian** | Tuần 3/4 · Ngày thực hành trên AWS 25/12/2026 |
| **GitHub Repository** | [daitran1309/alb-tls-acm](https://github.com/daitran1309/alb-tls-acm) |
| **AWS Learner Lab** | Đại – `3814-9217-8085` · Trí – `7498-7024-4811` · Region `us-east-1` (N. Virginia) |

---

## 1. Mục tiêu và phạm vi (Introduction)

Ở Tuần 2, nhóm dùng `curl -k` để kiểm tra HTTPS nên chưa xác thực danh tính máy chủ. Trong Tuần 3, nhóm tập trung vào ba câu hỏi. Máy khách có xác thực được `app.lab.internal` bằng chứng chỉ đã nhập vào ACM không? CloudWatch có phát hiện khi Apache ngừng phục vụ không? Sau khi xóa và dựng lại hạ tầng, người dùng có tiếp tục truy cập được bằng cùng tên miền không?

| Mục tiêu Tuần 3 | Kết quả | Minh chứng chính |
|---|---|---|
| Tích hợp DNS, HTTP và HTTPS | Máy khách phân giải được tên nội bộ, nhận chuyển hướng `301` rồi nhận `200` qua HTTPS với chứng chỉ được chỉ định. | [Kiểm thử từ EC2](./01-e2e-dns-301-200.png) |
| Kiểm tra bảo mật | OpenSSL trả mã xác thực `0`. Kết nối trực tiếp đến cổng 80 của EC2 từ CloudShell hết thời gian chờ. | [Xác thực TLS](./02b-openssl-verify-ok.png) · [Kiểm thử truy cập trực tiếp](./06-direct-ip-blocked.png) |
| Giám sát và phát hiện sự cố | Cả 300 yêu cầu HTTPS đều nhận mã `200`. Khi dừng và khởi động lại Apache, CloudWatch ghi nhận chuỗi `OK → ALARM → OK`. | [Kết quả tạo tải](./08b-traffic-generation.png) · [Lịch sử Alarm](./11b-cloudwatch-alarm-history.png) |
| Tự động hóa và tái lập | Dựng lại hệ thống trong **7 phút 07 giây**. Sau lần dọn cuối, cả 9 truy vấn kiểm tra tài nguyên đều trả về 0. | [Kết quả dựng lại](./13-rebuild-outputs.png) · [Kiểm tra sau dọn dẹp](./14b-final-verification.png) |

Hai thành viên dùng hai tài khoản Learner Lab riêng. Phần bảo mật và lịch sử cảnh báo lấy từ lần thử của Trí. Phần tích hợp, tải, Dashboard và chu trình dọn dẹp – dựng lại sử dụng minh chứng của Đại. Các mốc giờ trong báo cáo dùng giờ Việt Nam (UTC+7), trừ khi có ghi chú khác.

## 2. Kiến trúc và lựa chọn dịch vụ (Architecture & Design)

### 2.1. Luồng truy cập và giám sát

```mermaid
flowchart TB
    C["Máy khách trong VPC"] -->|Tra cứu app.lab.internal| D["Route 53 · Private Hosted Zone"]
    D -->|Trả địa chỉ của ALB| C
    subgraph ALB["Application Load Balancer · hai AZ"]
        H["Listener HTTP 80"]
        S["Listener HTTPS 443 · kết thúc TLS"]
    end
    C -->|HTTP| H
    H -->|301 và Location| C
    C -->|HTTPS| S
    M["ACM · chứng chỉ app.lab.internal"] -.-> S
    S -->|HTTP 80| T["Target group"]
    T --> E["EC2 · Apache"]
    ALB -.-> CW["CloudWatch · AWS/ApplicationELB"]
    CW --> B["Dashboard · ba biểu đồ"]
    CW --> A["Alarm · HealthyHostCount dưới 1"]
```

Trong bài thử, nhóm dùng Session Manager để chạy lệnh từ chính EC2 đang phục vụ trang web. Máy này vừa đóng vai trò máy khách trong VPC, vừa là target của ALB. Nhóm đối chiếu hostname trong trang HTML với hostname của EC2 để xác định máy đã xử lý yêu cầu.

### 2.2. Các quyết định thiết kế

| Thành phần | Lựa chọn và lý do |
|---|---|
| Route 53 và VPC | Bản ghi A Alias trong private zone `lab.internal` giữ nguyên tên truy cập dù địa chỉ ALB thay đổi sau khi dựng lại. ALB vẫn là `internet-facing`. |
| ALB và ACM | Listener 80 chuyển hướng sang 443. Listener 443 dùng chứng chỉ tự ký nhập vào ACM và policy `ELBSecurityPolicy-TLS13-1-2-2021-06`. Nhóm quản lý chứng chỉ ở ALB, không phải cài khóa riêng trên Apache. |
| EC2 và target group | Một EC2 `t3.micro` chạy Apache trên Amazon Linux 2023 giúp tiết kiệm credit. ALB kiểm tra đường dẫn `/` trên cổng 80. Cấu hình một target cho phép quan sát trực tiếp tác động khi Apache dừng. |
| CloudWatch | Dashboard cho biết lưu lượng, thời gian phản hồi và số target khỏe. Alarm theo dõi riêng tình huống không còn target khỏe. |
| CloudFormation và Bash | Nhóm tách mạng, tầng ứng dụng, Dashboard và Alarm thành bốn stack để từng thành viên có thể cập nhật phần mình phụ trách. Script truyền thông tin tài nguyên giữa các stack. |

## 3. Triển khai hạ tầng và khả năng tái lập (Implementation & Automation)

### 3.1. Kiểm tra hạ tầng trước khi tích hợp

Đại kiểm tra [stack compute và trang web](./01b-target-healthy.png). Trí kiểm tra [trạng thái các stack](./01-cfn-stacks-status.png) và [target group](./02-alb-target-health.png). Cả hai môi trường đều có target `healthy` trước khi thử nghiệm. Máy của Đại trả về hostname chứa `10-0-1-99`, máy của Trí trả về `10-0-1-157`.

### 3.2. Trình tự dựng lại bằng script

| Bước | Thành phần | Đầu ra dùng cho bước sau |
|---|---|---|
| 1 | [network.yaml](../../infra/network.yaml) | Stack `alb-tls-network` cung cấp VPC, hai subnet, hai Security Group và ID của private zone. |
| 2 | [make-cert.sh](../../scripts/make-cert.sh) | OpenSSL tạo chứng chỉ RSA 2048 bit, SAN `app.lab.internal`, thời hạn 365 ngày. Sau khi import vào ACM, script lấy `CertificateArn`. |
| 3 | [compute.yaml](../../infra/compute.yaml) | Stack `alb-tls-compute` nhận các giá trị từ hai bước trước và `EnableRedirect=true`. Stack tạo EC2, ALB, target group, hai listener và bản ghi Alias. |
| 4 | [monitoring-dashboard.yaml](../../infra/monitoring-dashboard.yaml) | Stack `alb-tls-dashboard` tạo ba biểu đồ cho ALB và target group vừa tạo. |
| 5 | [monitoring-alarm.yaml](../../infra/monitoring-alarm.yaml) | Stack `alb-tls-alarm` tạo cảnh báo `alb-tls-no-healthy-hosts` theo cùng ALB và target group. |

[deploy-all.sh](../../scripts/deploy-all.sh) lấy ARN của ALB và target group từ CloudFormation rồi tách các phần `app/…` và `targetgroup/…` làm dimension cho CloudWatch. Nhờ vậy, lần dựng mới không phụ thuộc vào ID được ghi lại ở Tuần 2.

Từ thư mục gốc của repository trong CloudShell, có thể kiểm tra cú pháp và triển khai theo [README](../../README.md). Ví dụ dưới đây sử dụng MSSV của Đại.

```bash
export AWS_DEFAULT_REGION=us-east-1
OWNER=24110190
bash -n scripts/deploy-all.sh &&
  bash -n scripts/make-cert.sh &&
  bash -n scripts/cleanup.sh &&
  bash scripts/deploy-all.sh "$OWNER"
```

Trong lần thực hành, nhóm đặt cả bốn file YAML và ba script trong cùng một thư mục CloudShell nên dùng `INFRA=. SCRIPTS=. bash deploy-all.sh "$OWNER"`. Hai cách gọi tương ứng với hai cách bố trí file. Nếu lần triển khai trước đã import chứng chỉ và chưa xóa, cần kiểm tra ARN trước khi truyền lại qua biến `CERT_ARN` để tránh tạo thêm chứng chỉ.

### 3.3. Điều kiện xác nhận triển khai thành công

Script kiểm tra target tối đa 30 lần, cách nhau 10 giây. Nếu sau 30 lần target vẫn chưa `healthy`, script vẫn in kết quả và chạy tiếp. Phần kiểm tra nhanh cuối script dùng `curl -k` và cho phép tiếp tục khi curl gặp lỗi. Vì vậy, nhóm đối chiếu thêm trạng thái target, phản hồi HTTP và kết quả xác thực chứng chỉ từ EC2 ở Mục 5.4 trước khi kết luận hệ thống đã hoạt động.

## 4. Bảo mật và tuân thủ Learner Lab (Security & Lab Compliance)

### 4.1. Kiểm soát truy cập, mã hóa và khóa riêng

| Hạng mục | Cách kiểm tra và kết quả |
|---|---|
| IAM | EC2 dùng `LabInstanceProfile` có sẵn. Nhóm kết nối bằng Session Manager, không tạo thêm IAM user, group hoặc role trong template. |
| Security Group của ALB | [Inbound rules của ALB](./03-alb-security-group.png) cho phép TCP 80 và 443 từ `0.0.0.0/0`. |
| Security Group của web server | [Inbound rules của EC2](./04a-web-security-group.png) chỉ cho phép TCP 80 từ SG của ALB. [Kết quả AWS CLI](./03-sg-cli.png) cho thấy nguồn là SG `sg-03b9ba614f21b4e70` trong Lab của Trí. |
| Truy cập trực tiếp | Từ CloudShell, Trí chạy `curl -m 5` tới IP công cộng của EC2. [Kết nối hết thời gian chờ](./06-direct-ip-blocked.png) sau khoảng 5 giây (`5002 ms`) với mã thoát `28`. Kết quả này phù hợp với quy tắc inbound của EC2. Yêu cầu đi qua ALB vẫn nhận được phản hồi. |
| Xác thực máy chủ | Trí dùng [curl với chứng chỉ công khai](./02-cacert-verify-ok.png) và nhận `HTTP/2 200`. [OpenSSL](./02b-openssl-verify-ok.png) trả `Verify return code: 0 (ok)` với `-CAfile /tmp/app.crt`. Máy khách chỉ tin cậy chứng chỉ tự ký khi đã được cấu hình phù hợp. |
| Quản lý khóa | [Kiểm tra Git](./07-git-no-keys.png) không phát hiện file `.key` hoặc `.pem` được theo dõi. [Quy tắc loại trừ](../../.gitignore) bao gồm khóa riêng và file thông tin xác thực. EC2 chỉ cần bản chứng chỉ công khai để chạy thử. |

### 4.2. Điểm yếu và hướng cải thiện

| Điểm cần lưu ý | Ảnh hưởng và lý do chấp nhận trong Lab | Hướng cải thiện |
|---|---|---|
| ALB công khai, EC2 có IP công cộng | ALB phục vụ truy cập web. EC2 cần tải Apache qua Internet và nhóm hạn chế chi phí NAT Gateway. | Giới hạn nguồn truy cập nếu chỉ phục vụ nội bộ. Cân nhắc đặt EC2 trong private subnet khi có phương án truy cập ra ngoài. |
| Chỉ có một EC2 | Dù ALB dùng hai AZ, khi Apache dừng thì không có target khác nhận yêu cầu. | Bổ sung target ở AZ thứ hai và kiểm thử chuyển tải khi một máy lỗi. |
| TLS kết thúc tại ALB | Đoạn từ ALB đến EC2 dùng HTTP 80. Security Group giới hạn nguồn nhưng dữ liệu trên đoạn này chưa được mã hóa. | Cấu hình HTTPS cho target group nếu cần mã hóa cả đường truyền nội bộ. |
| Chứng chỉ tự ký và khóa riêng không có mật khẩu | Máy khách cần bản chứng chỉ tin cậy. File khóa dùng để import ACM cần được bảo vệ trong CloudShell. | Giới hạn quyền đọc, quản lý vòng đời khóa và theo dõi hạn chứng chỉ. Chọn CA phù hợp nếu triển khai ngoài Lab. |

## 5. Minh chứng triển khai, kiểm thử và giám sát (Evidence)

### 5.1. Kiểm thử toàn bộ luồng truy cập

Từ phiên Session Manager trên EC2, nhóm dùng chứng chỉ công khai của đúng tài khoản Lab. Trong lần thử đầu của Đại, file này nằm trong thư mục làm việc.

```bash
nslookup app.lab.internal
curl -sSIL --cacert app.crt http://app.lab.internal/
curl -sS --cacert app.crt https://app.lab.internal/
openssl s_client -connect app.lab.internal:443 -servername app.lab.internal \
  -CAfile app.crt </dev/null
```

![Hình 1 – EC2 phân giải tên miền nội bộ, nhận mã 301 và 200, xác thực chứng chỉ thành công](./01-e2e-dns-301-200.png)

Máy chủ DNS `10.0.0.2` trả về hai địa chỉ `18.210.97.70` và `54.208.1.216`. Yêu cầu đầu tiên nhận `HTTP/1.1 301 Moved Permanently` kèm `Location: https://app.lab.internal:443/`. Khi curl theo địa chỉ mới, máy khách nhận `HTTP/2 200` từ ALB. ALB chuyển tiếp yêu cầu tới Apache qua HTTP cổng 80. Lệnh GET qua HTTPS trả về trang chứa `ip-10-0-1-99.ec2.internal`. Kết quả này xác nhận tên miền, quy tắc chuyển hướng và web server cùng hoạt động trong một lần thử.

### 5.2. Tạo tải và phân tích CloudWatch Dashboard

Đại gửi lần lượt **300 yêu cầu HTTPS** tới `app.lab.internal`, nghỉ 0,5 giây sau mỗi lượt và đếm số phản hồi có mã `200`. [Nhật ký tạo tải](./08b-traffic-generation.png) ghi nhận 300 lượt thành công, 0 lượt lỗi từ 20:46:23 đến 20:48:58. Trong 155 giây, tốc độ trung bình đạt **1,94 yêu cầu/giây**. Đây là phép thử tạo lưu lượng để kiểm tra giám sát. Nhóm chưa đo giới hạn chịu tải đồng thời.

[Stack Dashboard](./08a-dashboard-stack.png) hoàn tất với trạng thái `CREATE_COMPLETE`. Nhóm chọn khoảng hiển thị một giờ để xem các chỉ số trước và trong đợt tạo tải. Ba biểu đồ dùng namespace `AWS/ApplicationELB` và chu kỳ 60 giây.

![Hình 2 – CloudWatch Dashboard hiển thị lưu lượng, thời gian phản hồi và số target khỏe](./08-dashboard.png)

| Chỉ số | Thống kê và dimension | Nhận xét từ biểu đồ |
|---|---|---|
| `RequestCount` | Sum · `LoadBalancer` | Đỉnh khoảng 116 yêu cầu/phút. Dashboard cộng số lượt trong từng phút, còn nhật ký phía máy khách tổng hợp cả 155 giây. |
| `TargetResponseTime` | Average · `LoadBalancer` | Trong khoảng tạo tải, các giá trị trung bình trên biểu đồ đều dưới 1 ms. Đỉnh khoảng 8,1 ms xuất hiện **trước** đợt thử. Chỉ số đo từ lúc ALB gửi yêu cầu tới target đến khi target bắt đầu trả header, chưa bao gồm toàn bộ thời gian phía máy khách. |
| `HealthyHostCount` | Minimum · `LoadBalancer` và `TargetGroup` | Giá trị thấp nhất giữ ở 1 trong thời gian tạo tải. Không có dấu hiệu target mất trạng thái khỏe trong khoảng này. |

### 5.3. Mô phỏng sự cố và kiểm tra CloudWatch Alarm

Trí [triển khai stack Alarm](./08-alarm-stack-deployed.png) và kiểm tra [trạng thái OK ban đầu](./09-alarm-state-ok.png). Alarm `alb-tls-no-healthy-hosts` chuyển sang `ALARM` khi giá trị nhỏ nhất của `HealthyHostCount` dưới 1 trong một chu kỳ 60 giây (`DatapointsToAlarm=1`, `EvaluationPeriods=1`). Template đặt `TreatMissingData=missing`. Nhóm kiểm tra trạng thái và lịch sử trên CloudWatch, chưa cấu hình gửi thông báo qua SNS.

| Bước thử trên tài khoản Trí | Kết quả thực tế | Minh chứng |
|---|---|---|
| Tạo Alarm | Tạo lúc 14:16:52, chuyển từ `INSUFFICIENT_DATA` sang `OK` lúc 14:17:30. | [Lịch sử khởi tạo](./11b-cloudwatch-alarm-history.png) |
| Dừng dịch vụ bằng `sudo systemctl stop httpd` | Apache báo `inactive`. Số target khỏe giảm xuống 0. Alarm chuyển sang `ALARM` lúc 14:24:30. | [Dừng Apache](./09a-apache-stopped.png) · [ALARM](./09-alarm-in-alarm.png) |
| Khôi phục dịch vụ bằng `sudo systemctl start httpd` | Apache báo `active`. Số target khỏe trở lại 1 và Alarm về `OK` lúc 14:30:30. | [Khởi động Apache](./10a-apache-started.png) · [OK](./10b-alarm-ok.png) · [Biểu đồ](./11a-cloudwatch-alarm-graph.png) |
| Kiểm tra lại website | Lúc 14:31:45, truy cập DNS của ALB bằng `curl -skL -i` nhận `301` rồi `200` và trang demo của máy `10.0.1.157`. Lệnh này kiểm tra khả năng phục vụ, còn kết quả xác thực chứng chỉ nằm ở Mục 4.1. | [Phản hồi sau phục hồi](./10c-website-recovered.png) |

![Hình 3 – Lịch sử Alarm trên tài khoản Trí, thời gian hiển thị theo UTC](./11b-cloudwatch-alarm-history.png)

Lịch sử của Trí cho thấy Alarm duy trì trạng thái `ALARM` trong **6 phút**. Thời điểm chuyển trạng thái phản ánh lúc CloudWatch đánh giá dữ liệu. Để đo chính xác thời gian gián đoạn phía người dùng, cần ghi kết quả truy cập liên tục trong suốt lần thử.

Đại cũng thực hiện phép thử trong tài khoản cá nhân. Nhật ký buổi lab ghi nhận Apache dừng lúc 21:33:38 và Alarm chuyển sang `ALARM` lúc 21:37:33, sau **3 phút 55 giây**. Apache khởi động lại lúc 21:48:11 và Alarm về `OK` lúc 21:53:33, sau **5 phút 22 giây**. Tổng thời gian ở trạng thái `ALARM` là **16 phút**. Các ảnh Alarm trong thư mục minh chứng của nhóm thuộc lần thử của Trí.

### 5.4. Dọn dẹp, dựng lại và kiểm tra sau triển khai

Trước khi xóa, Đại đối chiếu [bốn stack, tham số Owner và ARN chứng chỉ](./12a-before-cleanup.png). [cleanup.sh](../../scripts/cleanup.sh) xóa lần lượt Alarm, Dashboard, compute, chứng chỉ ACM rồi network. Xóa stack compute trước sẽ gỡ listener đang dùng chứng chỉ và giải phóng các tài nguyên phụ thuộc vào VPC. Khi đó nhóm có thể xóa chứng chỉ và stack network.

| Lần chạy trong Lab của Đại | Thời lượng | Kết quả và minh chứng |
|---|---:|---|
| Dọn lần đầu | 5 phút 43 giây | Từ 22:01:47 đến 22:07:30. [Các mục kiểm tra cuối script đều trống](./12-cleanup-1.png). |
| Dựng lại | **7 phút 07 giây** | [Bắt đầu lúc 22:09:24](./13a-rebuild-start.png). [Nhật ký triển khai bốn stack](./13b-rebuild-stacks.png) ghi nhận target `healthy`. [Kết thúc lúc 22:16:31](./13-rebuild-outputs.png) với mã thoát 0, HTTP 301 và trang demo. |
| Dọn lần cuối | 5 phút 44 giây | [Thời lượng đo từ khi gọi script](./14-cleanup-final.png) không tính bước xác nhận tài khoản và chứng chỉ trước đó. Quá trình kết thúc lúc 22:43:02. |

Nhóm dùng tên miền nội bộ làm điểm kiểm tra cố định vì địa chỉ hạ tầng thay đổi sau mỗi lần dựng.

| Thuộc tính | Trước khi xóa | Sau khi dựng lại |
|---|---|---|
| Tên miền ứng dụng | `app.lab.internal` | `app.lab.internal` |
| Địa chỉ IPv4 riêng của EC2 | `10.0.1.99` | `10.0.1.232` |
| Hai địa chỉ DNS trả về | `18.210.97.70` và `54.208.1.216` | `54.237.154.77` và `98.87.27.119` |
| Phản hồi ứng dụng | `301 → 200`, hostname kết thúc bằng `1-99.ec2.internal` | `301 → 200`, hostname kết thúc bằng `1-232.ec2.internal` |

![Hình 4 – Xác thực tên miền và đối chiếu hai dấu vân tay SHA-256 sau khi dựng lại](./13c-rebuild-e2e.png)

Đại đối chiếu dấu vân tay SHA-256 của chứng chỉ do ALB trả về với bản lấy trực tiếp từ ACM theo ARN của stack compute. Hai giá trị trùng nhau. Với chứng chỉ đã đối chiếu, `openssl s_client` dùng `-verify_hostname app.lab.internal` và `-CAfile app-new.crt` trả mã `0 (ok)`. Kiểm tra sau đó cho thấy [Dashboard có đủ ba biểu đồ, Alarm ở trạng thái OK và target mới healthy](./13d-rebuild-monitoring.png).

**Giới hạn của script dọn dẹp.** Script tìm chứng chỉ theo tên miền, chưa lọc theo `Owner`. Nếu thao tác chờ xóa stack gặp lỗi, script có thể in cảnh báo rồi tiếp tục. Trước lần dọn cuối, Đại kiểm tra tài khoản và đối chiếu ARN của chứng chỉ với stack compute. Sau đó nhóm chạy thêm các truy vấn độc lập.

![Hình 5 – Chín truy vấn kiểm tra sau lần dọn cuối trên tài khoản Đại](./14b-final-verification.png)

Lúc 22:45:59, kết quả bằng 0 cho các stack `alb-tls`, EC2 đang chạy, load balancer, target group, chứng chỉ `app.lab.internal`, VPC có tag dự án, zone `lab.internal`, Dashboard và Alarm của dự án. Kết luận giới hạn trong các truy vấn đã thực hiện.

### 5.5. Theo dõi ngân sách

| Tài khoản | Credit đã dùng lúc đầu | Credit đã dùng ở lần chụp sau | Phạm vi đối chiếu |
|---|---:|---:|---|
| Đại | [6,60/50 USD](./00-dai-budget-before.png) | [6,60/50 USD](./15-budget-after.png) | Ảnh sau được chụp khi đã hoàn tất kiểm tra dọn dẹp. |
| Trí | [5,80/50 USD](./00-budget-before.png) | [5,80/50 USD](./12-budget-after.png) | Theo [báo cáo của Trí](./bao-cao-phan-tri.md), ảnh sau được chụp trước lần dọn cuối. Trí đã xác nhận dọn tài nguyên. |

Các số trên là chi tiêu tích lũy mà Learner Lab hiển thị tại thời điểm chụp. Vì dữ liệu ngân sách cập nhật theo đợt, mức hiển thị giữ nguyên chưa đủ để kết luận chi phí buổi thực hành bằng 0. Nhóm sẽ kiểm tra chi phí theo dịch vụ và tag `Project`, `Owner` trong Tuần 4.

### 5.6. Vấn đề phát sinh và cách xử lý

| Tình huống | Xử lý và bài học |
|---|---|
| Trí gặp `Permission denied` khi tạo `app.crt` trong phiên Session Manager. | Chuyển sang `/tmp`, tạo lại file chứng chỉ công khai và dùng đường dẫn tuyệt đối `/tmp/app.crt`. [Kết quả curl](./02-cacert-verify-ok.png) xác nhận HTTPS hoạt động. |
| Sau khi dựng lại, OpenSSL trên EC2 của Đại không đọc được bản chứng chỉ đã dán thủ công. | Lấy lại chứng chỉ từ listener 443, lưu thành `app-new.crt` và đối chiếu với ACM qua một đường độc lập trước khi dùng làm bản tin cậy. [Kết quả](./13c-rebuild-e2e.png) cho thấy hai dấu vân tay giống nhau và tên miền được xác thực. |

---

## 6. Kế hoạch Tuần 4

**Mục tiêu theo đề bài** là kiểm thử tổng thể, tối ưu và báo cáo chi phí, dọn dẹp tài nguyên, hoàn thiện báo cáo, sơ đồ kiến trúc, video demo và hồ sơ nộp.

**Phân công dự kiến** dùng ký hiệu A cho Trần Phước Đại và B cho Nguyễn Minh Trí. Mỗi thành viên **chạy trọn các bước trên AWS trong tài khoản của mình**. Cột “Người làm” chỉ người chịu trách nhiệm chính về commit và nội dung báo cáo của mục đó. Với các mục 1, 6, 7, 8, 9 và 10, số giờ trong bảng tính cho mỗi người.

| # | Công việc | Người làm | Giờ | Hoàn thành khi |
|---|---|---|---:|---|
| 1 | **Dựng lại hệ thống** bằng `deploy-all.sh` để phục vụ kiểm thử, chụp chi phí và quay demo. | Cả hai | 1 | Script in ra ALB DNS, target ở trạng thái `healthy` và `curl` nhận `301` rồi `200`. |
| 2 | **Kiểm thử tải và độ trễ** bằng `ab` hoặc vòng lặp `curl -w` qua HTTPS từ EC2. Đối chiếu với `TargetResponseTime` và `RequestCount` trên CloudWatch. Thử dừng `httpd` để kiểm tra ALB có trả `503` khi không còn target khỏe hay không, ghi lại mã HTTP thực tế rồi khởi động lại dịch vụ. | A | 2 | Có bảng kết quả đo gồm số yêu cầu, thời gian phản hồi trung bình, tỉ lệ lỗi và nhận xét. Ảnh CloudWatch thể hiện đúng khoảng thời gian đo. |
| 3 | **Kiểm thử TLS chuyên sâu** bằng `openssl s_client` theo từng phiên bản TLS 1.0, 1.1, 1.2 và 1.3. Liệt kê cipher bằng `nmap --script ssl-enum-ciphers` trên ALB của nhóm, đọc thông tin chứng chỉ (subject, SAN, thời hạn hiệu lực) và kiểm tra bằng `--cacert`. | B | 2 | Có bảng phiên bản TLS và cipher được chấp nhận hoặc từ chối, kèm giải thích dựa trên policy `ELBSecurityPolicy-TLS13-1-2-2021-06`. |
| 4 | **Chi phí** gồm ảnh Cost Explorer theo dịch vụ và theo tag `Project`, ảnh số dư credit trước và sau, bảng ước tính chi phí ALB, EC2, Route 53, ACM và các biện pháp tối ưu đã áp dụng. | B | 1.5 | Có ảnh Cost Explorer và bảng chi phí kèm phân tích ngắn, nêu rõ thời điểm chụp và độ trễ cập nhật dữ liệu. |
| 5 | **Vẽ sơ đồ kiến trúc cuối** bằng draw.io với biểu tượng AWS cho VPC, 2 AZ, ALB, EC2, ACM, Route 53 private zone, CloudWatch và Internet Gateway. | A | 1.5 | Có file `.png` và `.drawio` trong `docs/`. Từng thành phần trên sơ đồ khớp với cấu hình đã triển khai trên AWS Console. |
| 6 | **Quay video demo** tối đa 10 phút. Cả hai cùng xuất hiện và trình bày kiến trúc, chuỗi `301` rồi `200`, cảnh báo trình duyệt, kiểm tra TLS, Dashboard, thử Alarm và chi phí. | Cả hai | 2 | Video ghi lại hệ thống chạy thật, dài không quá 10 phút và mỗi người trình bày một phần. |
| 7 | **Dọn dẹp cuối** bằng `cleanup.sh` theo thứ tự Alarm → Dashboard → compute → ACM → network. Chụp kết quả rồi chọn **End Lab**. | Cả hai | 1 | Kết quả kiểm tra cuối script không còn stack `alb-tls`, ALB, EC2 hay chứng chỉ của dự án. Ảnh có Account ID, region và giờ. |
| 8 | **Viết báo cáo cuối** bằng lời của nhóm, định dạng PDF hoặc DOCX, dài 15 đến 30 trang theo 9 mục của đề bài. A viết mục 1, 2, 3, 6. B viết mục 4, 5, 7 và bảng so sánh chứng chỉ public với chứng chỉ import. | Cả hai | 3 | Báo cáo đủ 9 mục, số liệu khớp ảnh minh chứng và có liên kết đến các commit. |
| 9 | **Hoàn thiện hồ sơ nộp** gồm Phụ lục A (worklog 4 tuần), Phụ lục B (khai báo AI), bảng đóng góp và chữ ký, README đầy đủ. Rà soát danh sách kiểm tra cuối đề bài và đặt tên thư mục `P647_24110190_24110359`. | Cả hai | 1 | Gói nộp đủ 8 hạng mục. Kho Git sạch, không có khóa riêng hay thông tin xác thực. |
| 10 | **Ôn vấn đáp** bằng cách đọc toàn bộ mã nguồn, script, báo cáo và ảnh, kể cả phần của thành viên còn lại. Mỗi người tự trả lời được “làm gì, làm thế nào, vì sao”. | Cả hai | 1.5 | Giải thích được từng cấu hình trong `network.yaml`, `compute.yaml`, `monitoring-*.yaml`, `deploy-all.sh` và `cleanup.sh` mà không cần tra cứu. |

**Tổng thời gian dự kiến khoảng 13 giờ mỗi người**, đã gồm viết báo cáo và ôn vấn đáp. Yêu cầu tối thiểu là 8 giờ/tuần. Worklog phải ghi **giờ thực tế**, không điền số giờ ước lượng.

**Sản phẩm cuối tuần theo checkpoint của đề bài**

- Kết quả kiểm thử và phân tích (mục 2, 3).
- Báo cáo chi phí và bằng chứng dọn dẹp (mục 4, 7).
- Báo cáo cuối, video demo, khai báo AI (mục 6, 8, 9).
- Worklog tuần 4.

**Gợi ý thứ tự làm**

1. **Thực hiện trong một buổi lab duy nhất** (mục 1, 2, 3, 4, 6). Dựng lại hệ thống, kiểm thử, chụp chi phí và quay demo trong cùng một buổi để tránh dựng lại nhiều lần và có thể xóa private zone trong vòng 12 giờ kể từ khi tạo.
2. **Dọn dẹp ngay sau buổi lab** (mục 7), không để tài nguyên chạy qua đêm.
3. **Hoàn thiện các phần còn lại** (mục 5, 8, 9, 10). Vẽ sơ đồ, viết báo cáo, đóng gói hồ sơ và ôn vấn đáp sau khi đã dọn tài nguyên. Các bước này không cần hệ thống AWS đang chạy.

## 7. Phân công và phân bổ thời gian

Đại phụ trách **16 ảnh** về tích hợp, Dashboard, dựng lại hệ thống và dọn dẹp. Trí phụ trách **20 ảnh** về bảo mật, Alarm và kiểm tra hạ tầng. Mục 8 liệt kê các commit tương ứng của hai thành viên.

| Phần | Công việc | Phụ trách | Đại (giờ) | Trí (giờ) |
|---|---|---|---:|---:|
| 0 | Chuẩn bị Learner Lab, kiểm tra ngân sách và hạ tầng ban đầu | Cả hai | 0.5 | 0.5 |
| 1 | Kiểm thử DNS, chuyển hướng HTTP và xác thực HTTPS từ EC2 | Đại | 1.0 | — |
| 2 | Kiểm tra TLS, Security Group, truy cập trực tiếp EC2 và khóa riêng trong Git | Trí | — | 1.5 |
| 3 | Cấu hình Dashboard, tạo 300 yêu cầu HTTPS và phân tích ba biểu đồ | Đại | 2.0 | — |
| 4 | Cấu hình Alarm và kiểm thử quá trình phát hiện sự cố, phục hồi Apache | Cả hai | 0.5 | 1.5 |
| 5 | Chuẩn bị script triển khai, dọn dẹp và hướng dẫn sử dụng | Trí | — | 2.5 |
| 6 | Dọn lần đầu, dựng lại hệ thống và kiểm thử chứng chỉ mới, DNS, Dashboard, Alarm | Đại | 1.5 | — |
| 7 | Theo dõi ngân sách và dọn tài nguyên trong từng tài khoản | Cả hai | 0.5 | 0.5 |
| 8 | Tổng hợp minh chứng, commit, lập worklog và viết báo cáo | Cả hai | 2.0 | 1.5 |
| | **Tổng giờ phân bổ** | | **8.0** | **8.0** |

## 8. Commit và khả năng đối chiếu công việc

| Commit ngày 25/12/2026 | Tác giả trên Git | Nội dung |
|---|---|---|
| [`734da45`](https://github.com/daitran1309/alb-tls-acm/commit/734da451409ff98fd26537e2ebfe7a5b4d8be12c) | Tri Nguyen | Bổ sung `monitoring-alarm.yaml`, `deploy-all.sh`, `cleanup.sh` và 20 ảnh minh chứng. |
| [`b9105db`](https://github.com/daitran1309/alb-tls-acm/commit/b9105dbbddf9cbc044fe0f0b516e98648eb39a57) | nguyenminhtri15022006-art | Cập nhật hướng dẫn triển khai và báo cáo về bảo mật, Alarm và script. |
| [`13e7b04`](https://github.com/daitran1309/alb-tls-acm/commit/13e7b042a810e36be0a664a90165147a4082d8d6) | daitran1309 | Kiểm tra hạ tầng ban đầu và luồng DNS → HTTP → HTTPS. |
| [`2ed848b`](https://github.com/daitran1309/alb-tls-acm/commit/2ed848b2e93548c55676043d342676c264295dc3) | daitran1309 | Bổ sung `monitoring-dashboard.yaml` và 3 ảnh triển khai, tạo tải, giám sát. |
| [`172f43d`](https://github.com/daitran1309/alb-tls-acm/commit/172f43d7fe463f54376e9378d846583cb331bcdb) | daitran1309 | Bổ sung 11 ảnh về ngân sách, dựng lại hệ thống và hai lần dọn dẹp. |

Trí đã commit báo cáo cá nhân trước khi Đại bổ sung template Dashboard. Nhóm ghi nhận kết quả ở Mục 5.4 sau khi có đủ bốn template và ba script. Có thể đối chiếu các lần cập nhật báo cáo nhóm trong [lịch sử báo cáo Tuần 3](https://github.com/daitran1309/alb-tls-acm/commits/main/docs/tuan03/week3-report.md).

## 9. Khai báo sử dụng AI

| Hạng mục | Công cụ | Nội dung yêu cầu | Cách kiểm tra và hoàn thiện |
|---|---|---|---|
| Lập kế hoạch | Claude | Chia công việc theo mục tiêu tuần, đề xuất trình tự thực hành và danh sách minh chứng cần thu thập. | Nhóm đối chiếu với rubric, phân công Đại phụ trách tích hợp và Dashboard, Trí phụ trách bảo mật, Alarm và script. |
| Hướng dẫn thực hành | ChatGPT | Hướng dẫn chạy lệnh trên CloudShell và EC2, tạo tải, đọc biểu đồ, thử cảnh báo, xử lý lỗi đọc chứng chỉ và kiểm tra tài nguyên sau khi xóa. | Hai thành viên trực tiếp thao tác trên AWS. Nhóm kiểm tra đầu ra của curl, OpenSSL, trạng thái target và lịch sử CloudWatch. Đại đối chiếu dấu vân tay chứng chỉ từ hai nguồn. |
| Tổng hợp minh chứng, Git và báo cáo | ChatGPT | Hỗ trợ qua Codex để rà soát tên ảnh, chia và đẩy commit, soạn báo cáo theo mẫu Tuần 2 và đề xuất phân bổ giờ theo nhiệm vụ. | Đại chọn ảnh theo phân công. Kết quả kiểm thử được đối chiếu với ảnh, cấu hình và lịch sử commit trên `main`. Số giờ phân bổ cho từng nhiệm vụ ở Mục 7 khớp với Phụ lục A. |

## 10. Tài liệu tham khảo

1. Huỳnh Xuân Phụng – *AWS Hands-on Project: Student Guide & Evaluation Rubric*, Mục 2–5 và Phụ lục A, B.
2. AWS – [CloudWatch metrics for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-cloudwatch-metrics.html).
3. AWS – [Using Amazon CloudWatch alarms](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/CloudWatch_Alarms.html).
4. AWS – [Prerequisites for importing ACM certificates](https://docs.aws.amazon.com/acm/latest/userguide/import-certificate-prerequisites.html) và [AWS CLI – get-certificate](https://docs.aws.amazon.com/cli/latest/reference/acm/get-certificate.html).
5. AWS Academy – [Learner Lab Student Guide, phần theo dõi ngân sách](https://mcs.csueastbay.edu/~grewe/CS351/Mat/AWS/AWS%20Academy%20Learner%20Lab%20-%20Student%20Guide.pdf#page=6).

---

## Phụ lục A – Weekly Worklog chi tiết

**Tuần 3 · 19–25/12/2026.** Hai bảng dưới đây phân bổ 8 giờ cho mỗi thành viên theo nhiệm vụ ở Mục 7. Thời gian làm việc thực tế chưa được hai thành viên xác nhận. Mục 5.6 trình bày các vấn đề phát sinh và cách xử lý.

### Trần Phước Đại – 24110190 · Tuần 3

| Ngày | Công việc | Giờ phân bổ | Dịch vụ / công cụ | Minh chứng |
|---|---|---:|---|---|
| 25/12 | Chuẩn bị Learner Lab, kiểm tra ngân sách và hạ tầng ban đầu | 0.5 | Learner Lab, ALB | [Ngân sách](./00-dai-budget-before.png) · [Target](./01b-target-healthy.png) |
| 25/12 | Kiểm thử DNS, chuyển hướng HTTP và xác thực HTTPS từ EC2 | 1.0 | Route 53, ALB, OpenSSL | [End-to-end](./01-e2e-dns-301-200.png) |
| 25/12 | Cấu hình Dashboard, tạo 300 yêu cầu HTTPS và phân tích ba biểu đồ | 2.0 | CloudFormation, CloudWatch | [Template](../../infra/monitoring-dashboard.yaml) · [Tạo tải](./08b-traffic-generation.png) · [Dashboard](./08-dashboard.png) |
| 25/12 | Thử dừng và khởi động lại Apache, theo dõi Alarm trong Lab cá nhân | 0.5 | EC2, CloudWatch | Mục 5.3 – lần thử của Đại |
| 25/12 | Dọn lần đầu, dựng lại hệ thống và kiểm thử chứng chỉ mới, DNS, Dashboard, Alarm | 1.5 | CloudFormation, ACM, CloudWatch | [Dọn lần đầu](./12-cleanup-1.png) · [Dựng lại](./13-rebuild-outputs.png) · [HTTPS](./13c-rebuild-e2e.png) · [Giám sát](./13d-rebuild-monitoring.png) |
| 25/12 | Theo dõi ngân sách và dọn tài nguyên trong từng tài khoản | 0.5 | CloudShell, Learner Lab | [Dọn lần cuối](./14-cleanup-final.png) · [Xác minh](./14b-final-verification.png) · [Ngân sách](./15-budget-after.png) |
| 25/12 | Tổng hợp 16 ảnh, commit phần của Đại và ghép báo cáo nhóm | 2.0 | GitHub, Markdown | `13e7b04` · `2ed848b` · `172f43d` |
| **Tổng giờ phân bổ** | | **8.0** | | |

### Nguyễn Minh Trí – 24110359 · Tuần 3

| Ngày | Công việc | Giờ phân bổ | Dịch vụ / công cụ | Minh chứng |
|---|---|---:|---|---|
| 25/12 | Chuẩn bị Learner Lab, kiểm tra ngân sách và hạ tầng ban đầu | 0.5 | CloudFormation, ALB | [Ngân sách](./00-budget-before.png) · [Stack](./01-cfn-stacks-status.png) · [Target](./02-alb-target-health.png) |
| 25/12 | Kiểm tra TLS, Security Group, truy cập trực tiếp EC2 và khóa riêng trong Git | 1.5 | ACM, OpenSSL, VPC, Git | [TLS](./02b-openssl-verify-ok.png) · [SG](./03-sg-cli.png) · [Timeout](./06-direct-ip-blocked.png) · [Git](./07-git-no-keys.png) |
| 25/12 | Cấu hình Alarm và kiểm thử quá trình phát hiện sự cố, phục hồi Apache | 1.5 | CloudFormation, CloudWatch | [Alarm](./08-alarm-stack-deployed.png) · [Lịch sử](./11b-cloudwatch-alarm-history.png) · [Website](./10c-website-recovered.png) |
| 25/12 | Chuẩn bị script triển khai, dọn dẹp và hướng dẫn sử dụng | 2.5 | Bash, AWS CLI, GitHub | [Deploy](../../scripts/deploy-all.sh) · [Cleanup](../../scripts/cleanup.sh) · [README](../../README.md) |
| 25/12 | Theo dõi ngân sách và dọn tài nguyên trong từng tài khoản | 0.5 | Learner Lab | [Ngân sách trước khi dọn](./12-budget-after.png) · [Ghi chú](./bao-cao-phan-tri.md) |
| 25/12 | Tổng hợp 20 ảnh, commit mã nguồn và viết báo cáo bảo mật, Alarm, script | 1.5 | GitHub, Markdown | `734da45` · `b9105db` · [Báo cáo của Trí](./bao-cao-phan-tri.md) |
| **Tổng giờ phân bổ** | | **8.0** | | |
