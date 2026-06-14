
# terraform/modules/kubecost/main.tf
# Kubecost deployment module

variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "kubecost_version" {
  description = "Kubecost Helm chart version"
  type        = string
  default     = "2.0.0"
}

resource "helm_release" "kubecost" {
  name       = "kubecost"
  namespace  = "kubecost"
  chart      = "cost-analyzer"
  repository = "https://kubecost.github.io/cost-analyzer/"
  version    = var.kubecost_version

  create_namespace = true

  set {
    name  = "kubecostToken"
    value = "eks-cost-handbook@example.com"
  }

  set {
    name  = "global.aws.enabled"
    value = "true"
  }

  set {
    name  = "global.aws.cloudIntegrationEnabled"
    value = "true"
  }

  set {
    name  = "prometheus.server.persistentVolume.enabled"
    value = "false"
  }

  set {
    name  = "kubecostProductConfigs.clusterName"
    value = var.cluster_name
  }

  set {
    name  = "kubecostProductConfigs.currencyCode"
    value = "USD"
  }
}

output "kubecost_namespace" {
  value = "kubecost"
}
