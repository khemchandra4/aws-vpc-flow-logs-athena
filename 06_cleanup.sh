#!/bin/bash
source ./00_config.sh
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

echo "=== Terminating instance ==="
aws ec2 terminate-instances --instance-ids $INSTANCE_ID
aws ec2 wait instance-terminated --instance-ids $INSTANCE_ID

echo "=== Deleting security group ==="
aws ec2 delete-security-group --group-id $SG_ID

echo "=== Deleting key pair ==="
aws ec2 delete-key-pair --key-name $KEY_NAME
rm -f ${KEY_NAME}.pem

echo "=== Detaching + deleting internet gateway ==="
aws ec2 detach-internet-gateway --internet-gateway-id $IGW_ID --vpc-id $VPC_ID
aws ec2 delete-internet-gateway --internet-gateway-id $IGW_ID

echo "=== Deleting route table ==="
aws ec2 disassociate-route-table --association-id "$ASSOCIATION_ID"
aws ec2 delete-route-table --route-table-id $RT_ID

echo "=== Deleting subnet ==="
aws ec2 delete-subnet --subnet-id $SUBNET_ID

echo "=== Deleting VPC ==="
aws ec2 delete-vpc --vpc-id $VPC_ID

echo ""
echo "=== Compute/network resources deleted ==="
echo "The S3 bucket and Athena resources remain. Review retention and costs separately."
rm -f -- .lab_state
