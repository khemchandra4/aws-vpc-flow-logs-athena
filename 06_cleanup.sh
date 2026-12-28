#!/bin/bash
set -euo pipefail
source ./00_config.sh
unset LAB_KEY_ID LAB_KEY_NAME
source ./.lab_state
if [[ $ACCOUNT_ID != "$LAB_ACCOUNT" || $REGION != "$LAB_REGION" ]]; then
  echo "The active account or region differs from the saved lab." >&2
  exit 1
fi

echo "=== Deleting flow log ==="
if [[ -n ${FLOW_LOG_ID:-} ]]; then
  failures=$(aws ec2 delete-flow-logs --flow-log-ids "$FLOW_LOG_ID" --query 'length(Unsuccessful)' --output text)
  [[ $failures == 0 ]] || exit 1
fi

if [[ -n ${INSTANCE_ID:-} ]]; then
  echo "=== Terminating instance ==="
  aws ec2 terminate-instances --instance-ids "$INSTANCE_ID"
  aws ec2 wait instance-terminated --instance-ids "$INSTANCE_ID"
fi

if [[ -n ${SG_ID:-} ]]; then
  echo "=== Deleting security group ==="
  aws ec2 delete-security-group --group-id "$SG_ID"
fi

if [[ -n ${LAB_KEY_ID:-} ]]; then
  if [[ ! $LAB_KEY_ID =~ ^key-[0-9a-f]+$ || ${LAB_KEY_NAME:-} != "$KEY_NAME" ]]; then
    echo "Key metadata mismatch. Check EC2 and the saved state." >&2
    exit 1
  fi
  echo "=== Deleting lab key pair ==="
  if ! aws ec2 delete-key-pair --key-pair-id "$LAB_KEY_ID"; then
    echo "Key deletion failed. Saved state and local key retained." >&2
    exit 1
  fi
  rm -f -- "${KEY_NAME}.pem"
else
  echo "No saved key ID. Check EC2 and local keys separately." >&2
fi

if [[ -n ${IGW_ID:-} && -n ${VPC_ID:-} ]]; then
  echo "=== Detaching + deleting internet gateway ==="
  aws ec2 detach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID"
  aws ec2 delete-internet-gateway --internet-gateway-id "$IGW_ID"
fi

if [[ -n ${ASSOCIATION_ID:-} ]]; then
  echo "=== Disassociating route table ==="
  aws ec2 disassociate-route-table --association-id "$ASSOCIATION_ID"
fi

if [[ -n ${RT_ID:-} ]]; then
  echo "=== Deleting route table ==="
  aws ec2 delete-route-table --route-table-id "$RT_ID"
fi

if [[ -n ${SUBNET_ID:-} ]]; then
  echo "=== Deleting subnet ==="
  aws ec2 delete-subnet --subnet-id "$SUBNET_ID"
fi

if [[ -n ${VPC_ID:-} ]]; then
  echo "=== Deleting VPC ==="
  aws ec2 delete-vpc --vpc-id "$VPC_ID"
fi

echo ""
echo "=== Compute/network resources deleted ==="
echo "The S3 bucket and Athena resources remain. Review retention and costs separately."
rm -f -- .lab_state
