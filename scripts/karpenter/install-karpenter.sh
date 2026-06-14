
#!/usr/bin/env bash
# install-karpenter.sh
# Deploy Karpenter on EKS with full IAM configuration

set -euo pipefail

echo "🚀 Installing Karpenter on EKS..."

# Set version
export KARPENTER_VERSION="v0.37.0"

# Add Helm repository
helm repo add karpenter https://charts.karpenter.sh
helm repo update

# Create namespace
kubectl create namespace karpenter --dry-run=client -o yaml | kubectl apply -f -

# Install Karpenter
helm upgrade --install karpenter oci://public.ecr.aws/karpenter/karpenter \
  --version "${KARPENTER_VERSION}" \
  --namespace karpenter \
  --set "settings.clusterName=${CLUSTER_NAME}" \
  --set "settings.interruptionQueue=${CLUSTER_NAME}" \
  --set "serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn=${KARPENTER_ROLE_ARN:-}" \
  --set controller.resources.requests.cpu=1 \
  --set controller.resources.requests.memory=1Gi \
  --set controller.resources.limits.cpu=1 \
  --set controller.resources.limits.memory=1Gi \
  --wait

echo ""
echo "✅ Karpenter installed successfully"
echo ""
echo "Verify installation:"
echo "  kubectl get pods -n karpenter"
echo "  kubectl logs -n karpenter -l app.kubernetes.io/name=karpenter --tail=20"
