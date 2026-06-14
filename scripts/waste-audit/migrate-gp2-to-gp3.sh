
#!/usr/bin/env bash
# migrate-gp2-to-gp3.sh
# Migrate all gp2 volumes to gp3
# Zero downtime. 20% savings. One command.

set -euo pipefail

echo "🔍 Finding all gp2 volumes..."

VOLUMES=$(aws ec2 describe-volumes \
  --filters Name=volume-type,Values=gp2 \
  --query 'Volumes[].VolumeId' \
  --output text)

if [ -z "$VOLUMES" ]; then
    echo "✅ No gp2 volumes found. Nothing to migrate."
    exit 0
fi

COUNT=$(echo $VOLUMES | wc -w)
echo "Found $COUNT gp2 volume(s)"
echo ""

for VOL_ID in $VOLUMES; do
    SIZE=$(aws ec2 describe-volumes --volume-ids $VOL_ID --query 'Volumes[0].Size' --output text)
    echo "📀 Migrating $VOL_ID (${SIZE}GB) to gp3..."

    aws ec2 modify-volume \
        --volume-id $VOL_ID \
        --volume-type gp3 \
        --iops 3000 \
        --throughput 125 \
        --output text

    echo "   ✅ Migration initiated for $VOL_ID"
    echo ""
done

echo "═══════════════════════════════════════════════════════════════"
echo "✅ All gp2 volumes submitted for migration."
echo ""
echo "Monitor progress with:"
echo "  aws ec2 describe-volumes-modifications --volume-ids <volume-id>"
echo ""
echo "Migration states: modifying → optimizing → completed"
echo "Volumes are usable throughout the entire process."
echo "═══════════════════════════════════════════════════════════════"

