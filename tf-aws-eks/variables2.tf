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
