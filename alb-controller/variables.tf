variable "aws_region" {
  description = "AWS region containing the EKS cluster."
  type        = string
  default     = "us-east-1"
}

variable "cluster_name" {
  description = "Name of the existing EKS cluster."
  type        = string
  default     = "fullcycle-devops"
}

variable "load_balancer_controller_role_name" {
  description = "Name of the existing IAM role used by the controller through IRSA. This role is read-only from this Terraform root."
  type        = string
  default     = "CloudOpsEKSLoadBalancerControllerRole"
}
