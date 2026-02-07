# ---- VPC ----
resource "aws_vpc" "mysql_vpc" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "mysql-cluster-vpc" }
}

# ---- Single Subnet (Free Tier: stay in 1 AZ) ----
resource "aws_subnet" "mysql_subnet" {
  vpc_id                  = aws_vpc.mysql_vpc.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true

  tags = { Name = "mysql-cluster-subnet" }
}

# ---- Internet Gateway ----
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.mysql_vpc.id
  tags   = { Name = "mysql-cluster-igw" }
}

# ---- Route Table ----
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.mysql_vpc.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = { Name = "mysql-cluster-public-rt" }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.mysql_subnet.id
  route_table_id = aws_route_table.public.id
}
