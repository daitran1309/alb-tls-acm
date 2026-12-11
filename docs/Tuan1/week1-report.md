# Báo cáo Tuần 1: Managing TLS Certificates for an ALB with AWS Certificate Manager

## Thông tin chung

| Mục | Nội dung |
|---|---|
| **Môn học / Lớp** | Cloud Computing – Đợt 2, HK1 2026–2027 |
| **Đề tài** | Managing TLS certificates for an ALB with AWS Certificate Manager *(Group: Security & Compliance)* |
| **Sinh viên 1 (Họ tên – MSSV)** | Trần Phước Đại – `24110190` |
| **Sinh viên 2 (Họ tên – MSSV)** | Nguyễn Minh Trí – `24110359` |
| **Giảng viên hướng dẫn (GVHD)** | Huỳnh Xuân Phụng |
| **Thời gian thực hiện** | Tuần 1/4 *(cập nhật 11/12/2026)* |
| **GitHub Repository** | https://github.com/daitran1309/alb-tls-acm |
| **AWS Account ID / Region** | `3814-9217-8085` · `us-east-1` (N. Virginia) |

---

## 1. Mục tiêu và Phạm vi (Introduction)

### 1.1. Bài toán và mục tiêu đề tài
- **Mục tiêu chung:** Tìm hiểu cơ chế hoạt động của TLS/HTTPS trên AWS; tự tạo chứng chỉ số tự ký (self-signed certificate) bằng OpenSSL, import vào **AWS Certificate Manager (ACM)**, gắn lên HTTPS listener (cổng `443`) của **Application Load Balancer (ALB)**, cấu hình chuyển hướng HTTP (`80`) sang HTTPS (`443`), lựa chọn TLS security policy phù hợp và cấu hình phân giải tên miền nội bộ qua **Route 53 Private Hosted Zone**.
- **Sản phẩm dự kiến toàn dự án (4 tuần):**
  1. Chứng chỉ tự ký tạo bằng OpenSSL và import vào ACM.
  2. ALB có HTTPS listener (`443`) gắn chứng chỉ từ ACM, TLS policy, và rule redirect HTTP (`80`) → HTTPS (`443`).
  3. Kết quả kiểm tra TLS (`openssl s_client`, `sslscan`) và ghi nhận cảnh báo trình duyệt đối với chứng chỉ tự ký.
  4. Giám sát CloudWatch metrics/alarms và báo cáo so sánh giữa **ACM public certificate** và **imported self-signed certificate**.

### 1.2. Phạm vi hoàn thành trong Tuần 1
Theo lộ trình 4 tuần trong *Student Guide & Evaluation Rubric*, Tuần 1 tập trung vào **nghiên cứu dịch vụ, thiết kế kiến trúc và dựng hạ tầng nền**:
1. Nghiên cứu lý thuyết các dịch vụ AWS cốt lõi (ACM, ALB, EC2, Route 53 Private Hosted Zone, CloudFormation, CloudWatch) và nguyên lý TLS.
2. Thiết kế sơ đồ kiến trúc v1 ([`Tuan1_SoDoKienTruc_TLS_ALB.drawio`](./Tuan1_SoDoKienTruc_TLS_ALB.drawio) / [`.png`](./Tuan1_SoDoKienTruc_TLS_ALB.drawio.png) và Mermaid) phù hợp các giới hạn của AWS Learner Lab.
3. Khởi tạo GitHub repository, thiết lập `.gitignore` bảo mật (không commit khóa bí mật) và kế hoạch gắn tag (`Project`, `Owner`).
4. Triển khai hạ tầng mạng nền (`alb-tls-network`) bằng CloudFormation tại region `us-east-1` và thu thập đầy đủ bằng chứng triển khai.
5. Ghi nhận nhật ký công việc Tuần 1 (Mục 7, Phụ lục A), đối chiếu commit (Mục 8) và khai báo sử dụng AI (Mục 9).

---

## 2. Kiến trúc và Lựa chọn dịch vụ (Architecture & Design)

### 2.1. Danh sách dịch vụ AWS và lý do lựa chọn

