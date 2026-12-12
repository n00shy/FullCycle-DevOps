# FullCycle DevOps

A practical, end-to-end DevOps project built around a containerized Notes application deployed to Amazon EKS. It brings together application containers, Terraform Infrastructure as Code, AWS managed services, Kubernetes workloads, and ingress-based access.

The application has been successfully deployed to the running EKS cluster and verified working end to end, including its backend/database configuration. This remains an **experimental and educational project**, not a claim of production readiness. The repository is public intentionally: you can study the implementation, clone it, adapt the configuration, and use it as a starting point for your own environment.

## Project goals

- Build and run a multi-tier application locally with Docker Compose.
- Provision AWS networking and compute/database infrastructure using modular Terraform.
- Deploy the frontend and backend workloads to Amazon EKS and expose the application through an Ingress Controller and LoadBalancer.
- Practice configuration management, secrets injection, health checks, workload scaling, and troubleshooting.
- Extend the working deployment with CI/CD and monitoring/observability.

## Architecture overview

```text
                         Local development
Browser ──HTTP──> Nginx / React frontend
                       │ /api/*
                       ▼
                 Spring Boot backend
                       │ JDBC
                       ▼
                  PostgreSQL


                         AWS environment
                 ┌─────────────────────────────┐
                 │             VPC             │
                 │                             │
Internet ──> Public subnets ──> NAT Gateway    │
                 │                             │
                 │ Private subnets              │
                 │   ├── EKS managed nodes      │
                 │   │     ├── Frontend Pods    │
                 │   │     └── Backend Pods     │
                 │   └── Private RDS PostgreSQL │
                 └─────────────────────────────┘
```

The local Docker Compose stack and the AWS/EKS environment are separate deployment paths. Compose is used for local application development; Terraform provisions the AWS foundation; Kubernetes runs the deployed application workloads on EKS. The live EKS deployment is working.

## Application stack

| Layer | Technology | Responsibility |
|---|---|---|
| Frontend | React 18, TypeScript, Vite | Notes user interface |
| Web server | Nginx | Serves the frontend build and proxies API requests |
| Backend | Java 21, Spring Boot 3.5 | REST API, authentication, business logic |
| Persistence | Spring Data JPA, Flyway | Database access and schema migrations |
| Database | PostgreSQL 16 | Stores application data |
| Containers | Docker, Docker Compose | Local multi-container environment |

The application includes user authentication, user-owned notes, create/read/update/delete operations, search and category filtering, and audit events for note changes. Spring Boot Actuator provides health endpoints, and the backend includes the Prometheus metrics registry.

## AWS infrastructure (Terraform)

The root Terraform configuration uses reusable modules for the main infrastructure components.

- **VPC and networking:** VPC `10.0.0.0/16`, public and private subnets across two Availability Zones, an Internet Gateway, and route tables.
- **NAT:** One NAT Gateway is used for private-subnet outbound connectivity to reduce learning-environment cost. It is not a highly available multi-AZ NAT design.
- **Amazon EKS:** EKS cluster with a managed node group placed in private subnets. The Kubernetes API public endpoint is restricted by a configurable client CIDR allowlist; private endpoint access is also enabled.
- **EKS Pod Identity / VPC CNI:** The configuration uses the EKS Pod Identity Agent and associates the CNI role with the `aws-node` service account.
- **Amazon RDS for PostgreSQL:** Private database deployment in the VPC, intended for access from the application workload rather than directly from the public internet.
- **IAM:** The IAM module looks up the project IAM roles used by EKS and its integrations. Those roles must already exist in the AWS account.

### Current project configuration

The committed `terraform.tfvars` is an example starting configuration for this learning project. Review and adapt it to your AWS account before provisioning.

| Setting | Current example |
|---|---|
| AWS region | `us-east-1` |
| Project / EKS cluster | `fullcycle-devops` |
| EKS Kubernetes version | `1.35` |
| Managed node group | `fullcycle-devops-nodes` |
| Worker instance type | `t3.medium` |
| Desired / minimum / maximum nodes | `2 / 2 / 2` |
| VPC CIDR | `10.0.0.0/16` |
| Database name | `fullcycle` |
| Database username | `dbadmin` |
| RDS instance class | `db.t3.micro` |

The database name and username above are the shared application database settings used by the Terraform RDS configuration and the Kubernetes ConfigMap. The database password is supplied separately as a Terraform input and Kubernetes Secret value.

## Kubernetes manifests

The `k8s/` directory contains the Kubernetes resources prepared for the `fullcycle-devops` namespace:

- Namespace and ServiceAccount.
- Frontend and backend Deployments.
- Frontend and backend Services.
- ConfigMap for non-sensitive backend configuration.
- Secret manifest for the database and bootstrap administrator passwords.
- Ingress manifest for routing configuration.

