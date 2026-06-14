
#!/usr/bin/env bash
# get-rightsizing-recommendations.sh
# Fetch rightsizing recommendations from Kubecost

set -euo pipefail

echo "📊 Fetching rightsizing recommendations..."

kubectl exec -n kubecost deploy/kubecost-cost-analyzer -- \
  curl -s 'http://localhost:9090/savings/rightSizing?window=7d' | \
  jq -r '.rightSizing[0:15] | .[] | 
    "\(.namespace)/\(.deployment) | CPU: \(.currentCPU)→\(.recommendedCPU) | RAM: \(.currentRAM/1073741824|floor)GB→\(.recommendedRAM/1073741824|floor)GB | Save: $\(.monthlySavings)/month"'

echo ""
echo "💡 To apply a recommendation:"
echo "  kubectl patch deployment <deployment> -n <namespace> -p '{\"spec\":{\"template\":{\"spec\":{\"containers\":[{\"name\":\"<container>\",\"resources\":{\"requests\":{\"cpu\":\"<new-cpu>\",\"memory\":\"<new-memory>\"}}}}]}}}'"
