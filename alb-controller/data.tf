data "aws_eks_cluster" "target" {
  name = var.cluster_name
}

data "aws_iam_role" "load_balancer_controller" {
  name = var.load_balancer_controller_role_name
}
