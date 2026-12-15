resource "helm_release" "aws_load_balancer_controller" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = "3.8.0"
  namespace  = "kube-system"

  values = [
    yamlencode({
      clusterName = data.aws_eks_cluster.target.name
      region      = var.aws_region
      vpcId       = data.aws_eks_cluster.target.vpc_config[0].vpc_id

      serviceAccount = {
        create = true
        name   = "aws-load-balancer-controller"
        annotations = {
          "eks.amazonaws.com/role-arn" = data.aws_iam_role.load_balancer_controller.arn
        }
      }
    })
  ]

  wait    = true
  timeout = 600
}
