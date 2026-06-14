
#!/usr/bin/env bash
# install-kubecost.sh
# Deploy Kubecost on EKS with AWS integration

set -euo pipefail

echo "🔧 Installing Kubecost on EKS..."

# Add Helm repository
helm repo add kubecost https://kubecost.github.io/cost-analyzer/
helm repo update

# Create namespace
kubectl create namespace kubecost --dry-run=client -o yaml | kubectl apply -f -

# Install Kubecost
helm upgrade --install kubecost kubecost/cost-analyzer \
  --namespace kubecost \
  --set kubecostToken="aayostem@eks-cost-handbook" \
  --set global.aws.enabled=true \
  --set global.aws.cloudIntegrationEnabled=true \
  --set prometheus.server.persistentVolume.enabled=false \
  --set kubecostProductConfigs.clusterName="${CLUSTER_NAME:-finops-cluster}" \
  --set kubecostProductConfigs.currencyCode="USD" \
  --wait

echo ""
echo "✅ Kubecost installed successfully"
echo ""
echo "Access the dashboard:"
echo "  kubectl port-forward -n kubecost service/kubecost-cost-analyzer 9090:9090"
echo "  Open http://localhost:9090"
echo ""
echo "Wait 5-10 minutes for metrics to populate."
