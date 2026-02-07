variable "aws_region" {
  default = "ap-south-1"
}

variable "vpc_cidr" {
  default = "10.0.0.0/16"
}

# FREE TIER: t3.micro only!
variable "instance_type" {
  default = "t3.micro"
}

variable "key_name" {
  default = "mysql-cluster-key"
}

variable "public_key_path" {
  default = "~/.ssh/mysql-cluster-key.pub"
}

variable "node_count" {
  default = 3
}