| Dịch vụ | Vai trò trong hệ thống | Lý do lựa chọn (mục tiêu, bảo mật, chi phí, giới hạn Lab) |
|---|---|---|
| **Amazon VPC** | Cung cấp mạng riêng ảo (`10.0.0.0/16`), 2 public subnet trên 2 AZ, IGW, Route Table và Security Group | Tách biệt lớp mạng, kiểm soát lưu lượng qua Security Group theo nguyên tắc tối thiểu đặc quyền; không dùng NAT Gateway để tiết kiệm chi phí Learner Lab. |
| **AWS Certificate Manager (ACM)** | Lưu trữ chứng chỉ TLS được import và cấp cho listener `443` của ALB | Quản lý tập trung chứng chỉ cho ALB mà không cần lưu private key trực tiếp trên EC2; tương thích với Learner Lab (có hỗ trợ import chứng chỉ). |
| **Elastic Load Balancing (ALB)** *(Tuần 2)* | Nhận lưu lượng HTTP/HTTPS từ client, kết thúc TLS (TLS termination) tại cổng `443`, chuyển hướng `80 → 443`, forward HTTP `80` về EC2 | Hỗ trợ gắn trực tiếp chứng chỉ ACM, cấu hình TLS security policy, redirect native ở tầng L7 và health check target group. |
| **Amazon EC2** *(Tuần 2)* | Máy chủ web backend phía sau ALB (sử dụng `t2.micro`/`t3.micro`) | Nằm trong dải `nano`–`large` được Learner Lab cho phép; chỉ nhận HTTP từ ALB thay vì mở trực tiếp ra Internet. |
| **Amazon Route 53 (Private Hosted Zone)** | Lưu zone nội bộ `lab.internal` (sẽ thêm bản ghi `app.lab.internal` ở Tuần 2) | Learner Lab **không cho phép đăng ký domain công cộng**, nên dùng Private Hosted Zone gắn với VPC để kiểm thử phân giải tên miền nội bộ hợp lệ. |
| **AWS CloudFormation** | Triển khai hạ tầng mạng nền dưới dạng Infrastructure as Code (`infra/network.yaml`) | Cho phép tái lập (reproducible) nhanh chóng sau mỗi lần xoá stack để tiết kiệm ngân sách Lab và đồng nhất tag trên toàn bộ tài nguyên. |
| **Amazon CloudWatch** *(Tuần 3)* | Thu thập metrics, tạo dashboard và cảnh báo (alarm) cho ALB/EC2 | Tích hợp sẵn với ALB và EC2 để theo dõi `RequestCount`, `HTTPCode_ELB_*`, `TargetResponseTime`, `HealthyHostCount` mà không cần dựng stack giám sát ngoài. |
| **AWS IAM (`LabRole` / `LabInstanceProfile`)** *(Tuần 2)* | Cấp quyền cho EC2 thực thi trong Learner Lab | Tuân thủ quy định Learner Lab không tạo mới IAM user/role/group; tái sử dụng `LabRole` và `LabInstanceProfile` có sẵn. |

### 2.2. Kết quả nghiên cứu lý thuyết dịch vụ và TLS (Tuần 1)

#### 1) AWS Certificate Manager (ACM)
- **Chứng chỉ import khác chứng chỉ do ACM cấp (public) ở đâu?**
  - **Không tự động gia hạn:** Điểm khác biệt quan trọng nhất là chứng chỉ do ACM cấp (public certificate) được ACM tự động gia hạn trước khi hết hạn nếu duy trì bản ghi xác thực DNS, trong khi **chứng chỉ import vào ACM không tự động gia hạn** — người vận hành phải tự tạo lại/gia hạn chứng chỉ mới và import thủ công trước ngày hết hạn.
  - **Quyền sở hữu domain & nguồn gốc khóa:** Chứng chỉ ACM cấp bắt buộc xác thực quyền sở hữu tên miền công cộng (DNS/Email) và private key do ACM sinh, lưu kín hoàn toàn. Chứng chỉ import do người dùng tự sinh ở ngoài (ví dụ bằng OpenSSL), tự quản lý private key và có thể dùng cho tên miền nội bộ như `app.lab.internal`.

#### 2) Application Load Balancer (ALB)
- **Listener:** Thành phần lắng nghe kết nối đến từ client tại một cặp **giao thức + cổng** xác định (ví dụ HTTP cổng `80`, HTTPS cổng `443`). Listener `443` là nơi gắn chứng chỉ TLS từ ACM và chọn **TLS security policy** (quy định phiên bản TLS như TLS 1.2/1.3 và bộ cipher suite được phép).
- **Rule:** Tập hợp quy tắc cấu hình trên listener gồm **điều kiện** (như Path, Host header, HTTP header hoặc quy tắc mặc định `default`) và **hành động** (Action), ví dụ `Redirect` toàn bộ request HTTP `80` sang HTTPS `443` (HTTP `301`), hoặc `Forward` request hợp lệ đến Target Group.
- **Target Group:** Nhóm logic chứa các tài nguyên backend (EC2 instance, IP hoặc Lambda) nhận lưu lượng được ALB chuyển tiếp sau khi kết thúc TLS (chẳng hạn nhận HTTP cổng `80`).
- **Health Check:** Cơ chế ALB định kỳ gửi yêu cầu kiểm tra (ví dụ HTTP `GET /` trên cổng `80`) tới từng target theo chu kỳ và ngưỡng (`HealthyThreshold`, `UnhealthyThreshold`, `Interval`, `Timeout`). ALB chỉ định tuyến traffic đến các target đang ở trạng thái `Healthy`, tự động cô lập target lỗi.

#### 3) TLS (Transport Layer Security)
- **TLS Handshake:** Quá trình bắt tay thiết lập kênh truyền bảo mật trước khi gửi dữ liệu HTTP:
  1. Client gửi `ClientHello` (phiên bản TLS hỗ trợ, danh sách cipher suite, SNI hostname).
  2. Server (ALB) phản hồi `ServerHello`, chọn cipher suite, gửi **public certificate** (và chữ ký xác thực bằng private key ở bước trao đổi khóa).
  3. Client kiểm tra chữ ký, thời hạn và tên miền trên chứng chỉ; hai bên thỏa thuận **session key** (ví dụ qua ECDHE) để mã hóa đối xứng toàn bộ dữ liệu HTTP tiếp theo.
