# ==============================================================================
# Fuentes de datos dinamicas (VPC por defecto y AMI Ubuntu 22.04 LTS)
# ==============================================================================

# Usa la VPC por defecto de AWS Academy para evitar conflictos de cuotas/permisos
data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# Busca automaticamente la ultima AMI oficial de Ubuntu 22.04 LTS (Canonical)
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}
