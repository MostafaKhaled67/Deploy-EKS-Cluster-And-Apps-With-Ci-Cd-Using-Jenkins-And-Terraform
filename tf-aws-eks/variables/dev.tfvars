eks_vpc_name        = "eks-vpc"
eks_vpc_cidr        = "192.168.0.0/16"
eks_public_subnets  = ["192.168.1.0/24", "192.168.2.0/24", "192.168.3.0/24"]
eks_private_subnets = ["192.168.4.0/24", "192.168.5.0/24", "192.168.6.0/24"]
eks_instance_type   = "t3.small"
aws_region      = "us-east-1"