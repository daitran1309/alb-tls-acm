#!/bin/bash
# Tao chung chi tu ky (RSA 2048, SAN app.lab.internal) va import vao ACM.
# Dung: ./make-cert.sh <MSSV>
set -euo pipefail
OWNER=${1:?Usage: make-cert.sh <MSSV>}
REGION=us-east-1
openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 365 \
  -keyout app.key -out app.crt \
  -subj "/CN=app.lab.internal" \
  -addext "subjectAltName=DNS:app.lab.internal"
openssl x509 -in app.crt -noout -subject -issuer -dates -ext subjectAltName
ARN=$(aws acm import-certificate --region $REGION \
  --certificate fileb://app.crt --private-key fileb://app.key \
  --tags Key=Project,Value=alb-tls Key=Owner,Value=$OWNER \
  --query CertificateArn --output text)
echo "CertificateArn: $ARN"
