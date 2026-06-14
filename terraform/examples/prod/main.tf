
# terraform/examples/prod/main.tf
# Production example using all modules

terraform {
  required_version = ">= 1.5.0"
  backend "s3" {
    bucket         = "your-tfstate-bucket"
    key            = "prod/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "terraform-locks"
  }
}

provider "aws" {
  region = "us-east-1"
}

provider "kubernetes" {
  host                   = module.eks.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_ca_certificate)
  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", module.eks.cluster_name]
  }
}

# VPC (using existing or create new)
data "aws_vpc" "main" {
  tags = {
    Name = "eks-vpc"
  }
}

data "aws_subnets" "private" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.main.id]
  }
  tags = {
    Tier = "private"
  }
}

# EKS Cluster
module "eks" {
  source = "../../modules/eks-cluster"

  cluster_name        = "cost-optimized-prod"
  vpc_id              = data.aws_vpc.main.id
  private_subnet_ids  = data.aws_subnets.private.ids
}

# Karpenter IAM
module "karpenter_iam" {
  source = "../../modules/karpenter-iam"

  cluster_name       = module.eks.cluster_name
  oidc_provider_arn  = module.eks.oidc_provider_arn
}

# Kubecost
module "kubecost" {
  source = "../../modules/kubecost"

  cluster_name = module.eks.cluster_name
}

output "cluster_name" {
  value = module.eks.cluster_name
}

output "karpenter_role_arn" {
  value = module.karpenter_iam.karpenter_controller_role_arn
  sensitive = true
}