- **Private Key và Public Certificate:** **Public certificate** chứa public key, thông tin định danh và chữ ký số, được gửi công khai tới mọi client để xác minh máy chủ và thiết lập khóa phiên. **Private key** là khóa bí mật chỉ lưu ở phía server/ACM, dùng để chứng minh quyền sở hữu chứng chỉ trong handshake — nếu lộ private key, kẻ tấn công có thể mạo danh máy chủ.
- **SAN (Subject Alternative Name):** Trường mở rộng chuẩn trong chứng chỉ X.509 liệt kê danh sách các tên miền hoặc IP hợp lệ (ví dụ `DNS:app.lab.internal`). Các trình duyệt và công cụ TLS hiện đại kiểm tra khớp tên miền dựa vào **SAN** chứ không chỉ dựa vào trường Common Name (`CN`).
- **Vì sao chứng chỉ tự ký (Self-Signed) bị cảnh báo:** Trình duyệt và hệ điều hành chỉ tin cậy các chứng chỉ có chuỗi xác thực (chain of trust) dẫn về một **Root Certificate Authority (CA)** nằm sẵn trong Trust Store. Chứng chỉ tự ký do người dùng tự ký bằng chính private key của mình, không có CA công cộng bảo chứng nên trình duyệt hiển thị cảnh báo không tin cậy danh tính (dù dữ liệu trên đường truyền vẫn được mã hóa).

#### 4) Route 53 Private Hosted Zone
- **Vì sao chỉ phân giải được từ bên trong VPC:** Bản ghi trong Private Hosted Zone (`lab.internal`) chỉ được gắn kết (associate) với các VPC chỉ định và chỉ được phục vụ bởi **AmazonProvidedDNS** (trình phân giải nội bộ tại địa chỉ `VPC CIDR + 2`, tức `10.0.0.2` trong VPC `10.0.0.0/16`, với điều kiện VPC bật `EnableDnsSupport` và `EnableDnsHostnames`). Các DNS công cộng bên ngoài Internet (như `8.8.8.8`) không có thông tin về zone riêng này nên không thể phân giải từ ngoài VPC.

### 2.3. So sánh ACM Public Certificate và Imported Self-Signed Certificate

| Tiêu chí | ACM Public Certificate | Chứng chỉ tự ký được import (OpenSSL → ACM) |
|---|---|---|
| **Quyền sở hữu tên miền** | Bắt buộc có domain công cộng và xác thực DNS/Email | Không yêu cầu sở hữu domain công cộng |
| **Độ tin cậy trên trình duyệt** | Được tin cậy mặc định bởi trình duyệt/OS (do Amazon Trust Services cấp) | Không nằm trong root CA tin cậy → trình duyệt hiển thị cảnh báo bảo mật |
| **Gia hạn (Renewal)** | ACM tự động gia hạn nếu đủ điều kiện | **Không tự động gia hạn**; người vận hành phải tự tạo lại và re-import trước khi hết hạn |
| **Quản lý Private Key** | ACM tự tạo và quản lý hoàn toàn | Người dùng tự tạo, tự bảo vệ private key (tuyệt đối không đưa lên Git) |
| **Phù hợp với Learner Lab** | Không khả thi vì Lab cấm đăng ký domain | Khả thi và phù hợp để thực hành cơ chế TLS, SAN, import vào ACM và kiểm thử bằng `openssl s_client` |

### 2.4. Ràng buộc AWS Learner Lab được tuân thủ

| Hạng mục | Quy định của Learner Lab | Cách nhóm áp dụng trong đề tài |
|---|---|---|
| **Region** | Chỉ sử dụng `us-east-1` hoặc `us-west-2` | Cố định triển khai toàn bộ tài nguyên tại `us-east-1` (N. Virginia). |
| **IAM** | Không tạo IAM user, group, role; dùng `LabRole` / `LabInstanceProfile` | Không khai báo tài nguyên IAM trong CloudFormation; EC2 (Tuần 2) sẽ gắn `LabInstanceProfile`. |
| **EC2 / Compute** | Chỉ dùng On-Demand `nano` → `large`, tối đa 9 instance & 32 vCPU/region | Dự kiến dùng 1–2 instance `t3.micro` hoặc `t2.micro` ở Tuần 2. |
| **Storage** | EBS ≤ 100 GB (`gp2`/`gp3`/`sc1`/`standard`), không provisioned IOPS | Cấu hình volume `gp3` dung lượng nhỏ (≤ 20 GB) ở Tuần 2. |
| **Route 53** | Không hỗ trợ đăng ký tên miền | Sử dụng Private Hosted Zone `lab.internal` gắn với VPC `alb-tls-vpc`. |
| **Ngân sách & Bí mật** | Xoá/dừng tài nguyên sau mỗi buổi; không commit credentials, `*.pem`, `*.key`, `*.ppk` | Xoá stack `alb-tls-network` cuối buổi; cấu hình `.gitignore` chặn `*.key`, `*.pem`, `*.ppk`. |

### 2.5. Sơ đồ kiến trúc v1

- **File nguồn draw.io:** [`Tuan1_SoDoKienTruc_TLS_ALB.drawio`](./Tuan1_SoDoKienTruc_TLS_ALB.drawio)
- **Ảnh xuất sơ đồ kiến trúc (draw.io):**

![Sơ đồ kiến trúc Tuần 1 (draw.io)](./Tuan1_SoDoKienTruc_TLS_ALB.drawio.png)