The backend Deployment consumes ordinary configuration from `backend-config` and password values from `backend-secret`. It defines startup, readiness, and liveness probes against the Spring Boot Actuator health endpoints. The frontend and backend Deployments have resource requests/limits. In the currently running cluster, the backend has been scaled to **one replica** during troubleshooting; the live workload setting should be treated as the current operational state.

The manifests are the declarative configuration for the EKS workloads. The deployed application is already running. The database configuration mismatch between the infrastructure/RDS settings and Kubernetes application configuration was corrected, and the application is communicating with its database successfully. For a new environment, update the database endpoint in `k8s/config-map.yml`, set matching database credentials in `k8s/secret.yml`, and verify the container image names/tags and ingress settings.

### Configuration files and reuse

The repository intentionally includes the example `terraform.tfvars`, ConfigMap, and Secret manifest so that someone studying or reusing the project can see the expected inputs and how the components connect. The committed password values in the Kubernetes Secret are **placeholders**, not credentials to use as-is.

When adapting the project:

1. Update `aws_region` and `aws_profile` in `terraform.tfvars` for your AWS setup.
2. Set `cluster_endpoint_public_access_cidrs` to the public IPv4 address from which you will access the EKS API, in `/32` CIDR format. Do not leave the example placeholder.
3. Provide a database password through the Terraform variable `db_password` (for example, add it to your local `terraform.tfvars`).
4. After RDS is created, copy its endpoint into `SPRING_DATASOURCE_URL` in `k8s/config-map.yml`. Keep the database name as `fullcycle`.
5. Set `DB_PASSWORD` and `APP_BOOTSTRAP_ADMIN_PASSWORD` in `k8s/secret.yml` to values you choose for your own environment.
6. Make sure the RDS security group permits PostgreSQL traffic only from the intended EKS workload/node security group.

The sample values are there to explain the configuration. Never reuse a real password, AWS credential, or personal access token in a public repository. Do not use the example passwords in a live environment.

## Repository layout

```text
.
├── main.tf
├── providers.tf
├── versions.tf
├── var.tf
├── terraform.tfvars
├── outputs.tf
├── modules/
│   ├── network/
│   ├── iam/
│   ├── eks/
│   └── rds/
├── docker-compose.yml
├── frontend/
│   ├── Dockerfile
│   ├── nginx.local.conf
│   └── src/
├── backend/
│   ├── Dockerfile
│   ├── pom.xml
│   └── src/
└── k8s/
    ├── namespace.yml
    ├── serviceaccount.yml
    ├── config-map.yml
    ├── secret.yml
    ├── frontend.yml
    ├── frontendsvc.yml
    ├── backend.yml
    ├── backendsvc.yml
    └── ingress.yml
```

## Run the application locally

### Requirements

- Docker Engine
- Docker Compose v2
- Host ports `80` and `8082` available

Start the stack from the repository root:

```bash
docker compose up -d --build
docker compose ps
```

