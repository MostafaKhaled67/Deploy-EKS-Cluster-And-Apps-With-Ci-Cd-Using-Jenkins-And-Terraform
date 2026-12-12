module "vpc_eks" {
  source  = "terraform-aws-modules/vpc/aws"
  
  name = var.eks_vpc_name
  cidr = var.eks_vpc_cidr

  azs             = slice(data.aws_availability_zones.azs.names, 0, 3)
  public_subnets  = var.eks_public_subnets
  private_subnets = var.eks_private_subnets

  enable_dns_hostnames = true
  enable_nat_gateway   = true
  single_nat_gateway   = true

  tags = {
    "kubernetes.io/cluster/my-eks-cluster" = "shared"
    Terraform                              = "true"
    Environment                            = "dev"
  }

  public_subnet_tags = {
    "kubernetes.io/cluster/my-eks-cluster" = "shared"
    "kubernetes.io/role/elb"               = 1
  }

  private_subnet_tags = {
    "kubernetes.io/cluster/my-eks-cluster" = "shared"
    "kubernetes.io/role/internal-elb"      = 1
  }
}