*(Sơ đồ Mermaid tóm tắt luồng kết nối để hiển thị trực tiếp dưới dạng văn bản trên Markdown):*

```mermaid
flowchart LR
    Client["Client / Browser"] -->|HTTP 80 / HTTPS 443| IGW["Internet Gateway\n(alb-tls-igw)"]

    subgraph VPC["VPC alb-tls-vpc (10.0.0.0/16) — us-east-1"]
        IGW --> ALB["ALB (Tuần 2)\nTrải trên 2 AZ\nalb-tls-alb-sg (80, 443)"]
        subgraph AZ1["AZ A (us-east-1a): Public Subnet A (10.0.1.0/24)"]
            ALB -->|HTTP 80\nqua alb-tls-web-sg| EC2["EC2 Web Server (Tuần 2)\nLabInstanceProfile"]
        end
        subgraph AZ2["AZ B (us-east-1b): Public Subnet B (10.0.2.0/24)"]
            SubnetB["ALB Node / High Availability"]
        end
    end

    ACM["ACM (Tuần 2)\nImported Self-Signed Cert"] -.->|Gắn vào Listener 443| ALB
    R53["Route 53 Private Zone\nlab.internal (Tuần 1)\napp.lab.internal (Tuần 2)"] -.->|Private DNS association| VPC
    ALB -.->|Metrics & Alarms (Tuần 3)| CW["Amazon CloudWatch"]
```

### 2.6. Các quyết định thiết kế chính
1. **Triển khai 2 Public Subnet trên 2 Availability Zone (`10.0.1.0/24` và `10.0.2.0/24`):** Application Load Balancer bắt buộc phải gắn với ít nhất 2 subnet ở 2 AZ khác nhau (`us-east-1a` và `us-east-1b`) để đảm bảo tính sẵn sàng cao (High Availability).
2. **Kết thúc TLS tại ALB (TLS Termination):** Client kết nối HTTPS (`443`) tới ALB; ALB giải mã TLS bằng chứng chỉ lưu trong ACM rồi chuyển tiếp lưu lượng HTTP (`80`) tới EC2 bên trong VPC, giúp giảm tải xử lý mã hoá cho web server và tập trung quản lý chứng chỉ.
3. **Phân tầng Security Group theo nguyên tắc tối thiểu đặc quyền:** `alb-tls-alb-sg` (`sg-036a600d45e516b55`) chỉ mở cổng `80` và `443` từ `0.0.0.0/0`; `alb-tls-web-sg` (`sg-0f8b591eae1f1b819`) **chỉ cho phép cổng `80` đi từ `sg-036a600d45e516b55`** (Security Group referencing), ngăn truy cập trực tiếp từ Internet vào cổng web của EC2.
4. **Không sử dụng NAT Gateway:** Để tối ưu chi phí trên AWS Learner Lab (~0,045 USD/giờ cho NAT Gateway), nhóm sử dụng 2 public subnet định tuyến `0.0.0.0/0` qua Internet Gateway (`alb-tls-igw`).
5. **Bật `EnableDnsSupport` và `EnableDnsHostnames` trên VPC:** Đây là điều kiện bắt buộc của AWS để VPC sử dụng được Route 53 Private Hosted Zone (`lab.internal`).

### 2.7. Kế hoạch gắn tag (Tagging Plan)
Tất cả tài nguyên hỗ trợ gắn tag đều được gán đồng bộ ngay trong template CloudFormation để phục vụ quản trị và thống kê chi phí trên Cost Explorer:
- `Name`: `alb-tls-<tên-tài-nguyên>` (định danh từng thành phần)
- `Project`: `alb-tls` (lọc toàn bộ tài nguyên của đề tài)
- `Owner`: `24110190` (truy vết người tạo stack)

---

## 3. Triển khai hạ tầng và Khả năng tái lập (Implementation & Automation)

### 3.1. Cấu trúc GitHub Repository
Repository: **https://github.com/daitran1309/alb-tls-acm**

```text
alb-tls-acm/
├── .gitignore                                # Chặn commit *.key, *.pem, *.ppk, credentials
├── README.md                                 # Hướng dẫn triển khai & dọn dẹp nhanh
├── infra/
│   └── network.yaml                          # CloudFormation template dựng hạ tầng mạng Tuần 1
└── docs/
    └── Tuan1/
        ├── Tuan1_SoDoKienTruc_TLS_ALB.drawio     # File nguồn sơ đồ kiến trúc (draw.io)
        ├── Tuan1_SoDoKienTruc_TLS_ALB.drawio.png # Ảnh xuất sơ đồ kiến trúc
        ├── week1-report.md                       # Báo cáo Tuần 1 (tài liệu này)
        └── 01-cfn-stacks-complete.png ... 10-vpc-tags.png  # Ảnh minh chứng AWS Tuần 1
```

### 3.2. Tài nguyên đã triển khai thực tế trong Tuần 1
- **AWS Account ID:** `3814-9217-8085` (`voclabs/user5741719=24110190@student.hcmute.edu.vn`)
- **Region:** `us-east-1`
- **CloudFormation Stack:** `alb-tls-network` (trạng thái `CREATE_COMPLETE` lúc `2026-12-11 22:05:12 UTC+0700`)
- **Template:** [`infra/network.yaml`](../../infra/network.yaml)

