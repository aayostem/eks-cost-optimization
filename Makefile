
# Makefile for 2026 EKS Cost Optimization Handbook
# Usage: make <target>

.PHONY: help audit kubecost karpenter spot storage database network all verify clean

# Default target
help:
	@echo "Available targets:"
	@echo "  make audit        - Run waste audit (find all waste)"
	@echo "  make kubecost     - Deploy Kubecost"
	@echo "  make karpenter    - Deploy Karpenter"
	@echo "  make spot         - Deploy Spot engineering components"
	@echo "  make storage      - Apply S3 and ECR lifecycle policies"
	@echo "  make database     - Deploy RDS scheduler and purchase RIs"
	@echo "  make network      - Create VPC Endpoints"
	@echo "  make all          - Run all optimizations in sequence"
	@echo "  make verify       - Run production readiness check"
	@echo "  make clean        - Remove temporary files"

# Phase 1: Waste Audit
audit:
	@echo "Running waste audit..."
	@./scripts/waste-audit/find-gp2-volumes.sh
	@./scripts/waste-audit/find-unattached-eips.sh
	@./scripts/waste-audit/find-stopped-instances.sh
	@./scripts/waste-audit/find-unattached-volumes.sh
	@./scripts/waste-audit/find-old-snapshots.sh
	@./scripts/waste-audit/waste-summary.sh

# Phase 2: Kubecost
kubecost:
	@echo "Deploying Kubecost..."
	@./scripts/kubecost/install-kubecost.sh
	@echo "Waiting for Kubecost to be ready..."
	@kubectl wait --for=condition=available deployment/kubecost-cost-analyzer -n kubecost --timeout=300s
	@./scripts/kubecost/get-cost-by-namespace.sh
	@./scripts/kubecost/get-rightsizing-recommendations.sh

# Phase 3: Karpenter
karpenter:
	@echo "Deploying Karpenter..."
	@./scripts/karpenter/create-iam-roles.sh
	@./scripts/karpenter/install-karpenter.sh
	@./scripts/karpenter/create-ec2nodeclass.sh
	@./scripts/karpenter/create-nodepools.sh
	@echo "Karpenter deployed. Run 'make test-karpenter' to verify."

test-karpenter:
	@./scripts/karpenter/test-scale-out.sh
	@./scripts/karpenter/test-consolidation.sh

# Phase 4: Spot Engineering
spot:
	@echo "Deploying Spot engineering components..."
	@./scripts/spot-engineering/deploy-checkpoint-manager.sh
	@kubectl apply -f scripts/spot-engineering/training-pdb.yaml
	@echo "Spot components deployed. Update your training code with checkpoint_manager.py"

# Phase 5: Storage Optimization
storage:
	@echo "Applying storage lifecycle policies..."
	@./scripts/storage/bulk-apply-s3-lifecycle.sh
	@./scripts/storage/apply-ecr-lifecycle.sh
	@python3 scripts/storage/calculate-s3-savings.py

# Phase 6: Database Optimization
database:
	@echo "Optimizing databases..."
	@./scripts/database/deploy-rds-scheduler.sh
	@./scripts/database/tag-dev-databases.sh
	@python3 scripts/database/ri-calculator.py

# Phase 7: Network Optimization
network:
	@echo "Creating VPC Endpoints..."
	@./scripts/network/create-vpc-endpoints.sh
	@./scripts/network/verify-endpoints.sh

# Run all optimizations
all: audit kubecost karpenter spot storage database network verify

# Production readiness check
verify:
	@echo "Running production readiness check..."
	@./scripts/production-readiness/readiness-check.sh
	@./scripts/production-readiness/validate-evidence.sh
	@./scripts/production-readiness/generate-report.sh

# Clean up temporary files
clean:
	@echo "Cleaning up temporary files..."
	@find . -name "*.tmp" -type f -delete
	@find . -name "*.log" -type f -delete
	@echo "Done."

# Generate savings report
report:
	@echo "Generating savings report..."
	@./scripts/production-readiness/generate-report.sh
	@cat savings-report.txt
