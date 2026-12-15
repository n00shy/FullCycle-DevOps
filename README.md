# FullCycle DevOps

A three-tier Notes application (React frontend, Spring Boot API, PostgreSQL) deployed to Amazon EKS, with the AWS foundation (VPC, EKS managed node group, private RDS) provisioned by modular Terraform. It is a learning and portfolio project: it shows the whole path from `docker compose up` on a laptop to a running deployment behind a load balancer, and it is written so someone studying the same material can follow it end to end.

**This is a lab, not a production reference.** The architecture is deliberately cheap and small, and several choices would be wrong for real traffic. They are listed here so nobody copies the repo expecting production behaviour.

| Area | What this repo does | What production would need |
|---|---|---|
| Database availability | Single-AZ RDS, `db.t3.micro` | Multi-AZ, larger instance class |
| Backups | Backup retention `0`, no final snapshot, deletion protection off | Automated backups, point-in-time recovery, deletion protection |
| TLS | HTTP only. The ALB has no certificate and no HTTPS listener | ACM certificate, HTTPS listener, HTTP to HTTPS redirect |
| NAT | One NAT gateway for both private subnets, and it is always created | One NAT gateway per Availability Zone, or VPC endpoints |
| Sessions | Configured for Spring Session JDBC in PostgreSQL, with tables managed by Flyway | Verify shared-session behaviour across backend replicas |
| Container images | Built and pushed by hand, mutable `:v1` tags | CI-built images tagged by commit SHA |
| Terraform state | Local `terraform.tfstate` | S3 backend with DynamoDB locking |
| IAM | Roles are looked up by name, not created | Roles and policies defined in code |

## Screenshot

![FullCycle Notes running on EKS](docs/screenshot-notes.jpg)

The Notes app served through the ALB, with the backend and frontend pods running in the cluster. Captured on 2026-12-12; the demo stack was destroyed afterwards, so the address shown in the screenshot no longer resolves.

## Architecture

```
                        Internet
                           |
                           v
        Application Load Balancer  (created by the Ingress, internet-facing)
                  |                              |
            /api/*|                              |/*
                  v                              v
      backend Service :8080            frontend Service :80
      Spring Boot pods                 nginx + React build
                  |                              |
                  |                              | /api/*      -> backend Service
                  |                              | /actuator/* -> backend Service
                  |                              |
                  v                              |
      Amazon RDS for PostgreSQL  <---------------+
      (private subnets)
```

- The load balancer sits in the public subnets. Requests to `/api/*` go straight to the backend Service; everything else goes to the frontend, whose nginx serves the React build and proxies API and Actuator calls to the backend Service.
- Both workloads run in the `fullcycle-devops` namespace. The EKS nodes are in private subnets, so there is no inbound path to them except through the load balancer.
- The backend reaches PostgreSQL over JDBC on port 5432. RDS is not publicly accessible; its security group accepts traffic only from the EKS node security group.
- Outbound traffic from the private subnets leaves through a single NAT gateway.

### Components

| Layer | Technology | Runs where |
|---|---|---|
| Frontend | React 18, TypeScript, Vite, served by nginx | EKS Deployment, 2 replicas |
| Backend | Java 21, Spring Boot 3.5, Spring Security, Spring Session JDBC, Flyway, Actuator | EKS Deployment, 2 replicas |
| Database | PostgreSQL 16 on Amazon RDS | Private subnets |
| Networking | VPC `10.0.0.0/16`, 2 public and 2 private subnets in 2 AZs, IGW, one NAT gateway | Terraform `modules/network` |
| Cluster | EKS, managed node group of `t3.medium` nodes, Pod Identity agent | Terraform `modules/eks` |
| Ingress | AWS Load Balancer Controller with an `alb` IngressClass | Installed in the cluster, `kube-system` |

The application itself has user registration and login, per-user notes with create/read/update/delete, search and category filtering, an admin area for users and audit events, and an audit record for every note change. Schema changes are Flyway migrations and Hibernate runs with `ddl-auto: validate`, so the database shape is never created by the ORM.

## Repository layout

```
.
├── main.tf                  # root module: calls network, iam, eks, rds
├── providers.tf             # AWS provider (region from var.aws_region)
├── versions.tf              # Terraform >= 1.5.0, AWS provider ~> 6.0
├── var.tf                   # root variables
├── terraform.tfvars         # example values, edit before applying
├── outputs.tf               # VPC, subnets, cluster, RDS endpoint
├── modules/
│   ├── network/             # VPC, subnets, IGW, NAT, route tables
│   ├── iam/                 # data lookups for existing EKS roles
│   ├── eks/                 # cluster, managed node group, Pod Identity
│   └── rds/                 # subnet group, security group, PostgreSQL instance
├── alb-controller/          # separate Terraform root for the AWS LBC Helm release
├── backend/                 # Spring Boot API + Dockerfile + tests
├── frontend/                # React app + Dockerfile + nginx config
├── k8s/                     # namespace, config, secret example, deployments,
│                            # services, ingress
└── docker-compose.yml       # local stack: Postgres, backend, frontend
```

