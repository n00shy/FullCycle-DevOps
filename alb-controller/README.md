# AWS Load Balancer Controller (Terraform)

This is a separate Terraform root from the AWS infrastructure stack. Run it only after the EKS cluster exists and your current AWS identity can access the Kubernetes API.

It manages the Helm release in `kube-system` and reads the existing IAM role `CloudOpsEKSLoadBalancerControllerRole`. It does **not** create, update, or delete IAM roles or policies.

## Prerequisites

- AWS CLI v2 authenticated to the account and region containing the cluster.
- Terraform >= 1.5.0.
- The EKS cluster already exists.
- The existing IAM role is configured for IRSA and trusts the cluster's OIDC provider for:
  `system:serviceaccount:kube-system:aws-load-balancer-controller`.
- The IAM role already has the AWS Load Balancer Controller policy.

Check the role trust policy before applying:

```bash
aws iam get-role \
  --role-name CloudOpsEKSLoadBalancerControllerRole \
  --query 'Role.AssumeRolePolicyDocument'
```

This Terraform stack intentionally does not change that role. If its trust policy is not configured for IRSA, stop and resolve the role design separately before installing the chart.

## Initialize and adopt the existing release

```bash
cd alb-controller
terraform init
```

Check whether the existing controller is already managed by Helm:

```bash
helm list -n kube-system
```

If the controller is already installed as a Helm release named `aws-load-balancer-controller` in `kube-system`, import it before planning:

```bash
terraform import helm_release.aws_load_balancer_controller kube-system/aws-load-balancer-controller
```

If no such Helm release exists, skip the import step.

Then review and apply:

```bash
terraform fmt -check
terraform validate
terraform plan
terraform apply
```

The chart version remains pinned to `3.8.0`. The service account uses the existing IAM role through its IRSA annotation.
