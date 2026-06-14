
# readiness-check.sh
# Production readiness validation script
# Run before major deployments

set -euo pipefail

NAMESPACE="${1:-financial-rag}"
PASS=0
FAIL=0
WARN=0

green() { echo "  ✅ $*"; ((PASS++)); }
red()   { echo "  ❌ $*"; ((FAIL++)); }
warn()  { echo "  ⚠️  $*"; ((WARN++)); }
header(){ echo; echo "━━━ $* ━━━"; }

echo "═══════════════════════════════════════════════════"
echo " EKS Cost Optimization — Production Readiness Check"
echo " Namespace: ${NAMESPACE}"
echo " Date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "═══════════════════════════════════════════════════"

# =============================================================================
# 1. Infrastructure
# =============================================================================
header "Infrastructure"

if kubectl cluster-info &>/dev/null; then
  green "Cluster reachable"
else
  red "Cannot reach Kubernetes cluster"
fi

NOT_READY=$(kubectl get nodes --no-headers | grep -v " Ready" | wc -l)
if [ "$NOT_READY" -eq 0 ]; then
  green "All nodes Ready"
else
  red "${NOT_READY} node(s) not Ready"
fi

# =============================================================================
# 2. Application Pods
# =============================================================================
header "Application Pods"

for component in api agent; do
  READY=$(kubectl get pods -n "$NAMESPACE" \
    -l "app.kubernetes.io/component=${component}" \
    --field-selector=status.phase=Running \
    --no-headers 2>/dev/null | wc -l)
  DESIRED=$(kubectl get deployment -n "$NAMESPACE" \
    -l "app.kubernetes.io/component=${component}" \
    -o jsonpath='{.items[0].spec.replicas}' 2>/dev/null || echo 0)
  if [ "$READY" -ge "$DESIRED" ] && [ "$DESIRED" -gt 0 ]; then
    green "${component}: ${READY}/${DESIRED} pods running"
  else
    red "${component}: ${READY}/${DESIRED} pods running"
  fi
done

# =============================================================================
# 3. Karpenter
# =============================================================================
header "Karpenter"

KARPENTER_PODS=$(kubectl get pods -n karpenter --no-headers 2>/dev/null | grep Running | wc -l)
if [ "$KARPENTER_PODS" -ge 1 ]; then
  green "Karpenter running (${KARPENTER_PODS} pod(s))"
else
  red "Karpenter not running"
fi

SPOT_NODES=$(kubectl get nodes -l karpenter.sh/capacity-type=spot --no-headers 2>/dev/null | wc -l)
if [ "$SPOT_NODES" -gt 0 ]; then
  green "Spot nodes detected (${SPOT_NODES})"
else
  warn "No Spot nodes found"
fi

# =============================================================================
# 4. Kubecost
# =============================================================================
header "Kubecost"

KUBECOST_PODS=$(kubectl get pods -n kubecost --no-headers 2>/dev/null | grep Running | wc -l)
if [ "$KUBECOST_PODS" -ge 1 ]; then
  green "Kubecost running (${KUBECOST_PODS} pod(s))"
else
  red "Kubecost not running"
fi

# =============================================================================
# 5. Security
# =============================================================================
header "Security"

ROOT_CONTAINERS=$(kubectl get pods -n "$NAMESPACE" \
  -o jsonpath='{range .items[*]}{range .spec.containers[*]}{.securityContext.runAsUser}{"\n"}{end}{end}' \
  2>/dev/null | grep "^0$" | wc -l)
if [ "$ROOT_CONTAINERS" -eq 0 ]; then
  green "No containers running as root (UID 0)"
else
  red "${ROOT_CONTAINERS} container(s) running as root"
fi

LATEST_IMAGES=$(kubectl get pods -n "$NAMESPACE" \
  -o jsonpath='{range .items[*]}{range .spec.containers[*]}{.image}{"\n"}{end}{end}' \
  2>/dev/null | grep ":latest" | wc -l)
if [ "$LATEST_IMAGES" -eq 0 ]; then
  green "No :latest image tags in production"
else
  red "${LATEST_IMAGES} container(s) using :latest tag"
fi

# =============================================================================
# 6. Cost Optimization
# =============================================================================
header "Cost Optimization"

# Check for gp2 volumes
GP2_COUNT=$(aws ec2 describe-volumes --filters Name=volume-type,Values=gp2 --query 'length(Volumes)' --output text 2>/dev/null || echo 0)
if [ "$GP2_COUNT" -eq 0 ]; then
  green "No gp2 volumes (all migrated to gp3)"
else
  warn "${GP2_COUNT} gp2 volume(s) remaining — migrate to gp3 for 20% savings"
fi

# Check for unattached EIPs
EIP_COUNT=$(aws ec2 describe-addresses --query 'length(Addresses[?!AssociationId])' --output text 2>/dev/null || echo 0)
if [ "$EIP_COUNT" -eq 0 ]; then
  green "No unattached Elastic IPs"
else
  warn "${EIP_COUNT} unattached EIP(s) — release to save \$3.65/month each"
fi

# =============================================================================
# Summary
# =============================================================================
echo
echo "═══════════════════════════════════════════════════"
echo " Results: ✅ ${PASS} passed  ❌ ${FAIL} failed  ⚠️  ${WARN} warnings"
echo "═══════════════════════════════════════════════════"

if [ "$FAIL" -gt 0 ]; then
  echo " Status: NOT PRODUCTION READY — resolve failures before deploying"
  exit 1
elif [ "$WARN" -gt 0 ]; then
  echo " Status: REVIEW WARNINGS before proceeding"
  exit 0
else
  echo " Status: PRODUCTION READY ✅"
  exit 0
fi
