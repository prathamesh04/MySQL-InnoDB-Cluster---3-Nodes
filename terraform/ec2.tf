resource "aws_key_pair" "mysql_key" {
  key_name   = var.key_name
  public_key = file(var.public_key_path)
}

resource "aws_instance" "mysql_nodes" {
  count                  = var.node_count
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type          # t2.micro
  subnet_id              = aws_subnet.mysql_subnet.id  # All in same subnet
  vpc_security_group_ids = [aws_security_group.mysql_sg.id]
  key_name               = aws_key_pair.mysql_key.key_name

  # FREE TIER: 30 GB total across all instances = 10 GB each
  root_block_device {
    volume_size = 10
    volume_type = "gp2"   # gp2 is Free Tier eligible (not gp3)
  }

  tags = {
    Name = "mysql-node-${count.index + 1}"
    Role = count.index == 0 ? "primary" : "secondary"
  }
}
