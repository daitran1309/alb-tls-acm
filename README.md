# ALB TLS với AWS Certificate Manager

Đề tài môn Cloud Computing, HK1 2026-2027. Region: `us-east-1`.

## Cấu trúc
- `infra/network.yaml`: hạ tầng nền (VPC, 2 public subnet, security group, private zone)
- `docs/`: sơ đồ và báo cáo
- `evidence/`: ảnh chụp theo tuần

## Triển khai (AWS CloudShell)
```bash
OWNER=<MSSV>
aws cloudformation deploy --stack-name alb-tls-network \
  --template-file infra/network.yaml \
  --parameter-overrides Owner=$OWNER \
  --tags Project=alb-tls Owner=$OWNER
```
Nếu upload riêng file lên CloudShell thì dùng `--template-file network.yaml`.

## Dọn dẹp
```bash
aws cloudformation delete-stack --stack-name alb-tls-network
aws cloudformation wait stack-delete-complete --stack-name alb-tls-network
```

## Bảo mật
Không commit AWS credentials, `*.pem`, `*.ppk`, `*.key`.
