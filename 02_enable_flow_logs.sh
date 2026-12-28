#!/bin/bash
set -euo pipefail
umask 077
source ./00_config.sh
source ./.lab_state
if [[ $ACCOUNT_ID != "$LAB_ACCOUNT" || $REGION != "$LAB_REGION" ]]; then
  echo "The active account or region differs from the saved lab." >&2
  exit 1
fi
if [[ -n ${FLOW_LOG_ID:-} ]]; then
  echo "Flow log $FLOW_LOG_ID is already recorded in .lab_state." >&2
  exit 1
fi

echo "=== Creating S3 bucket for flow logs ==="
if [ "$REGION" = "us-east-1" ]; then
  aws s3api create-bucket --bucket "$BUCKET_NAME" --region "$REGION"
else
  aws s3api create-bucket --bucket "$BUCKET_NAME" --region "$REGION" \
    --create-bucket-configuration LocationConstraint="$REGION"
fi
aws s3api put-bucket-encryption --bucket "$BUCKET_NAME" --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
aws s3api put-public-access-block --bucket "$BUCKET_NAME" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

echo "=== Attaching bucket policy for the VPC Flow Logs service ==="
# Note: Verify delivery on accounts with default S3 BucketOwnerEnforced if s3:x-amz-acl rejects writes.
policy_file=$(mktemp)
trap 'rm -f -- "$policy_file"' EXIT
cat > "$policy_file" <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AWSLogDeliveryWrite",
      "Effect": "Allow",
      "Principal": {"Service": "delivery.logs.amazonaws.com"},
      "Action": "s3:PutObject",
      "Resource": "arn:aws:s3:::${BUCKET_NAME}/AWSLogs/aws-account-id=${ACCOUNT_ID}/*",
      "Condition": {
        "StringEquals": {"s3:x-amz-acl": "bucket-owner-full-control", "aws:SourceAccount": "${ACCOUNT_ID}"},
        "ArnLike": {"aws:SourceArn": "arn:aws:logs:${REGION}:${ACCOUNT_ID}:*"}
      }
    },
    {
      "Sid": "AWSLogDeliveryCheck",
      "Effect": "Allow",
      "Principal": {"Service": "delivery.logs.amazonaws.com"},
      "Action": "s3:GetBucketAcl",
      "Resource": "arn:aws:s3:::${BUCKET_NAME}",
      "Condition": {
        "StringEquals": {"aws:SourceAccount": "${ACCOUNT_ID}"},
        "ArnLike": {"aws:SourceArn": "arn:aws:logs:${REGION}:${ACCOUNT_ID}:*"}
      }
    },
    {
      "Sid": "DenyInsecureTransport",
      "Effect": "Deny",
      "Principal": "*",
      "Action": "s3:*",
      "Resource": [
        "arn:aws:s3:::${BUCKET_NAME}",
        "arn:aws:s3:::${BUCKET_NAME}/*"
      ],
      "Condition": {"Bool": {"aws:SecureTransport": "false"}}
    }
  ]
}
EOF
aws s3api put-bucket-policy --bucket "$BUCKET_NAME" --policy "file://$policy_file"

echo "=== Enabling VPC Flow Logs (ALL traffic, Parquet, hourly Hive partitions) ==="
# Custom log format captures more than the default 5-tuple: action, tcp-flags, flow-direction, etc.
LOG_FORMAT='${version} ${account-id} ${interface-id} ${srcaddr} ${dstaddr} ${srcport} ${dstport} ${protocol} ${packets} ${bytes} ${start} ${end} ${action} ${log-status} ${vpc-id} ${subnet-id} ${instance-id} ${tcp-flags} ${type} ${pkt-srcaddr} ${pkt-dstaddr} ${region} ${az-id} ${flow-direction} ${traffic-path}'

FLOW_LOG_ID=$(aws ec2 create-flow-logs \
  --resource-type VPC --resource-ids "$VPC_ID" \
  --traffic-type ALL \
  --log-destination-type s3 \
  --log-destination "arn:aws:s3:::${BUCKET_NAME}" \
  --log-format "$LOG_FORMAT" \
  --destination-options "FileFormat=parquet,HiveCompatiblePartitions=true,PerHourPartition=true" \
  --tag-specifications "ResourceType=vpc-flow-log,Tags=[{Key=Name,Value=$PROJECT_TAG}]" \
  --query 'FlowLogIds[0]' --output text)

if [[ ! $FLOW_LOG_ID =~ ^fl-[[:xdigit:]]+$ ]]; then
  echo "Flow log creation failed. Check the EC2 flow log status." >&2
  exit 1
fi
echo "FLOW_LOG_ID=$FLOW_LOG_ID" >> .lab_state
echo ""
echo "=== Done ==="
echo "Flow Log ID: $FLOW_LOG_ID"
echo "Logs will start landing in s3://${BUCKET_NAME}/AWSLogs/aws-account-id=${ACCOUNT_ID}/aws-service=vpcflowlogs/aws-region=${REGION}/"
echo "First files typically appear within ~10 minutes."