| Logical ID | Loại tài nguyên AWS | Physical ID (thực tế trên AWS) | Cấu hình & Tag |
|---|---|---|---|
| `Vpc` | `AWS::EC2::VPC` | `vpc-06268adffeb8aa92b` | `alb-tls-vpc` (`10.0.0.0/16`, `EnableDnsSupport=true`, `EnableDnsHostnames=true`), `Project=alb-tls`, `Owner=24110190` |
| `Igw` & `IgwAttach` | `AWS::EC2::InternetGateway` | `igw-05789aa689bef156d` | `alb-tls-igw`, gắn vào `vpc-06268adffeb8aa92b`, `Project=alb-tls`, `Owner=24110190` |
| `SubnetA` | `AWS::EC2::Subnet` | `subnet-0f6922de8dc7e4b19` | `alb-tls-public-a` (`10.0.1.0/24`, `us-east-1a`, `MapPublicIpOnLaunch=true`), `Project=alb-tls`, `Owner=24110190` |
| `SubnetB` | `AWS::EC2::Subnet` | `subnet-05d7e5aae8dc43ed7` | `alb-tls-public-b` (`10.0.2.0/24`, `us-east-1b`, `MapPublicIpOnLaunch=true`), `Project=alb-tls`, `Owner=24110190` |
| `PublicRt` & `DefaultRoute` | `AWS::EC2::RouteTable` / `Route` | `rtb-0c6467d26f3983607` | `alb-tls-public-rt`, route `0.0.0.0/0` → `igw-05789aa689bef156d`, gắn với 2 subnet (`AssocA`, `AssocB`) |
| `AlbSg` | `AWS::EC2::SecurityGroup` | `sg-036a600d45e516b55` | `alb-tls-alb-sg`: Inbound TCP `80`, `443` từ `0.0.0.0/0`, `Project=alb-tls`, `Owner=24110190` |
| `WebSg` | `AWS::EC2::SecurityGroup` | `sg-0f8b591eae1f1b819` | `alb-tls-web-sg`: Inbound TCP `80` từ `sg-036a600d45e516b55`, `Project=alb-tls`, `Owner=24110190` |
| `PrivateZone` | `AWS::Route53::HostedZone` | `Z08669193TJLIELPI54T7` | Private Hosted Zone `lab.internal` liên kết với `vpc-06268adffeb8aa92b`, `Project=alb-tls`, `Owner=24110190` |

### 3.3. Lệnh triển khai, kiểm tra và dọn dẹp (CloudShell / AWS CLI)

```bash
# 1. Triển khai stack hạ tầng nền
OWNER=24110190
aws cloudformation deploy \
  --stack-name alb-tls-network \
  --template-file infra/network.yaml \
  --parameter-overrides Owner=$OWNER \
  --tags Project=alb-tls Owner=$OWNER

# 2. Kiểm tra Account ID, Region, thời gian, Outputs và Tag VPC
aws sts get-caller-identity; echo $AWS_REGION; date
aws cloudformation describe-stacks --stack-name alb-tls-network \
  --query 'Stacks[0].Outputs' --output table
aws ec2 describe-vpcs --filters Name=tag:Project,Values=alb-tls \
  --query 'Vpcs[].[VpcId,CidrBlock,Tags]'

# 3. Xoá stack cuối buổi làm để bảo toàn ngân sách Learner Lab
aws cloudformation delete-stack --stack-name alb-tls-network
aws cloudformation wait stack-delete-complete --stack-name alb-tls-network
```

---

## 4. Bảo mật và Tuân thủ Learner Lab (Security & Lab Compliance)

- **Kiểm soát mạng (Security Groups):** Không mở cổng quản trị SSH (`22`) hay cổng ứng dụng (`80`) của lớp web ra `0.0.0.0/0`. Chỉ `alb-tls-alb-sg` (`sg-036a600d45e516b55`) nhận HTTP/HTTPS công cộng; `alb-tls-web-sg` (`sg-0f8b591eae1f1b819`) chỉ nhận lưu lượng HTTP `80` từ chính `sg-036a600d45e516b55`.
- **Bảo vệ khóa bí mật và thông tin xác thực:** File [`.gitignore`](../../.gitignore) chặn các định dạng khóa nhạy cảm (`*.key`, `*.pem`, `*.ppk`, `*.p12`, `*.pfx`, `.env`, `credentials`). Tuyệt đối không đưa AWS Access Key hoặc private key chứng chỉ TLS vào Git hoặc báo cáo.
- **Tuân thủ IAM:** Không tạo mới user/role/policy trong AWS Learner Lab; sử dụng session `voclabs` và chuẩn bị dùng `LabRole`/`LabInstanceProfile` cho EC2 ở Tuần 2.

---

## 5. Minh chứng triển khai Tuần 1 (Evidence)

> Toàn bộ ảnh chụp màn hình giữ nguyên vẹn, không cắt ghép, thể hiện đầy đủ **Account ID (`3814-9217-8085`)**, **Region (`United States (N. Virginia)` / `us-east-1`)** và **ngày/giờ hệ thống (`12/11/2026`)** tại thư mục [`docs/Tuan1/`](./).

### 5.1. CloudFormation Stack `alb-tls-network` (`CREATE_COMPLETE`)
*Ảnh chụp lúc 10:17 PM – 12/11/2026: Stack `alb-tls-network` ở trạng thái `CREATE_COMPLETE` (thời gian tạo `2026-12-11 22:05:12 UTC+0700`).*

