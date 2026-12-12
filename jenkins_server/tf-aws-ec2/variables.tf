variable "vpc_name" {
  description = "VPC name"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR"
  type        = string
}

variable "public_subnets" {
  description = "Public subnets"
  type        = list(string)
}

variable "jenkins_security_group" {
  description = "Security group name"
  type        = string
}

variable "jenkins_ec2_instance" {
  description = "EC2 instance name"
  type        = string
}

variable "instance_type" {
  description = "Instance type"
  type        = string
}

variable "eks_vpc_name" {
  type = string
}

variable "eks_vpc_cidr" {
  type = string
}

variable "eks_public_subnets" {
  type = list(string)
}

variable "eks_private_subnets" {
  type = list(string)
}

variable "eks_instance_type" {
  type = string
}