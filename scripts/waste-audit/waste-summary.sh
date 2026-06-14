
#!/usr/bin/env bash
# waste-summary.sh
# Complete waste audit summary script
# Run this to see all identified waste with estimated dollar amounts

set -euo pipefail

echo "═══════════════════════════════════════════════════════════════"
echo "                    WASTE AUDIT SUMMARY                         "
echo "═══════════════════════════════════════════════════════════════"
echo ""

TOTAL_WASTE=0

# =============================================================================
# gp2 volumes
# =============================================================================
GP2_COUNT=$(aws ec2 describe-volumes \
  --filters Name=volume-type,Values=gp2 \
  --query 'length(Volumes)' --output text 2>/dev/null || echo "0")
GP2_GB=$(aws ec2 describe-volumes \
  --filters Name=volume-type,Values=gp2 \
  --query 'sum(Volumes[].Size)' --output text 2>/dev/null || echo "0")
GP2_SAVINGS=$(echo "scale=2; ${GP2_GB:-0} * 0.02" | bc)
echo "📦 gp2 Volumes: $GP2_COUNT volumes, ${GP2_GB}GB"
echo "   → Migrate to gp3: save \$${GP2_SAVINGS}/month"
TOTAL_WASTE=$(echo "$TOTAL_WASTE + $GP2_SAVINGS" | bc)

# =============================================================================
# Unattached EIPs
# =============================================================================
EIP_COUNT=$(aws ec2 describe-addresses \
  --query 'length(Addresses[?!AssociationId])' --output text 2>/dev/null || echo "0")
EIP_WASTE=$(echo "scale=2; ${EIP_COUNT:-0} * 3.65" | bc)
echo ""
echo "🌐 Unattached EIPs: $EIP_COUNT"
echo "   → Release: save \$${EIP_WASTE}/month"
TOTAL_WASTE=$(echo "$TOTAL_WASTE + $EIP_WASTE" | bc)

# =============================================================================
# Stopped instances
# =============================================================================
STOPPED_COUNT=$(aws ec2 describe-instances \
  --filters Name=instance-state-name,Values=stopped \
  --query 'length(Reservations[].Instances[])' --output text 2>/dev/null || echo "0")
STOPPED_WASTE=$(echo "scale=2; ${STOPPED_COUNT:-0} * 8" | bc)
echo ""
echo "⏹️  Stopped Instances: $STOPPED_COUNT"
echo "   → Terminate unused: save ~\$${STOPPED_WASTE}/month (EBS estimate)"
TOTAL_WASTE=$(echo "$TOTAL_WASTE + $STOPPED_WASTE" | bc)

# =============================================================================
# Unattached volumes
# =============================================================================
UNATTACHED_GB=$(aws ec2 describe-volumes \
  --filters Name=status,Values=available \
  --query 'sum(Volumes[].Size)' --output text 2>/dev/null || echo "0")
UNATTACHED_WASTE=$(echo "scale=2; ${UNATTACHED_GB:-0} * 0.08" | bc)
echo ""
echo "💾 Unattached EBS Volumes: ${UNATTACHED_GB}GB"
echo "   → Delete after snapshot: save \$${UNATTACHED_WASTE}/month"
TOTAL_WASTE=$(echo "$TOTAL_WASTE + $UNATTACHED_WASTE" | bc)

# =============================================================================
# Old snapshots (>90 days)
# =============================================================================
OLD_SNAP_GB=$(aws ec2 describe-snapshots \
  --owner-ids $ACCOUNT_ID \
  --query "Snapshots[?StartTime<='$(date -d '90 days ago' +%Y-%m-%dT%H:%M:%S)'].VolumeSize" \
  --output text 2>/dev/null | tr '\t' '\n' | awk '{sum+=$1} END {print sum+0}')
SNAP_WASTE=$(echo "scale=2; ${OLD_SNAP_GB:-0} * 0.05" | bc)
echo ""
echo "📸 Old Snapshots (>90 days): ${OLD_SNAP_GB}GB"
echo "   → Delete: save \$${SNAP_WASTE}/month"
TOTAL_WASTE=$(echo "$TOTAL_WASTE + $SNAP_WASTE" | bc)

# =============================================================================
# NAT Gateway cost
# =============================================================================
NAT_COST=$(aws ce get-cost-and-usage \
  --time-period Start=$START,End=$END \
  --granularity MONTHLY --metrics BlendedCost \
  --filter '{"Dimensions":{"Key":"SERVICE","Values":["Amazon EC2 - NAT Gateway"]}}' \
  --query 'ResultsByTime[0].Total.BlendedCost.Amount' \
  --output text 2>/dev/null || echo "0")
NAT_SAVINGS=$(echo "scale=2; ${NAT_COST:-0} * 0.6" | bc)
echo ""
echo "🌉 NAT Gateway Cost: \$${NAT_COST}/month"
echo "   → VPC Endpoints: save ~\$${NAT_SAVINGS}/month (conservative 60%)"
TOTAL_WASTE=$(echo "$TOTAL_WASTE + $NAT_SAVINGS" | bc)

# =============================================================================
# Summary
# =============================================================================
echo ""
echo "═══════════════════════════════════════════════════════════════"
echo "  TOTAL IDENTIFIED WASTE: ~\$${TOTAL_WASTE}/month"
echo "  ANNUAL OPPORTUNITY:     ~\$$(echo "scale=2; $TOTAL_WASTE * 12" | bc)/year"
echo "═══════════════════════════════════════════════════════════════"
```
