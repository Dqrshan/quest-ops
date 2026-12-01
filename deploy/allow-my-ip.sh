#!/usr/bin/env bash
# Home IPs change. This points the security group's SSH rule at your current IP and removes the old ones.
#   SG=sg-xxxxxxxx deploy/allow-my-ip.sh
set -euo pipefail
SG="${SG:?Set SG to the security group id}"
REGION="${REGION:-$(aws configure get region)}"
ME="$(curl -fsS https://checkip.amazonaws.com | tr -d '[:space:]')/32"

old=$(aws ec2 describe-security-group-rules --region "$REGION" --filters "Name=group-id,Values=$SG" \
  --query "SecurityGroupRules[?FromPort==\`22\` && !IsEgress && CidrIpv4!=\`$ME\`].CidrIpv4" --output text)

if ! aws ec2 describe-security-group-rules --region "$REGION" --filters "Name=group-id,Values=$SG" \
  --query "SecurityGroupRules[?FromPort==\`22\` && CidrIpv4==\`$ME\`]" --output text | grep -q .; then
  aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$SG" \
    --ip-permissions "IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges=[{CidrIp=$ME,Description=ssh-admin}]" >/dev/null
fi
for cidr in $old; do
  aws ec2 revoke-security-group-ingress --region "$REGION" --group-id "$SG" \
    --ip-permissions "IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges=[{CidrIp=$cidr}]" >/dev/null
done
echo "SSH now allowed from $ME only."
