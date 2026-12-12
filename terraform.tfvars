
# AWS
aws_region  = "us-east-1"
aws_profile = "n00shy-devops"

project_name = "fullcycle-devops"

# Network
vpc_cidr = "10.0.0.0/16"

availability_zones = [
  "us-east-1a",
  "us-east-1b"
]

public_subnet_a_cidrs = [
  "10.0.1.0/24"
]

public_subnet_b_cidrs = [
  "10.0.2.0/24"
]

private_subnet_a_cidrs = [
  "10.0.11.0/24"
]

private_subnet_b_cidrs = [
  "10.0.12.0/24"
]
enable_nat_gateway = true
single_nat_gateway = true

# EKS
cluster_name    = "fullcycle-devops"
cluster_version = "1.35"

node_group_name    = "fullcycle-devops-nodes"
node_instance_type = "t3.medium"

cluster_endpoint_public_access_cidrs = [
  "156.206.114.11/32"
]

node_desired_size = 2
node_min_size     = 2
node_max_size     = 2
node_disk_size    = 25

# RDS
db_name           = "fullcycle"
db_username       = "dbadmin"
db_instance_class = "db.t3.micro"
