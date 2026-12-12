#!/bin/bash
set -x

# Java 21 + Jenkins
dnf install -y wget git unzip java-21-amazon-corretto-devel
wget -O /etc/yum.repos.d/jenkins.repo https://pkg.jenkins.io/redhat/jenkins.repo
rpm --import https://pkg.jenkins.io/redhat/jenkins.io-2023.key
dnf install -y jenkins
systemctl daemon-reload
systemctl enable --now jenkins

# Docker
dnf install -y docker
systemctl enable --now docker
usermod -aG docker ec2-user
usermod -aG docker jenkins
chmod 666 /var/run/docker.sock
docker run -d --name sonar -p 9000:9000 sonarqube:lts-community

# Terraform
dnf install -y dnf-plugins-core
dnf config-manager --add-repo https://rpm.releases.hashicorp.com/AmazonLinux/hashicorp.repo
dnf install -y terraform

# kubectl
curl -LO https://dl.k8s.io/release/v1.30.0/bin/linux/amd64/kubectl
install -m 0755 kubectl /usr/local/bin/kubectl

# Trivy
cat > /etc/yum.repos.d/trivy.repo << 'EOF'
[trivy]
name=Trivy repository
baseurl=https://aquasecurity.github.io/trivy-repo/rpm/releases/$basearch/
gpgcheck=1
enabled=1
gpgkey=https://aquasecurity.github.io/trivy-repo/rpm/public.key
EOF
dnf install -y trivy

# Helm
curl -fsSL -o get_helm.sh https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3
chmod 700 get_helm.sh
./get_helm.sh