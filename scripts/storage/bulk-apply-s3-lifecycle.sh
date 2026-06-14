
set -euo pipefail

echo "🔍 Finding S3 buckets without lifecycle policies..."

DEFAULT_LIFECYCLE='{
  "Rules": [{
    "ID": "finops-tiering",
    "Status": "Enabled",
    "Filter": {"ObjectSizeGreaterThan": 131072},
    "Transitions": [
      {"Days": 30,  "StorageClass": "STANDARD_IA"},
      {"Days": 90,  "StorageClass": "GLACIER_INSTANT_RETRIEVAL"},
      {"Days": 365, "StorageClass": "DEEP_ARCHIVE"}
    ],
    "Expiration": {"Days": 730},
    "NoncurrentVersionTransitions": [
      {"NoncurrentDays": 30, "StorageClass": "STANDARD_IA"},
      {"NoncurrentDays": 90, "StorageClass": "GLACIER_INSTANT_RETRIEVAL"}
    ],
    "NoncurrentVersionExpiration": {"NoncurrentDays": 365},
    "AbortIncompleteMultipartUpload": {"DaysAfterInitiation": 7}
  }]
}'

BUCKETS=$(aws s3api list-buckets --query 'Buckets[].Name' --output text | tr '\t' '\n')

for BUCKET in $BUCKETS; do
    # Check if bucket already has a lifecycle policy
    HAS_LIFECYCLE=$(aws s3api get-bucket-lifecycle-configuration --bucket $BUCKET 2>/dev/null | jq '.Rules | length' || echo "0")
    
    if [ "$HAS_LIFECYCLE" = "0" ]; then
        echo "📦 Applying lifecycle policy to: $BUCKET"
        aws s3api put-bucket-lifecycle-configuration \
            --bucket $BUCKET \
            --lifecycle-configuration "$DEFAULT_LIFECYCLE"
    else
        echo "✅ Skipping (has $HAS_LIFECYCLE rules): $BUCKET"
    fi
done

echo ""
echo "✅ Lifecycle policies applied to all unprotected buckets"
