# Deploy an EKS Cluster and an web App with CI/CD Using Jenkins and Terraform

Hands-on DevOps project: provision a Jenkins server on AWS with Terraform, then use a Jenkins pipeline to create an Amazon EKS cluster (also with Terraform) and deploy my own containerized app (`movie-website`) to it behind a Load Balancer.

## Table of Contents

- [Architecture](#architecture)
- [Tech Stack](#tech-stack)
- [Project Structure](#project-structure)
- [Prerequisites](#prerequisites)
- [Deployment Steps](#deployment-steps)
- [Problems I Faced and How I Solved Them](#problems-i-faced-and-how-i-solved-them)
- [Cost Control and Cleanup](#cost-control-and-cleanup)
- [Lessons Learned](#lessons-learned)

## Architecture

![alt text](image.png)

## Tech Stack

| Area | Tools |
|---|---|
| Cloud | AWS (EC2, VPC, EKS, S3, IAM, KMS, ELB) |
| IaC | Terraform (public modules: vpc, security-group, ec2-instance, eks) |
| CI/CD | Jenkins (declarative pipeline) |
| Containers | Docker, Docker Hub |
| Orchestration | Kubernetes (EKS 1.36) |
| Dev environment | Windows 11, VS Code, PowerShell |

## Project Structure

```
project 19/
├── jenkins_server/
│   ├── scripts/install_build_tools.sh   # user_data for the Jenkins EC2
│   └── tf-aws-ec2/                      # Terraform for the Jenkins server
│       ├── backend.tf  data.tf  main.tf  outputs.tf  provider.tf  variables.tf
│       └── variables/dev.tfvars
├── tf-aws-eks/                          # Terraform for the EKS cluster (run by Jenkins)
│   ├── backend2.tf  data2.tf  provider2.tf  vpc.tf  eks.tf  variables2.tf
│   └── variables/dev.tfvars
├── manifest/
│   ├── deployment.yaml
│   └── service.yaml
└── Jenkinsfile (pipeline script)
```

## Prerequisites

- An AWS account and an IAM user ( `AdministratorAccess`) with an access key
- A GitHub repository for this project
- A Docker Hub account and the app image pushed to it

Install on Windows (PowerShell):

```powershell
msiexec.exe /i https://awscli.amazonaws.com/AWSCLIV2.msi
winget install HashiCorp.Terraform
winget install Kubernetes.kubectl
```

Close and reopen VS Code after each install so the new `PATH` is loaded. Then export the credentials for the current terminal session:

```powershell
$env:AWS_ACCESS_KEY_ID="<access-key>"
$env:AWS_SECRET_ACCESS_KEY="<secret-key>"
$env:AWS_DEFAULT_REGION="us-east-1"
aws sts get-caller-identity
```

> Never commit keys, `.pem` or `.csv` files. My `.gitignore` contains: `.terraform/`, `*.tfstate`, `*.tfstate.*`, `*.pem`, `*.csv`.

## Deployment Steps

### Stage 1: Prepare the S3 backend and key pair
![alt text](AdobeExpressPhotos_58d07fd2010145139de5990568cdb54f_CopyEdited.png)

![alt text](AdobeExpressPhotos_c36c232c825e47798de8a134e3f32d80_CopyEdited.png)

S3 bucket names are global, so the bucket must have a unique name. Use it in both `backend.tf` files.

### Stage 2: Create the Jenkins server with Terraform
![alt text](AdobeExpressPhotos_417568ef048d4afd92e3128008adea8f_CopyEdited.png)
```powershell
cd jenkins_server\tf-aws-ec2
terraform init
terraform plan  -var-file="variables/dev.tfvars"
terraform apply -var-file="variables/dev.tfvars"
```

Key points:
- `backend.tf` uses `key = "jenkins/terraform.tfstate"`.
- AMI: Amazon Linux 2023 (selected with a data source / SSM parameter).
- Root volume: 30 GB gp3.
- `user_data` installs Java 21, Jenkins, Docker, SonarQube (container), Terraform, kubectl, Trivy and Helm.

After about 10 minutes:
![alt text](AdobeExpressPhotos_9f0265fdbe8143da909e6dc852aa9c32_CopyEdited.png)
```bash
ssh -i <key>.pem ec2-user@<public-ip>
sudo systemctl status jenkins
sudo cat /var/lib/jenkins/secrets/initialAdminPassword
```

Open `http://<public-ip>:8080`, unlock Jenkins, install the suggested plugins and create an admin user.
![alt text](AdobeExpressPhotos_8a44b8b37132478b942033b29ac4a40b_CopyEdited.png)

![alt text](AdobeExpressPhotos_7f9addc4d0154dafb99f02a39a9ff2ec_CopyEdited.png)

### Stage 3: Store AWS credentials in Jenkins

Manage Jenkins > Credentials > System > Global credentials > Add Credentials, **Kind: Secret text**:

| ID | Secret |
|---|---|
| `AWS_ACCESS_KEY_ID` | access key id |
| `AWS_SECRET_ACCESS_KEY` | secret access key |

![alt text](AdobeExpressPhotos_6c9e2dbfa4a74f48be1eab17c04721bb_CopyEdited.png)

![alt text](AdobeExpressPhotos_85cbda1b28584bd49010067d3def1518_CopyEdited.png)
### Stage 4: Terraform for the EKS cluster

Files live in `tf-aws-eks/` with their own backend (`key = "eks/terraform.tfstate"`):

- `vpc.tf`: VPC with 3 public and 3 private subnets, a single NAT Gateway, Kubernetes subnet tags.
- `eks.tf`: EKS module, supported Kubernetes version, managed node group and the add-ons.

```hcl
addons = {
  coredns = {}
  eks-pod-identity-agent = { before_compute = true }
  kube-proxy = {}
  vpc-cni    = { before_compute = true }
}
```
Why the add-ons are defined explicitly: with EKS module v21 the cluster is created with bootstrap_self_managed_addons = false, so no add-ons are installed by default. Without the VPC CNI plugin, worker nodes cannot join the cluster network and stay NotReady (cni plugin not initialized), which made the managed node group hang in CREATING until it timed out. Defining the add-ons in Terraform fixes this. before_compute = true makes vpc-cni and eks-pod-identity-agent install before the node group is created, so the nodes find networking ready when they boot and avoid a chicken-and-egg deadlock. kube-proxy and coredns can be installed after the nodes exist

Validate locally first (no apply):

```powershell
cd tf-aws-eks
terraform init -reconfigure
terraform validate
terraform plan -var-file="variables/dev.tfvars"
```
![alt text](AdobeExpressPhotos_7bc9391cd2954258ad1d1c39b1970dcf_CopyEdited.png)


![alt text](AdobeExpressPhotos_59ad0a381bac4d4ea9fc55718f092c6e_CopyEdited.png)

### Stage 5: Jenkins pipeline

Create a Pipeline job `eks-cicd-pipeline`, enable **This project is parameterized** and add a Choice parameter `action` with choices `apply` and `destroy`. Pipeline script:

```groovy
pipeline {
    agent any
    environment {
        AWS_ACCESS_KEY_ID     = credentials('AWS_ACCESS_KEY_ID')
        AWS_SECRET_ACCESS_KEY = credentials('AWS_SECRET_ACCESS_KEY')
        AWS_DEFAULT_REGION    = "us-east-1"
    }
    stages {
        stage('Checkout SCM') {
            steps {
                script {
                    checkout scmGit(branches: [[name: '*/main']], extensions: [],
                        userRemoteConfigs: [[url: 'https://github.com/<user>/<repo>.git']])
                }
            }
        }
        stage('Initializing Terraform') {
            steps { script { dir('tf-aws-eks') { sh 'terraform init' } } }
        }
        stage('Validating Terraform') {
            steps { script { dir('tf-aws-eks') { sh 'terraform validate' } } }
        }
        stage('Terraform Plan') {
            steps {
                script {
                    dir('tf-aws-eks') { sh 'terraform plan -var-file=variables/dev.tfvars' }
                    input(message: "Are you sure to proceed?", ok: "Proceed")
                }
            }
        }
        stage('Creating/Destroying EKS Cluster') {
            steps {
                script {
                    dir('tf-aws-eks') { sh 'terraform $action -var-file=variables/dev.tfvars -auto-approve' }
                }
            }
        }
    }
}
```

Run **Build with Parameters** > `apply`. Read the plan in the Console Output and make sure it contains only `to add` and **zero destroy** before clicking **Proceed**. The cluster takes about 15 to 20 minutes.

![alt text](AdobeExpressPhotos_3b18b932580a46c08a7e489674f62878_CopyEdited.png)

![alt text](AdobeExpressPhotos_1c50bc10ff354af89d4fada1e5186523_CopyEdited.png)

![alt text](AdobeExpressPhotos_72373eccb8b6405dadad7f5f5e1ce279_CopyEdited.png)

![alt text](AdobeExpressPhotos_d699f6b91f994f20b6efcb1c4fc3a594_CopyEdited.png)

### Stage 6: Push the app image to Docker Hub

```bash
docker login
docker tag movie-website:latest <dockerhub-user>/movie-website:1.0
docker push <dockerhub-user>/movie-website:1.0
```

The image architecture must match the nodes (x86 for `t3.small`). If built on ARM, use `docker build --platform linux/amd64 ...`.

### Stage 7: Deploy the app
we will add this stage in the pipeline to deploy the app 

stage('Deploying movie web Application') {
            steps{
                script{
                    dir('manifest') {
                        sh 'aws eks update-kubeconfig --name my-eks-cluster'
                        sh 'kubectl create namespace eks-nginx-app'
                        sh 'kubectl apply -f deployment.yaml'
                        sh 'kubectl apply -f service.yaml'
                    }
                }
            }
}

![alt text](AdobeExpressPhotos_3a795da66076469ea30671d09f29481c_CopyEdited.png)

![alt text](AdobeExpressPhotos_8c9a56c5aa68412b9e3e9be886507029_CopyEdited.png)

![alt text](AdobeExpressPhotos_2dc6621edcdd498bb9414b772ec5846f_CopyEdited.png)

![alt text](AdobeExpressPhotos_9c0ef453066040a4a9cc62377f0218a7_CopyEdited.png)

![alt text](AdobeExpressPhotos_b477c335a76f4b4fafa3fa86f1f22422_CopyEdited.png)
And then run cmd 
```powershell
kubectl get svc
```
When `EXTERNAL-IP` of the `LoadBalancer` service is filled, open `http://<EXTERNAL-IP>/page1` in the browser.

## Problems I Faced and How I Solved Them



### 1. Terraform modules changed since the tutorial was written
**Symptom:** `Unsupported argument: ingress_with_cidr_blocks`, then `Unsupported attribute: security_group_id`.
**Cause:** without a `version`, Terraform downloaded the latest security-group module (v6) whose inputs and outputs differ from v5 (rules became a map with `ip_protocol` / `cidr_ipv4`, and the output is `id`).
**Fix:** adapted the rules to the v6 format and used `module.sg.id`. Lesson: pin module versions (e.g. `version = "~> 5.0"`) to follow a tutorial exactly.

### 2. EC2 type not eligible for the Free Tier
**Symptom:** `InvalidParameterCombination: The specified instance type is not eligible for Free Tier`.
**Fix:** listed eligible types with `aws ec2 describe-instance-types --filters Name=free-tier-eligible,Values=true` and used `m7i-flex.large` (x86, enough RAM for Jenkins + SonarQube). ARM types were avoided because the tool binaries are x86.

### 3. `user_data` script did not run
**Symptom:** cloud-init finished in about 10 seconds and Jenkins did not exist. The log said `Unhandled non-multipart (text/x-not-multipart) userdata`.
**Cause:** cloud-init only runs `user_data` as a script if the first line is `#!/bin/bash`.
**Fix:** made `#!/bin/bash` the very first line, saved the file with **LF** line endings (not CRLF), removed `newgrp`, and used `-y` on `yum`/`dnf` commands.

### 4. Disk full: `No space left on device`
**Symptom:** Jenkins failed to start, `df -h /` showed a 2 GB root volume at 100%.
**Fix:** set the root volume to 30 GB gp3 through the EC2 module and recreated the instance.

### 5. Jenkins requires Java 21, Amazon Linux 2 does not have it
**Symptom:** `Running with Java 17 ... older than the minimum required version (Java 21)`; `No package java-21-amazon-corretto-devel available`.
**Fix:** moved to Amazon Linux 2023 (supported until 2029): AMI from the official SSM parameter `/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64`, `dnf` instead of `yum`, and Java 21 Corretto.


### 6. The pipeline destroyed the Jenkins server itself 
**Symptom:** after adding a `terraform apply` stage, the Jenkins EC2 instance was terminated while the build was running.
**Diagnosis:** CloudTrail `TerminateInstances` showed the source IP was the Jenkins server and the user agent was Terraform on Linux. Then `tf-aws-eks/backend.tf` showed `key = "jenkins/terraform.tfstate"`: I had copied the Jenkins backend, so the EKS code ran against the Jenkins state, saw the server as "extra" and deleted it.
**Fix:**
- gave EKS its own state key `eks/terraform.tfstate`;
- kept EKS in a separate folder/project from the Jenkins server;
- rebuilt the Jenkins server with Terraform;
- always read the plan before approving: it must show **0 to destroy**.


### 7. `Backend configuration changed` in the pipeline
**Cause:** the Jenkins workspace still had a `.terraform` folder pointing to the old state key.
**Fix:** use `terraform init -reconfigure` (not `-migrate-state`, which would have copied the wrong state) or delete the workspace `.terraform` folder.



### 8. Kubernetes 1.31 was in Extended Support
**Symptom:** the EKS console showed "End of support" and Extended support for version 1.31, which costs several times more per hour.
**Fix:** listed supported versions with `aws eks describe-cluster-versions --query "clusterVersions[?status=='STANDARD_SUPPORT'].clusterVersion"` and moved to 1.36.

### 9. Node group stuck in `CREATING` for almost an hour
**Symptom:** `aws_eks_node_group` kept printing `Still creating...`; I aborted the build after about 27 minutes.
**Cause:** with EKS module v21 the plan showed `bootstrap_self_managed_addons = false` and no add-ons were defined, so the nodes had no CNI (`cni plugin not initialized`) and never became `Ready`.
**Fix:** defined the add-ons in `eks.tf`, with `vpc-cni` and `eks-pod-identity-agent` using `before_compute = true` so they are installed before the node group. After that both nodes became `Ready`.
**Lesson:** do not abort a Terraform build in the middle. If it takes too long, inspect the node group health issues in the EKS console.


### 10. Random requests in the pod logs
The nginx logs showed requests like `/boaform/admin/login.asp` returning 404. These are internet scanner bots hitting any public Load Balancer. Nothing was compromised (static site, 404), but it is a reminder not to leave the app exposed longer than needed.

## Cost Control and Cleanup

EKS, the NAT Gateway, the Load Balancer and the nodes are billed per hour and are not part of the Free Tier. After testing:

```powershell
kubectl delete svc movie-website          # remove the AWS Load Balancer first
# wait ~2 minutes, then either:
#   Jenkins > Build with Parameters > destroy
# or locally:
cd tf-aws-eks
terraform destroy -var-file="variables/dev.tfvars"
```

Verify nothing is left:

```powershell
aws eks list-clusters --region us-east-1
aws ec2 describe-nat-gateways --filter Name=state,Values=available,pending --query "NatGateways[*].NatGatewayId" --region us-east-1
aws elb   describe-load-balancers --region us-east-1 --query "LoadBalancerDescriptions[*].LoadBalancerName"
aws elbv2 describe-load-balancers --region us-east-1 --query "LoadBalancers[*].LoadBalancerName"
```

Finally destroy the Jenkins server (`terraform destroy` in `jenkins_server/tf-aws-ec2`) and set an AWS Budget alert.

