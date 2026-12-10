# ==============================================================================
# Salidas utiles tras ejecutar terraform apply
# ==============================================================================

output "ip_publica_ec2" {
  description = "Direccion IP publica de la instancia EC2"
  value       = aws_instance.andysmotors_server.public_ip
}

output "comando_ssh" {
  description = "Comando listo para conectarte por SSH a la instancia"
  value       = "ssh -i ${var.key_name}.pem ubuntu@${aws_instance.andysmotors_server.public_ip}"
}

output "url_sitio_andysmotors" {
  description = "URL del sitio publico de Andys Motors (HAProxy)"
  value       = "http://${aws_instance.andysmotors_server.public_ip}"
}

output "url_grafana" {
  description = "URL de Grafana (usuario: admin / pass: admin)"
  value       = "http://${aws_instance.andysmotors_server.public_ip}:3000"
}

output "url_prometheus" {
  description = "URL de Prometheus (Targets y PromQL)"
  value       = "http://${aws_instance.andysmotors_server.public_ip}:9090"
}

output "cloudwatch_log_group" {
  description = "Nombre del Log Group en CloudWatch"
  value       = aws_cloudwatch_log_group.plataformas.name
}

output "sns_topic_arn" {
  description = "ARN del topico SNS (recuerda confirmar el correo de suscripcion)"
  value       = aws_sns_topic.alertas_criticas.arn
}
