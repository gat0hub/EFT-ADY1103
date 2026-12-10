# ==============================================================================
# Grupo de Seguridad (Firewall) para el servidor Andys Motors + Observabilidad
# ==============================================================================
resource "aws_security_group" "andysmotors_sg" {
  name        = "andysmotors-eft-sg"
  description = "Permite trafico HTTP publico y puertos de monitoreo restringidos a la IP del ingeniero"
  vpc_id      = data.aws_vpc.default.id

  # Acceso SSH para administracion y ejecucion de simular_incidente.py
  ingress {
    description = "SSH desde IP autorizada"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.mi_ip]
  }

  # Entrada publica al balanceador HAProxy (Sitio Web Andys Motors)
  ingress {
    description = "HTTP publico (HAProxy)"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Dashboard de Grafana (Infraestructura, Negocio y Costos)
  ingress {
    description = "Grafana UI"
    from_port   = 3000
    to_port     = 3000
    protocol    = "tcp"
    cidr_blocks = [var.mi_ip]
  }

  # Consola de Prometheus (Targets y consultas PromQL)
  ingress {
    description = "Prometheus UI"
    from_port   = 9090
    to_port     = 9090
    protocol    = "tcp"
    cidr_blocks = [var.mi_ip]
  }

  # Estadisticas de HAProxy
  ingress {
    description = "HAProxy Stats"
    from_port   = 8404
    to_port     = 8404
    protocol    = "tcp"
    cidr_blocks = [var.mi_ip]
  }

  # Trafico saliente irrestricto (descarga de imagenes Docker, envio a CloudWatch)
  egress {
    description = "Todo el trafico saliente"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "andysmotors-eft-sg"
    Capa = "Seguridad"
  }
}
