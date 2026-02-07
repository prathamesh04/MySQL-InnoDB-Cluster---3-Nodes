resource "aws_security_group" "mysql_sg" {
  name        = "mysql-cluster-sg"
  description = "MySQL InnoDB Cluster - Free Tier"
  vpc_id      = aws_vpc.mysql_vpc.id

  # SSH
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]  # ⚠️ Restrict to YOUR IP in production
    description = "SSH"
  }

  # MySQL
  ingress {
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  # MySQL X Protocol
  ingress {
    from_port   = 33060
    to_port     = 33060
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  # Group Replication
  ingress {
    from_port   = 33061
    to_port     = 33061
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  # MySQL Router
  ingress {
    from_port   = 6446
    to_port     = 6447
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  # Internal cluster traffic
  ingress {
    from_port = 0
    to_port   = 0
    protocol  = "-1"
    self      = true
  }

  # All outbound
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "mysql-cluster-sg" }
}
