
# Introduction

## Why This Handbook Exists

Cloud cost optimization is broken. Most companies accept their AWS bill as a fixed cost. They pay for overprovisioned instances. They pay for unattached volumes. They pay for NAT Gateway traffic that could be free. They pay for idle compute that does nothing.

The average startup wastes 30-60% of their cloud spend. Not because they have bad engineers. Because they set it up once and never looked again.

This handbook fixes that.

## What Makes This Different

**It's actionable.** Every chapter includes commands you can run today. Not theory. Not slides. Code.

**It's tested.** Every script has been run in production. Every configuration has saved real money.

**It's complete.** From waste audit to Kubecost to Karpenter to Spot engineering to storage optimization to production readiness.

## The Stack

| Component | Purpose |
|-----------|---------|
| EKS | Kubernetes cluster |
| Kubecost | Cost visibility and rightsizing |
| Karpenter | Node autoscaling with price optimization |
| Spot Instances | 70-90% cheaper compute for fault-tolerant workloads |
| S3 Lifecycle Policies | Automatic data tiering |
| RDS Stop/Start | 63% savings on dev databases |
| VPC Endpoints | Free traffic to S3 and DynamoDB |

## The Numbers

| Phase | Savings | Time |
|-------|---------|------|
| Waste Audit | 5-15% | 1 hour |
| Kubecost Rightsizing | 30-50% of compute | 1 hour |
| Karpenter | 25-35% of compute | 2 hours |
| Spot Engineering | 70-90% of ML compute | 4 hours |
| Storage Optimization | 60-80% of storage | 1 hour |
| Database Optimization | 40-60% of DB cost | 1.5 hours |

## Who This Is For

- Platform engineers responsible for EKS clusters
- DevOps engineers who want to reduce cloud costs
- Engineering leaders who want to understand where money goes
- ML engineers running training workloads on Spot

## Prerequisites

- AWS account with billing access
- EKS cluster (or access to create one)
- kubectl configured
- Helm installed

## How to Use This Handbook

1. Read the chapter
2. Run the commands
3. Verify the results
4. Move to the next chapter

Do not skip the verification steps. The numbers are real. The savings compound.

Let's begin.
