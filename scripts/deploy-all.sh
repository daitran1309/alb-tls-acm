#!/bin/bash
# Dung lai toan bo he thong tu dau:
# network -> chung chi ACM -> compute (HTTPS + redirect) -> dashboard -> alarm
# Dung: ./deploy-all.sh <MSSV>
# Neu cac file nam cung thu muc (vd. sau khi upload len CloudShell):
#   INFRA=. SCRIPTS=. ./deploy-all.sh <MSSV>
set -euo pipefail

OWNER=${1:?Usage: deploy-all.sh <MSSV>}
INFRA=${INFRA:-infra}
SCRIPTS=${SCRIPTS:-scripts}
export AWS_DEFAULT_REGION=us-east-1
TAGS="Project=alb-tls Owner=$OWNER"

dep() { aws cloudformation deploy --no-fail-on-empty-changeset --tags $TAGS "$@"; }
out() { aws cloudformation describe-stacks --stack-name "$1" \
  --query "Stacks[0].Outputs[?OutputKey=='$2'].OutputValue" --output text; }
res() { aws cloudformation describe-stack-resources --stack-name "$1" \
  --logical-resource-id "$2" --query 'StackResources[0].PhysicalResourceId' --output text; }

echo "== 1/5 Network"
dep --stack-name alb-tls-network --template-file "$INFRA/network.yaml" \
  --parameter-overrides Owner="$OWNER"

echo "== 2/5 Chung chi tu ky va import vao ACM"
if [ -z "${CERT_ARN:-}" ]; then
  bash "$SCRIPTS/make-cert.sh" "$OWNER" | tee cert-output.txt
  CERT_ARN=$(awk '/^CertificateArn:/{print $2}' cert-output.txt)
fi
echo "CERT_ARN=$CERT_ARN"

echo "== 3/5 Compute: EC2, ALB, listener 443, redirect 80 -> 443, Route 53"
dep --stack-name alb-tls-compute --template-file "$INFRA/compute.yaml" \
  --parameter-overrides Owner="$OWNER" \
    VpcId="$(out alb-tls-network VpcId)" \
    Subnets="$(out alb-tls-network Subnets)" \
    AlbSgId="$(out alb-tls-network AlbSgId)" \
    WebSgId="$(out alb-tls-network WebSgId)" \
    ZoneId="$(out alb-tls-network ZoneId)" \
    CertificateArn="$CERT_ARN" EnableRedirect=true

ALB_ARN=$(res alb-tls-compute Alb)
TG_ARN=$(res alb-tls-compute TargetGroup)
ALB_FULL=${ALB_ARN#*loadbalancer/}
TG_FULL=targetgroup/${TG_ARN#*:targetgroup/}

echo "== 4/5 CloudWatch dashboard"
dep --stack-name alb-tls-dashboard --template-file "$INFRA/monitoring-dashboard.yaml" \
  --parameter-overrides LoadBalancerFullName="$ALB_FULL" TargetGroupFullName="$TG_FULL"

echo "== 5/5 CloudWatch alarm"
dep --stack-name alb-tls-alarm --template-file "$INFRA/monitoring-alarm.yaml" \
  --parameter-overrides Owner="$OWNER" LoadBalancerFullName="$ALB_FULL" TargetGroupFullName="$TG_FULL"

echo "== Cho target healthy (toi da 5 phut)"
STATE=unknown
for _ in $(seq 30); do
  STATE=$(aws elbv2 describe-target-health --target-group-arn "$TG_ARN" \
    --query 'TargetHealthDescriptions[0].TargetHealth.State' --output text)
  [ "$STATE" = healthy ] && break
  sleep 10
done
echo "Target: $STATE"

ALB_DNS=$(out alb-tls-compute AlbDns)
echo "== Outputs"
echo "ALB DNS:     $ALB_DNS"
echo "Instance:    $(out alb-tls-compute InstanceId)"
echo "Certificate: $CERT_ARN"
echo "== Kiem tra nhanh"
curl -sI "http://$ALB_DNS" | head -3 || true
curl -skL "http://$ALB_DNS" || true
date