Open the application at [http://localhost](http://localhost). The backend is also published on `http://localhost:8082` for direct development/testing access.

Useful commands:

```bash
# Follow all service logs
docker compose logs -f

# Follow backend logs
docker compose logs -f backend

# Stop containers and keep the named PostgreSQL volume
docker compose down

# Stop containers and delete the local database volume/data
docker compose down -v
```

The current Compose file has its own local-development PostgreSQL defaults. The AWS/EKS database configuration is separate and uses `fullcycle` / `dbadmin` as documented above.

## Provision AWS infrastructure

### Requirements

- An AWS account.
- AWS CLI configured with the identity/profile you intend to use.
- Terraform `>= 1.5.0` and AWS provider `~> 6.0`.
- `kubectl`.
- The IAM roles referenced by the Terraform IAM module already created in your AWS account.
- A public IPv4 address for the EKS API allowlist.
- A database password supplied through Terraform input.

Review `terraform.tfvars` and replace account-specific/example values. The EKS API endpoint allowlist must contain the public IPv4 address of the machine running kubectl, as a single-host CIDR ending in `/32`. It is not your private LAN address.

To check your current public IPv4 address:

```bash
curl -4 https://checkip.amazonaws.com
```

Initialize, format, validate, and review the plan:

```bash
terraform init
terraform fmt -recursive
terraform validate
terraform plan
```

Apply only after reviewing the plan and expected AWS charges:

```bash
terraform apply
```

Configure kubectl:

```bash
aws eks update-kubeconfig --region us-east-1 --name fullcycle-devops
kubectl get nodes -o wide
kubectl get pods -A
kubectl get daemonset aws-node -n kube-system
```

The expected baseline is for the managed nodes to become `Ready`, the VPC CNI pods to run, and core system workloads such as CoreDNS to become healthy.

## Deploy the Kubernetes workloads

After the cluster is ready and the ConfigMap/Secret values, database endpoint, and image references have been adapted, apply the manifests:

```bash
kubectl apply -f k8s/namespace.yml
kubectl apply -f k8s/
kubectl get all -n fullcycle-devops
kubectl get pods -n fullcycle-devops -w
```

Check the actual manifest settings and AWS prerequisites before applying to another environment. In particular, the RDS endpoint must be reachable from the backend workload, and the ingress controller referenced by `k8s/ingress.yml` must be installed and configured in the cluster. In the current EKS environment, an Ingress Controller is installed in the `kube-kingdom` namespace and provides the LoadBalancer path used to expose the application.

## Troubleshooting notes

### Application configuration and database alignment

During the EKS deployment, the application initially encountered a configuration mismatch between the database created by the Terraform infrastructure and the database settings consumed by the Kubernetes workloads. The database name and username were aligned across the infrastructure and Kubernetes configuration (`fullcycle` and `dbadmin`), and the application subsequently connected and ran successfully.

### Session expiry and backend replicas

The application also experienced repeated session-expiry / forced-logout behaviour during troubleshooting. The backend workload was scaled down from two replicas to one, and the application was brought to a working state. The current running deployment uses one backend replica. This is the observed project state; it should not be interpreted as a general rule that every session issue is solved by reducing replicas.

### Ingress and external access

An Ingress Controller is installed in the `kube-kingdom` namespace. It provides the LoadBalancer entry point used to expose the application. The controller must be present and healthy for the Ingress resource to route traffic.

### VPC CNI and node readiness

The VPC CNI needs the required EC2 permissions. This project uses EKS Pod Identity for the CNI role. Verify that the Pod Identity Agent add-on is installed and that the role association targets the `aws-node` service account in the `kube-system` namespace.

Useful checks:

```bash
kubectl get pods -n kube-system -o wide
kubectl get daemonset aws-node -n kube-system
kubectl describe pod -n kube-system -l k8s-app=aws-node
```

### EKS API access after a public IP change

If your public IP changes, update `cluster_endpoint_public_access_cidrs` in `terraform.tfvars` and apply the Terraform change. Until the allowlist is updated, your client may not be able to reach the EKS API endpoint.

Network allowlisting is separate from Kubernetes authentication and authorization: the CIDR controls which client IPs can reach the endpoint, while EKS access configuration and IAM mappings determine which identities can authenticate and what they can do. Do not open the Kubernetes API to `0.0.0.0/0` as a workaround.

## Cost and security notes

This repository is designed for learning and experimentation. It is not a production-ready reference architecture.

- EKS, EC2 worker nodes, NAT Gateway, public IPv4 addresses, and RDS can incur AWS charges while running.
- A single NAT Gateway lowers cost compared with a NAT Gateway in every Availability Zone, but it is a single point of failure.
- The RDS configuration is intended for disposable practice data. Review backup retention, availability, encryption, and recovery requirements before using important data.
- Keep RDS private and restrict PostgreSQL access to the intended application security group.
- Keep the EKS API CIDR allowlist narrow.
- Replace all placeholder passwords before deploying your own environment. Never reuse credentials from another account or service.

## Cleanup

When you finish an AWS practice session, inspect what will be deleted:

```bash
terraform plan -destroy
```

If the plan is correct, destroy the resources:

```bash
terraform destroy
```

Verify the AWS resources are removed. NAT Gateway and RDS can continue generating charges while they exist.

For the local stack, run `docker compose down`. Use `docker compose down -v` only when you intentionally want to remove the local PostgreSQL volume and its data.

## Project status and roadmap

The project has passed the initial deployment milestone: the AWS infrastructure and EKS cluster are running, the Kubernetes application workloads have been deployed, database configuration/connectivity has been corrected, and the application is working through the Ingress/LoadBalancer path.

- [x] Build and run the Notes frontend, backend API, and PostgreSQL stack locally with Docker Compose.
- [x] Provision the AWS VPC, EKS managed-node-group, IAM integration, and private RDS foundation with Terraform.
- [x] Deploy the application workloads to the EKS cluster.
- [x] Align Kubernetes database configuration with the Terraform/RDS database (`fullcycle`, user `dbadmin`).
- [x] Install the Ingress Controller in the `kube-kingdom` namespace and expose the application through its LoadBalancer.
- [x] Troubleshoot the session-expiry behaviour and scale the running backend workload to one replica.
- [ ] Implement CI to test, build, and publish container images.
- [ ] Implement CD for repeatable Kubernetes deployments.
- [ ] Add monitoring and observability with Prometheus and Grafana.

## Author

**Abdallah Ahmed**  
GitHub: [@n00shy](https://github.com/n00shy)  
LinkedIn: [n00shy](https://www.linkedin.com/in/n00shy/)

---

For learning, experimentation, and portfolio demonstration. You are welcome to fork and adapt the project; review the AWS configuration, IAM permissions, application settings, and costs before using it in your own environment.