## Quickstart

The path below provisions real AWS resources and will cost money while they exist. Read the cost section before you start.

### 0. Prerequisites

- An AWS account and an identity with permission to create VPC, EKS, EC2, IAM lookup and RDS resources.
- AWS CLI v2 configured (`aws sts get-caller-identity` should return your account).
- Terraform `>= 1.5.0`.
- `kubectl`.
- Docker, if you want to build your own images.
- The IAM roles named in `modules/iam/main.tf` must already exist in the account: `CloudOpsEKSClusterRole`, `CloudOpsEKSNodeRole`, `CloudOpsEKSCNIRole`, `CloudOpsEKSLoadBalancerControllerRole`. The module reads them, it does not create them, so a fresh account needs them made first with the usual EKS cluster, node, VPC CNI and load balancer controller policies.

### 1. Clone

```bash
git clone https://github.com/n00shy/FullCycle-DevOps.git
cd FullCycle-DevOps
```

### 2. Set your inputs

The committed `terraform.tfvars` is an example. Two values must change before anything else works:

```bash
# your current public IPv4, so the EKS API endpoint is reachable from your machine
curl -4 https://checkip.amazonaws.com
```

Edit `terraform.tfvars` and replace this line:

```hcl
cluster_endpoint_public_access_cidrs = [
  "your ip/32"
]
```

with your own address in CIDR form, for example:

```hcl
cluster_endpoint_public_access_cidrs = [
  "203.0.113.10/32"
]
```

The placeholder is not a valid CIDR, so `terraform plan` fails until you replace it. That is on purpose: the EKS API endpoint should never be opened to the world by default.

Set the database password as an environment variable instead of writing it into the file:

```bash
export TF_VAR_db_password='choose-a-long-password'
```

`aws_profile` in the file is not read by the provider. To select a named AWS profile, export it instead:

```bash
export AWS_PROFILE=your-profile
```

### 3. Provision AWS

```bash
terraform init
terraform fmt -recursive
terraform validate
terraform plan
terraform apply
```

Expect roughly ten to fifteen minutes, most of it the EKS cluster and RDS instance.

### 4. Point kubectl at the cluster

```bash
aws eks update-kubeconfig --region us-east-1 --name fullcycle-devops
kubectl get nodes -o wide
kubectl get pods -n kube-system
```

Nodes should reach `Ready`, the `aws-node` CNI pods and CoreDNS should be running.

### 5. Build and push your own images

The manifests reference images under a personal Docker Hub account. Build your own and point the manifests at them:

```bash
export DOCKERHUB_USER=your-dockerhub-user

docker build -t "$DOCKERHUB_USER/backend-fullcycle:v1" backend
docker build -t "$DOCKERHUB_USER/frontend-fullcycle:v1" frontend

docker login
docker push "$DOCKERHUB_USER/backend-fullcycle:v1"
docker push "$DOCKERHUB_USER/frontend-fullcycle:v1"
```

Update the two image references. On Linux:

```bash
sed -i "s|n00shy/backend-fullcycle:v1|$DOCKERHUB_USER/backend-fullcycle:v1|" k8s/backend.yml
sed -i "s|n00shy/forntend-fullcycle:v1|$DOCKERHUB_USER/frontend-fullcycle:v1|" k8s/frontend.yml
```

On macOS, add an empty backup suffix: `sed -i '' "s|...|...|" k8s/backend.yml`.

### 6. Manage the AWS Load Balancer Controller

After EKS is ready, manage the controller from its separate Terraform root. If the existing controller was installed as a Helm release, import it into this state before applying; see [alb-controller/README.md](alb-controller/README.md) for the exact commands. This stack uses the existing `CloudOpsEKSLoadBalancerControllerRole` through IRSA and does not modify IAM.

Once the controller is healthy, create the namespace, the config, and the secret, then apply the workloads:

```bash
kubectl apply -f k8s/namespace.yml
kubectl apply -f k8s/serviceaccount.yml
```

Put the real RDS endpoint into the ConfigMap. The endpoint already includes the port:

```bash
RDS_ENDPOINT="$(terraform output -raw rds_endpoint)"
echo "$RDS_ENDPOINT"
```

Edit `k8s/config-map.yml` and set:

```yaml
SPRING_DATASOURCE_URL: "jdbc:postgresql://<rds-endpoint>/fullcycle"
```

Then create the secret from your shell, not from a file:

