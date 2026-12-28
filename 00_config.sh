# Source this file from the lab scripts (do not run directly).
export REGION="us-east-1"
export AWS_REGION="$REGION" AWS_DEFAULT_REGION="$REGION" AWS_PAGER=""
export VPC_CIDR="10.0.0.0/16"
export SUBNET_CIDR="10.0.1.0/24"
export PROJECT_TAG="soc-flowlogs-lab"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
[[ $ACCOUNT_ID =~ ^[0-9]{12}$ ]] || return 1
BUCKET_NAME="flowlogs-lab-${ACCOUNT_ID}-${REGION}"
KEY_NAME="${PROJECT_TAG}-key"