![CloudFormation Stack CREATE_COMPLETE](./01-cfn-stacks-complete.png)

### 5.2. Danh sách 12 tài nguyên trong Stack `alb-tls-network` (Resources)
*Ảnh chụp lúc 10:19 PM – 12/11/2026: Toàn bộ 12 tài nguyên (`AlbSg`, `AssocA`, `AssocB`, `DefaultRoute`, `Igw`, `IgwAttach`, `PrivateZone`, `PublicRt`, `SubnetA`, `SubnetB`, `Vpc`, `WebSg`) đều đạt `CREATE_COMPLETE`.*

![CloudFormation Resources Part 1](./02-cfn-resources-part1.png)

![CloudFormation Resources Part 2](./03-cfn-resources-part2.png)

### 5.3. CloudFormation Outputs (`AlbSgId`, `Subnets`, `VpcId`, `WebSgId`, `ZoneId`)
*Ảnh chụp lúc 10:23 PM – 12/11/2026: 5 giá trị Output được xuất ra để tái sử dụng cho các stack Tuần 2.*

![CloudFormation Outputs](./04-cfn-outputs.png)

### 5.4. VPC Resource Map (`vpc-06268adffeb8aa92b / alb-tls-vpc`)
*Ảnh chụp lúc 10:25 PM – 12/11/2026: Thể hiện 2 public subnet trên 2 AZ (`us-east-1a` và `us-east-1b`) định tuyến qua `alb-tls-public-rt` tới `alb-tls-igw`.*

![VPC Resource Map](./05-vpc-resource-map.png)

### 5.5. Danh sách Security Groups và Inbound Rules (`alb-tls-web-sg` & `alb-tls-alb-sg`)
*Ảnh chụp lúc 10:27 PM – 10:30 PM – 12/11/2026: Danh sách Security Groups trong VPC `vpc-06268adffeb8aa92b`; `alb-tls-web-sg` chỉ mở HTTP 80 từ `sg-036a600d45e516b55`; `alb-tls-alb-sg` mở HTTP 80 và HTTPS 443 từ `0.0.0.0/0`.*

![Security Groups List](./06-security-groups-list.png)

![Web Security Group Inbound Rules](./07-sg-web-inbound.png)

![ALB Security Group Inbound Rules](./08-sg-alb-inbound.png)

### 5.6. Route 53 Private Hosted Zone (`lab.internal`)
*Ảnh chụp lúc 10:33 PM – 12/11/2026: Hosted zone `lab.internal` loại `Private` (`Z08669193TJLIELPI54T7`) cùng các bản ghi `NS` và `SOA` mặc định.*

![Route 53 Private Hosted Zone](./09-route53-private-zone.png)

### 5.7. Kiểm tra gắn Tag trên VPC (`Project=alb-tls`, `Owner=24110190`)
*Ảnh chụp lúc 10:36 PM – 12/11/2026: Tab Tags của `alb-tls-vpc` hiển thị đầy đủ `Project=alb-tls`, `Owner=24110190`, `Name=alb-tls-vpc` và các tag của CloudFormation.*

![VPC Resource Tags](./10-vpc-tags.png)

---

## 6. Kế hoạch Tuần 2

**Mục tiêu:** Triển khai và chạy được chức năng chính: truy cập web qua HTTPS bằng chứng chỉ import, HTTP tự chuyển sang HTTPS.

*(Phân công dự kiến: **A** = Trần Phước Đại · **B** = Nguyễn Minh Trí; thời gian trong bảng là phần triển khai kỹ thuật lõi, cộng thêm phần kiểm thử, chụp minh chứng và viết báo cáo để mỗi thành viên đạt tối thiểu 8 giờ/tuần.)*

| # | Công việc | Người làm | Giờ | Hoàn thành khi |
|---|---|---|---:|---|
| 1 | Viết mẫu CloudFormation cho EC2 (`t3.micro`, `LabInstanceProfile`, web server), target group, ALB, listener `80` | A | 4 | Truy cập DNS của ALB qua HTTP thấy trang web, target `healthy` |
| 2 | Tạo private key và chứng chỉ tự ký (`RSA 2048`, SAN `app.lab.internal`) bằng OpenSSL, import vào ACM | B | 3 | Chứng chỉ có trong ACM, loại `Imported` |
| 3 | Thêm listener `443` với chứng chỉ và TLS policy `ELBSecurityPolicy-TLS13-1-2-2021-06` | B | 2 | `curl -k https://...` trả về trang web |
| 4 | Đổi listener `80` thành redirect `301` sang `443` | A | 1 | `curl -I http://...` trả về `301` |
| 5 | Thêm bản ghi alias `app.lab.internal` vào private zone | A | 1 | Tên phân giải được từ EC2 |
| 6 | Kiểm tra TLS bằng `openssl s_client` (hoặc `sslscan`) từ EC2 | B | 2 | Lưu được kết quả: phiên bản TLS, cipher, thông tin chứng chỉ |

---

## 7. Phân công và thời gian thực hiện

Thời gian dưới đây là số giờ mỗi sinh viên tham gia trong Tuần 1 theo nhật ký làm việc của nhóm (đảm bảo tối thiểu 8 giờ/sinh viên/tuần).