```bash
kubectl create secret generic backend-secret -n fullcycle-devops \
  --from-literal=DB_PASSWORD="$TF_VAR_db_password" \
  --from-literal=APP_BOOTSTRAP_ADMIN_PASSWORD='choose-a-12-to-72-character-admin-password' \
  --dry-run=client -o yaml | kubectl apply -f -
```

The committed `k8s/secret.yml` holds placeholders only. Do not apply it over a working secret, and never commit real values.

Apply the workloads:

```bash
kubectl apply -f k8s/config-map.yml
kubectl apply -f k8s/backend.yml -f k8s/backendsvc.yml
kubectl apply -f k8s/frontend.yml -f k8s/frontendsvc.yml
kubectl apply -f k8s/ingress.yml
```

### 7. Verify

```bash
kubectl get pods -n fullcycle-devops -o wide
kubectl get ingress -n fullcycle-devops
```

Wait for the load balancer address, then open it in a browser. The backend has a startup, readiness and liveness probe against Actuator, so pods that cannot reach the database stay in `CrashLoopBackOff` or fail readiness instead of serving errors:

```bash
kubectl logs -n fullcycle-devops deploy/backend --tail=100
kubectl describe pod -n fullcycle-devops -l app=backend
```

Registration is open, so you can create your own account from the login screen. The bootstrap admin from step 6 is created only when the users table is empty.

### 8. Or run it locally

The Compose stack needs no AWS account and is the fastest way to see the app:

```bash
docker compose up -d --build
docker compose ps
```

Open http://localhost. The frontend is on host port 80 and the backend is published on host port 8082 for direct testing. Local defaults are in `docker-compose.yml`: database `fullcycle_notes`, user `notes_user`. Stop with `docker compose down`, or `docker compose down -v` to delete the local database volume as well.

## Terraform modules

| Module | Creates | Notes |
|---|---|---|
| `network` | VPC, 2 public subnets, 2 private subnets, internet gateway, one NAT gateway, route tables and associations | Public subnets are tagged `kubernetes.io/role/elb`, private ones `kubernetes.io/role/internal-elb` |
| `iam` | Nothing. Reads existing roles | `data` lookups for the four `CloudOpsEKS*` roles |
| `eks` | EKS cluster, managed node group, `eks-pod-identity-agent` add-on, Pod Identity association for `aws-node` | Cluster endpoint is private and public; public access limited to the CIDR list |
| `rds` | DB subnet group, security group, PostgreSQL instance | Encrypted storage, not publicly accessible, ingress only from the EKS node security group |

Root outputs: `vpc_id`, `public_subnet_ids`, `private_subnet_ids`, `eks_cluster_name`, `eks_cluster_endpoint`, `eks_node_group_name`, `rds_endpoint`.

### Variables that do something

| Variable | Used by | Meaning |
|---|---|---|
| `aws_region` | provider | AWS region for every resource |
| `project_name` | network, eks, rds | Prefix for names, and the EKS cluster name |
| `vpc_cidr` | network | VPC CIDR block |
| `availability_zones` | network | Two AZs, one per subnet pair |
| `public_subnet_a_cidrs` | network | Only the first element is used, one CIDR per subnet |
| `public_subnet_b_cidrs` | network | Same, second public subnet |
| `private_subnet_a_cidrs` | network | Same, first private subnet |
| `private_subnet_b_cidrs` | network | Same, second private subnet |
| `cluster_version` | eks | Kubernetes version for the cluster |
| `node_instance_type` | eks | Worker instance type |
| `node_desired_size` | eks | Node group desired size |
| `node_min_size` | eks | Node group minimum |
| `node_max_size` | eks | Node group maximum |
| `cluster_endpoint_public_access_cidrs` | eks | CIDR allowlist for the public EKS API endpoint |
| `db_name` | rds | Initial database name, also used by the app config |
| `db_username` | rds | Master username, also used by the app config |
| `db_password` | rds | Master password. Sensitive. Supply with `TF_VAR_db_password` |
| `db_instance_class` | rds | RDS instance class |

Six variables are declared in `var.tf` but nothing reads them yet: `aws_profile`, `cluster_name`, `node_group_name`, `node_disk_size`, `enable_nat_gateway`, `single_nat_gateway`. Two consequences worth knowing: the NAT gateway is always created whatever `enable_nat_gateway` says, and node disk size is fixed at 25 GB in `modules/eks/main.tf` rather than taken from `node_disk_size`. The cluster and node group are named from `project_name`.

## Kubernetes manifests

| File | Purpose |
|---|---|
| `namespace.yml` | Namespace `fullcycle-devops` |
| `serviceaccount.yml` | Service account `backend-sa` |
| `config-map.yml` | `backend-config`: JDBC URL, DB username, bootstrap admin username and email |
| `secret.yml` | `backend-secret`: database password and bootstrap admin password. Placeholders only |
| `backend.yml` | Backend Deployment: 2 replicas, port 8080, Actuator probes, requests and limits |
| `backendsvc.yml` | ClusterIP Service on port 8080 |
| `frontend.yml` | Frontend Deployment: 2 replicas, nginx on port 80, probes on `/` |
| `frontendsvc.yml` | ClusterIP Service on port 80 |
| `ingress.yml` | ALB Ingress: `/api` to the backend, `/` to the frontend |

