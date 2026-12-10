# ==============================================================================
# Instancia EC2 Unica (t3.medium) con Andys Motors + Prometheus + Grafana + CW Agent
# ==============================================================================
resource "aws_instance" "andysmotors_server" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  key_name                    = var.key_name
  vpc_security_group_ids      = [aws_security_group.andysmotors_sg.id]
  subnet_id                   = data.aws_subnets.default.ids[0]
  iam_instance_profile        = var.iam_instance_profile
  associate_public_ip_address = true

  # Volumen raiz de 30 GB gp3 para imagenes Docker, series temporales y logs
  root_block_device {
    volume_size           = 30
    volume_type           = "gp3"
    delete_on_termination = true
  }

  # Script de inicializacion automatizada (instala todo y levanta los 11 contenedores)
  user_data_base64       = base64gzip(templatefile("${path.module}/scripts/user_data.sh.tftpl", {
    andys_admin_token   = var.andys_admin_token
    log_group_name      = aws_cloudwatch_log_group.plataformas.name
    aws_region          = var.aws_region
    prometheus_yml      = file("${path.module}/../monitoring/prometheus/prometheus.yml")
    monitoring_compose  = file("${path.module}/../monitoring/docker-compose.yml")
    cw_agent_config     = file("${path.module}/../monitoring/cloudwatch/amazon-cloudwatch-agent.json")
    ds_prometheus_yml   = file("${path.module}/../monitoring/grafana/provisioning/datasources/prometheus.yml")
    dash_provider_yml   = file("${path.module}/../monitoring/grafana/provisioning/dashboards/dashboards.yml")
    dash_infra_json     = file("${path.module}/../monitoring/grafana/provisioning/dashboards/json/01-infraestructura.json")
    dash_negocio_json   = file("${path.module}/../monitoring/grafana/provisioning/dashboards/json/02-negocio.json")
    dash_costos_json    = file("${path.module}/../monitoring/grafana/provisioning/dashboards/json/03-costos-perdidas.json")
  }))

  depends_on = [
    aws_cloudwatch_log_group.plataformas
  ]

  tags = {
    Name = "andysmotors-eft-server"
    Capa = "Computo-Y-Observabilidad"
  }
}
