#!/bin/bash
# Don dep tai nguyen theo thu tu: monitoring -> compute -> ACM -> network
# Dung: ./cleanup.sh            (xoa het)
#       KEEP_NETWORK=1 ./cleanup.sh   (giu stack network)
set -uo pipefail
export AWS_DEFAULT_REGION=us-east-1

del_stack() {
  echo "== Xoa stack $1"
  aws cloudformation delete-stack --stack-name "$1"
  aws cloudformation wait stack-delete-complete --stack-name "$1" || echo "CANH BAO: stack $1 chua xoa duoc"
}

del_stack alb-tls-alarm
del_stack alb-tls-dashboard
del_stack alb-tls-compute

echo "== Xoa chung chi ACM app.lab.internal"
for arn in $(aws acm list-certificates \
    --query "CertificateSummaryList[?DomainName=='app.lab.internal'].CertificateArn" --output text); do
  aws acm delete-certificate --certificate-arn "$arn" && echo "Da xoa $arn"
done

if [ "${KEEP_NETWORK:-0}" != "1" ]; then
  del_stack alb-tls-network
fi

echo "== Kiem tra con sot lai"
echo "Stack alb-tls:"
aws cloudformation list-stacks \
  --stack-status-filter CREATE_COMPLETE UPDATE_COMPLETE ROLLBACK_COMPLETE DELETE_FAILED \
  --query "StackSummaries[?starts_with(StackName,'alb-tls')].[StackName,StackStatus]" --output text
echo "Load balancer:"
aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName' --output text
echo "EC2 dang chay:"
aws ec2 describe-instances --filters Name=instance-state-name,Values=running,pending \
  --query 'Reservations[].Instances[].[InstanceId,Tags[?Key==`Name`]|[0].Value]' --output text
echo "Chung chi ACM:"
aws acm list-certificates --query 'CertificateSummaryList[].DomainName' --output text
date