The backend takes `DB_USERNAME` and `DB_PASSWORD` from the environment. The JDBC URL can come from either `DB_URL` (what `docker-compose.yml` sets) or `SPRING_DATASOURCE_URL` (what the ConfigMap sets). Both work because environment variables take precedence over `application.yml`.

## Cost

Everything here bills by the hour while it exists:

- The EKS control plane, per cluster.
- Two `t3.medium` worker nodes and their EBS volumes.
- One NAT gateway plus its Elastic IP.
- One `db.t3.micro` RDS instance with 20 GB of gp3 storage.
- Public IPv4 addresses.

Use the AWS pricing calculator for current numbers, and destroy the stack when you are done (see Cleanup). The single NAT gateway and the small RDS class are the two biggest cost reductions compared with a standard layout.

## Known limitations and roadmap

These are real gaps, not future polish:

- **IAM is not in code.** `modules/iam` reads four existing roles by name, so the repo cannot be applied to an empty account as it stands.
- **No remote state.** There is no `backend` block, so state lives on the machine that ran `apply`.
- **No CI or CD on the main branch.** Images are built and pushed by hand with a mutable `:v1` tag, and the Deployments use `imagePullPolicy: IfNotPresent`, so a re-pushed tag is not picked up by a running cluster.
- **Sessions use Spring Session JDBC.** Flyway creates the shared PostgreSQL session tables in `V2__spring_session.sql`; verify login persistence across backend replicas before relying on horizontal scaling.
- **Actuator is too open.** The security config permits all Actuator endpoints and the frontend nginx proxies `/actuator/`, so metrics are reachable through the load balancer. Only the health endpoints should be public.
- **No TLS.** No certificate on the ALB, and `SESSION_COOKIE_SECURE` is not set, so it defaults to false.
- **Database durability.** Single-AZ, backup retention 0, no final snapshot, deletion protection off.
- **No monitoring stack.** The app exposes Prometheus-format metrics, but nothing scrapes them; there is no Prometheus, Grafana or alerting.
- **Kubernetes hardening.** No `securityContext`, no NetworkPolicy, no PodDisruptionBudget, no pod anti-affinity. `serviceaccount.yml` creates `backend-sa`, but the Deployment does not reference it. The ALB health check path is set once for the whole Ingress, so the backend target group is checked on `/`.
- **No `.dockerignore`** in `backend/` or `frontend/`, so the build context includes whatever is in the directory.
- **Example inputs that must be replaced:** the placeholder CIDR in `terraform.tfvars`, the RDS endpoint in `k8s/config-map.yml`, the image names, and the secret values.

Roadmap, roughly in order:

- [ ] Lock Actuator down to `/actuator/health` and keep probes working
- [ ] CI: backend tests, frontend build, `terraform fmt`/`validate`, image scan, push to ECR with OIDC
- [ ] Immutable image tags per commit, and a Deployment that rolls on new tags
- [ ] Verify Spring Session JDBC login persistence across both backend replicas
- [ ] Terraform: remote state in S3 with DynamoDB locking, IAM roles and policies in code, the six unwired variables either connected or removed
- [ ] CD with Argo CD, so the cluster tracks the repo instead of `kubectl apply`
- [ ] Prometheus and Grafana with a dashboard and basic alerts
- [ ] TLS through ACM on the ALB
- [ ] Pod security context, NetworkPolicy, PodDisruptionBudget

## Cleanup

```bash
terraform plan -destroy
terraform destroy
```

Check that the VPC, NAT gateway, EKS cluster, node group and RDS instance are gone. NAT gateways and RDS instances keep charging until they are deleted. For the local stack, `docker compose down -v`.

## Author

**Abdullah Ahmed Abdullah Ali**
GitHub: [@n00shy](https://github.com/n00shy)
LinkedIn: [n00shy](https://www.linkedin.com/in/n00shy)

Learning and portfolio project. Fork it, adapt it, and check the AWS cost and security implications before pointing it at anything that matters.

---

Suggested repo description for GitHub: `Three-tier Notes app on Amazon EKS with modular Terraform: VPC, EKS managed node group, private RDS PostgreSQL, Kubernetes manifests and an ALB ingress.`

Suggested topics: `aws`, `terraform`, `eks`, `kubernetes`, `devops`, `docker`, `spring-boot`, `react`, `postgresql`, `infrastructure-as-code`, `aws-load-balancer-controller`, `portfolio-project`
