output "node_public_ips" {
  value = aws_instance.mysql_nodes[*].public_ip
}

output "node_private_ips" {
  value = aws_instance.mysql_nodes[*].private_ip
}

output "ssh_commands" {
  value = [
    for i, ip in aws_instance.mysql_nodes[*].public_ip :
    "ssh -i ~/.ssh/mysql-cluster-key ubuntu@${ip}  # node-${i + 1}"
  ]
}

output "ami_used" {
  value = data.aws_ami.ubuntu.id
}
