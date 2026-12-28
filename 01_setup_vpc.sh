#!/bin/bash
set -euo pipefail
umask 077
source ./00_config.sh

if [[ -e .lab_state || -e "${KEY_NAME}.pem" ]]; then
  echo "Existing lab state or key found. Check your resources before retrying." >&2
  exit 1
fi
: "${MY_IP:?Set MY_IP to your public IPv4 address with a /32 suffix}"
if [[ ! $MY_IP =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}/32$ ]]; then
  echo "Expected a single IPv4 address with a /32 suffix." >&2
  exit 1
fi
IFS=. read -r -a octets <<< "${MY_IP%/32}"
for octet in "${octets[@]}"; do
  if (( 10#$octet > 255 )) || [[ $octet == 0?* ]]; then
    echo "Use decimal IPv4 octets from 0 to 255 without leading zeros." >&2
    exit 1
  fi
done
python3 -c 'import sys; sys.exit(sys.version_info.major != 3)' || { echo "Python 3 is required." >&2; exit 1; }
set -o noclobber
printf 'LAB_ACCOUNT=%s\nLAB_REGION=%s\n' "$ACCOUNT_ID" "$REGION" > .lab_state

echo "=== Creating VPC ==="
VPC_ID=$(aws ec2 create-vpc --cidr-block "$VPC_CIDR" --region "$REGION" \
  --tag-specifications "ResourceType=vpc,Tags=[{Key=Name,Value=$PROJECT_TAG}]" \
  --query 'Vpc.VpcId' --output text)
echo "VPC_ID=$VPC_ID" >> .lab_state
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-support
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-hostnames
echo "VPC: $VPC_ID"

echo "=== Creating subnet ==="
SUBNET_ID=$(aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block "$SUBNET_CIDR" \
  --region "$REGION" --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$PROJECT_TAG}]" \
  --query 'Subnet.SubnetId' --output text)
echo "SUBNET_ID=$SUBNET_ID" >> .lab_state
aws ec2 modify-subnet-attribute --subnet-id "$SUBNET_ID" --map-public-ip-on-launch
echo "Subnet: $SUBNET_ID"

echo "=== Internet gateway ==="
IGW_ID=$(aws ec2 create-internet-gateway \
  --tag-specifications "ResourceType=internet-gateway,Tags=[{Key=Name,Value=$PROJECT_TAG}]" \
  --query 'InternetGateway.InternetGatewayId' --output text)
echo "IGW_ID=$IGW_ID" >> .lab_state
aws ec2 attach-internet-gateway --vpc-id "$VPC_ID" --internet-gateway-id "$IGW_ID"
echo "IGW: $IGW_ID"

echo "=== Route table ==="
RT_ID=$(aws ec2 create-route-table --vpc-id "$VPC_ID" \
  --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=$PROJECT_TAG}]" \
  --query 'RouteTable.RouteTableId' --output text)
echo "RT_ID=$RT_ID" >> .lab_state
aws ec2 create-route --route-table-id "$RT_ID" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW_ID"
ASSOCIATION_ID=$(aws ec2 associate-route-table --subnet-id "$SUBNET_ID" --route-table-id "$RT_ID" --query AssociationId --output text)
echo "ASSOCIATION_ID=$ASSOCIATION_ID" >> .lab_state
echo "Route table: $RT_ID"

echo "=== Security group (inbound SSH from one address, default outbound rules) ==="
SG_ID=$(aws ec2 create-security-group --group-name "${PROJECT_TAG}-sg" \
  --description "SOC flow logs lab" --vpc-id "$VPC_ID" \
  --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$PROJECT_TAG}]" \
  --query 'GroupId' --output text)
echo "SG_ID=$SG_ID" >> .lab_state
aws ec2 authorize-security-group-ingress --group-id "$SG_ID" --protocol tcp --port 22 --cidr "$MY_IP"
echo "Security group: $SG_ID"

echo "=== Key pair ==="
aws ec2 create-key-pair --key-name "$KEY_NAME" --output json | python3 -c '
import hashlib, json, re, sys
pair = json.load(sys.stdin)
key_id = pair["KeyPairId"]
if not re.fullmatch(r"key-[0-9a-f]+", key_id):
    raise SystemExit("Unexpected key ID. Check EC2 before retrying.")
with open(".lab_state", "a") as state:
    print("LAB_KEY_ID=" + key_id, file=state)
material = pair["KeyMaterial"].encode()
with open(sys.argv[1] + ".pem", "xb") as pem:
    pem.write(material)
with open(".lab_state", "a") as state:
    print("LAB_PEM_SHA256=" + hashlib.sha256(material).hexdigest(), file=state)
    print("LAB_KEY_NAME=" + sys.argv[1], file=state)
' "$KEY_NAME"
chmod 400 "${KEY_NAME}.pem"
echo "Key saved to ${KEY_NAME}.pem"

echo "=== Launching t3.micro instance ==="
AMI_ID=$(aws ec2 describe-images --owners amazon \
  --filters "Name=name,Values=al2023-ami-2023.*-kernel-*-x86_64" "Name=state,Values=available" \
  --query 'sort_by(Images,&CreationDate)[-1].ImageId' --output text --region "$REGION")

INSTANCE_ID=$(aws ec2 run-instances --image-id "$AMI_ID" --instance-type t3.micro \
  --key-name "$KEY_NAME" --subnet-id "$SUBNET_ID" --security-group-ids "$SG_ID" \
  --metadata-options "HttpTokens=required,HttpEndpoint=enabled" \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$PROJECT_TAG}]" \
  --query 'Instances[0].InstanceId' --output text)
echo "INSTANCE_ID=$INSTANCE_ID" >> .lab_state

echo "Waiting for instance $INSTANCE_ID to reach the running state..."
aws ec2 wait instance-running --instance-ids "$INSTANCE_ID"
PUBLIC_IP=$(aws ec2 describe-instances --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)

echo ""
echo "=== Done ==="
echo "Instance public IP: $PUBLIC_IP"
echo "SSH: ssh -i ${KEY_NAME}.pem ec2-user@${PUBLIC_IP}"
echo "State saved to .lab_state."