| Công việc | Trần Phước Đại | Nguyễn Minh Trí | Sản phẩm |
|---|---:|---:|---|
| Đọc yêu cầu đề tài và hướng dẫn/giới hạn Learner Lab | 1 giờ | 1 giờ | Ghi chú yêu cầu & bảng ràng buộc Learner Lab (Mục 1, 2.4) |
| Nghiên cứu lý thuyết dịch vụ AWS (ACM, ALB, TLS, Route 53 Private Zone) | 2,5 giờ | 2,5 giờ | Nội dung nghiên cứu & bảng so sánh chứng chỉ (Mục 2.2, 2.3) |
| Thiết kế kiến trúc tổng thể và luồng xử lý HTTP/HTTPS | 1 giờ | 2 giờ *(phụ trách chính)* | Thiết kế kiến trúc & các quyết định thiết kế (Mục 2.5, 2.6) |
| Vẽ sơ đồ kiến trúc v1 (draw.io với bộ icon AWS) | — | 2 giờ | `docs/Tuan1/Tuan1_SoDoKienTruc_TLS_ALB.drawio`, `.png` |
| Xây dựng quy ước đặt tên và kế hoạch gắn tag | 0,5 giờ | 0,5 giờ | Quy ước tag `Name`, `Project=alb-tls`, `Owner` (Mục 2.7) |
| Chuẩn bị CloudFormation template (`infra/network.yaml`) và `.gitignore` | 1 giờ | — | `infra/network.yaml`, `.gitignore`, `README.md` |
| Triển khai hạ tầng nền trên AWS Learner Lab (`us-east-1`), kiểm tra & chụp minh chứng | 2,5 giờ *(phụ trách chính)* | 0,5 giờ *(đối chiếu cấu hình)* | Stack `alb-tls-network` (`CREATE_COMPLETE`) & 10 ảnh minh chứng |
| Viết, rà soát báo cáo Tuần 1 và đối chiếu Rubric | 1 giờ | 1 giờ | `docs/Tuan1/week1-report.md` |
| **Tổng** | **9,5 giờ** | **9,5 giờ** | **19 giờ công** |

---

## 8. Commit và khả năng đối chiếu công việc

Các commit được dẫn trực tiếp để giảng viên kiểm tra tác giả, thời điểm, nội dung thay đổi và đối chiếu với phân công của nhóm.

| Nhóm công việc | Người phụ trách theo phân công | Commit dẫn chứng |
|---|---|---|
| Hạ tầng IaC (`infra/network.yaml`), `README.md`, `.gitignore` | Trần Phước Đại (`daitran1309`) | [Xem commit `226e2eb`](https://github.com/daitran1309/alb-tls-acm/commit/226e2eb7a458f5d51faaee41ed2a673826e508af) |
| Thiết kế và sơ đồ kiến trúc v1 (`drawio`, `.png`) | Nguyễn Minh Trí (`nguyenminhtri15022006-art`) | [Xem commit `32e2536`](https://github.com/daitran1309/alb-tls-acm/commit/32e2536e6f2914b896f9dbb6a10ba83d0c184e76) |
| Dọn dẹp file nháp kiến trúc cũ (`docs/architecture-v1.*`) | Trần Phước Đại (`daitran1309`) | [Xem commit `23b224f`](https://github.com/daitran1309/alb-tls-acm/commit/23b224fd7b82590e47c0fe423e0d5f33905bd08b) · [Xem commit `9a8b5b6`](https://github.com/daitran1309/alb-tls-acm/commit/9a8b5b617dfd1d7733ce3b243fe02e6404079b21) |
| Báo cáo Tuần 1, 10 ảnh minh chứng AWS và khai báo AI | Cả hai (Trần Phước Đại & Nguyễn Minh Trí) | [Xem lịch sử commit báo cáo](https://github.com/daitran1309/alb-tls-acm/commits/main/docs/Tuan1/week1-report.md) |

Trong Tuần 1, cả hai thành viên đều commit bằng tài khoản GitHub cá nhân (`daitran1309` và `nguyenminhtri15022006-art`) vào repository `daitran1309/alb-tls-acm` (ngày `11/12/2026`), giúp giảng viên đối chiếu trực tiếp tác giả, thời điểm và phần việc của từng thành viên.

---

## 9. Khai báo sử dụng AI

Nhóm có sử dụng AI trong Tuần 1 (gồm Gemini và Claude) để tham khảo kiến thức, góp ý kiến trúc và hỗ trợ tạo bản nháp template/báo cáo.

| Hạng mục | Công cụ | Phần AI hỗ trợ | Phần sinh viên thực hiện |
|---|---|---|---|
| Nghiên cứu dịch vụ AWS (ACM, ALB, TLS, Route 53) | Gemini, Claude | Giải thích khái niệm, tóm tắt điểm khác biệt giữa chứng chỉ import và public, các giới hạn Learner Lab | Cả hai tự đọc tài liệu AWS chính thức, kiểm chứng lại từng ý và tự tổng hợp nội dung chuẩn bị vấn đáp |
| Thiết kế kiến trúc và quy ước tag | Claude | Gợi ý phương án tiết kiệm chi phí (không dùng NAT Gateway) và cấu trúc tag `Project`/`Owner` | Nguyễn Minh Trí thiết kế luồng request và tự vẽ sơ đồ `Tuan1_SoDoKienTruc_TLS_ALB.drawio`; cả hai thống nhất quy ước tag |
| CloudFormation template (`infra/network.yaml`) | Claude | Sinh mẫu template YAML tạo VPC, 2 public subnet, IGW, 2 Security Group và Route 53 Private Hosted Zone | Trần Phước Đại kiểm tra từng resource/property, tự upload lên CloudShell, chạy deploy và xác minh Outputs |
| Triển khai và kiểm chứng trên AWS Learner Lab | Không dùng AI thao tác thay | Không có (chỉ tham khảo câu lệnh AWS CLI kiểm tra) | Trần Phước Đại trực tiếp thao tác trên AWS Console/CloudShell tại `us-east-1`, kiểm tra tài nguyên và chụp 10 ảnh minh chứng |
| Báo cáo Tuần 1 (`docs/Tuan1/week1-report.md`) | Gemini, Claude | Gợi ý cấu trúc báo cáo bám sát Rubric, chuẩn hoá tên file ảnh và rà soát đường dẫn Markdown | Cả hai tự kiểm tra số liệu thực tế từ tài khoản `3814-9217-8085`, điền giờ công, đối chiếu commit GitHub và rà soát toàn văn |

> *Chúng tôi cam đoan rằng dự án này là sản phẩm do nhóm tự thực hiện trong tài khoản AWS Learner Lab của nhóm, và mọi hỗ trợ từ công cụ AI cũng như tài liệu tham khảo bên ngoài đều được khai báo đầy đủ ở trên.*

---

## 10. Tài liệu tham khảo (References)

1. Huỳnh Xuân Phụng – *AWS Hands-on Project: Student Guide & Evaluation Rubric* (Course Guide).
2. AWS Documentation – *Importing certificates into AWS Certificate Manager*: https://docs.aws.amazon.com/acm/latest/userguide/import-certificate.html
3. AWS Documentation – *Create an HTTPS listener for your Application Load Balancer & Security Policies*: https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-https-listener.html
4. AWS Documentation – *Working with private hosted zones (Amazon Route 53)*: https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/hosted-zones-private.html
5. AWS Documentation – *AWS CloudFormation Template Reference*: https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/template-reference.html

---

## Phụ lục A – Weekly Worklog chi tiết (theo mẫu Rubric)

### Thành viên 1 — Week: `1` · Student: `Trần Phước Đại – 24110190`

| Date | Task performed | Hours | AWS services / resources | Evidence (link / file) | Problems & how solved |
|---|---|---:|---|---|---|
| `11/12` | Đọc yêu cầu đề tài, giới hạn Learner Lab và nghiên cứu ACM, TLS handshake, chứng chỉ self-signed vs public | `3.5` | ACM, TLS, Learner Lab | `docs/Tuan1/week1-report.md` (Mục 1, 2) | Không có |
| `11/12` | Phối hợp thiết kế luồng request, quy ước tag và chuẩn bị `infra/network.yaml`, `.gitignore` | `2.5` | CloudFormation, IAM/Tagging | `commit 226e2eb` | Không có |
| `11/12` | Triển khai stack `alb-tls-network` tại `us-east-1` (`vpc-06268adffeb8aa92b`), kiểm tra Outputs/SG/Tags, chụp 10 ảnh và xoá stack cuối buổi | `2.5` | CloudFormation, VPC, Subnet, IGW, SG, Route 53 (`lab.internal`) | `docs/Tuan1/01-cfn-stacks-complete.png` → `10-vpc-tags.png` | Không có; kiểm tra kỹ region `us-east-1` trước khi deploy |
| `11/12` | Viết và rà soát báo cáo Tuần 1, đối chiếu Rubric và đẩy lên GitHub | `1.0` | GitHub (`daitran1309/alb-tls-acm`) | `docs/Tuan1/week1-report.md` | Không có |
| **Total** | | **`9.5`** | | | |

### Thành viên 2 — Week: `1` · Student: `Nguyễn Minh Trí – 24110359`

| Date | Task performed | Hours | AWS services / resources | Evidence (link / file) | Problems & how solved |
|---|---|---:|---|---|---|
| `11/12` | Đọc yêu cầu đề tài, giới hạn Learner Lab và nghiên cứu ALB (listener, rule, target group, health check), Route 53 Private Zone | `3.5` | ELB (ALB), Route 53, VPC | `docs/Tuan1/week1-report.md` (Mục 1, 2) | Không có |
| `11/12` | Thiết kế kiến trúc tổng thể, luồng xử lý, quy ước tag và vẽ sơ đồ `Tuan1_SoDoKienTruc_TLS_ALB.drawio` (2 AZ, 2 public subnet, IGW, ALB, EC2, ACM) | `4.5` | Architecture Design | `docs/Tuan1/Tuan1_SoDoKienTruc_TLS_ALB.drawio`, `.png`; `commit 32e2536` | Không có |
| `11/12` | Đối chiếu cấu hình triển khai (Security Group, Route 53, Tag), viết và rà soát báo cáo Tuần 1 | `1.5` | GitHub (`daitran1309/alb-tls-acm`) | `docs/Tuan1/week1-report.md` | Không có |
| **Total** | | **`9.5`** | | | |

