# ==============================================================================
# Observabilidad Nativa en AWS: CloudWatch Logs, Filtros Metricos, SNS, Alarma y Dashboard
# Cumple acciones AC-4, AC-5 y AC-6 del Post-Mortem INC-2026-1114
# ==============================================================================

# 1. Log Group centralizado con politica de retencion FinOps (14 dias)
resource "aws_cloudwatch_log_group" "plataformas" {
  name              = "/andysmotors/plataformas"
  retention_in_days = var.log_retention_days

  tags = {
    Name = "andysmotors-logs-plataformas"
    Capa = "Logs"
  }
}

# 2. Filtro Metrico Principal (AC-5): Detecta "agendamiento descartado sin persistir"
resource "aws_cloudwatch_log_metric_filter" "agendamientos_descartados" {
  name           = "AndysMotors-AgendamientosDescartados"
  pattern        = "{ $.mensaje = \"agendamiento descartado sin persistir\" }"
  log_group_name = aws_cloudwatch_log_group.plataformas.name

  metric_transformation {
    name          = "AgendamientosDescartados"
    namespace     = "AndysMotors/Negocio"
    value         = "1"
    default_value = "0"
  }
}

# 3. Filtro Metrico Secundario: Detecta oportunidades CRM huerfanas
resource "aws_cloudwatch_log_metric_filter" "oportunidades_huerfanas" {
  name           = "AndysMotors-OportunidadesHuerfanas"
  pattern        = "{ $.mensaje = \"oportunidad creada sin cliente asociado\" }"
  log_group_name = aws_cloudwatch_log_group.plataformas.name

  metric_transformation {
    name          = "OportunidadesHuerfanas"
    namespace     = "AndysMotors/Negocio"
    value         = "1"
    default_value = "0"
  }
}

# 4. Filtro Metrico de Errores: Detecta eventos de nivel "error" en cualquier plataforma
resource "aws_cloudwatch_log_metric_filter" "errores_plataforma" {
  name           = "AndysMotors-ErroresPlataforma"
  pattern        = "{ $.nivel = \"error\" }"
  log_group_name = aws_cloudwatch_log_group.plataformas.name

  metric_transformation {
    name          = "ErroresPlataforma"
    namespace     = "AndysMotors/Aplicacion"
    value         = "1"
    default_value = "0"
  }
}

# 5. Topico Amazon SNS para notificaciones inmediatas al equipo de soporte
resource "aws_sns_topic" "alertas_criticas" {
  name = "andysmotors-alertas-criticas"

  tags = {
    Name = "andysmotors-alertas-criticas"
    Capa = "Notificaciones"
  }
}

# Suscripcion por correo electronico (requiere confirmacion manual en el correo)
resource "aws_sns_topic_subscription" "email_soporte" {
  topic_arn = aws_sns_topic.alertas_criticas.arn
  protocol  = "email"
  endpoint  = var.email_alertas
}

# 6. Alarma Operativa de Negocio en CloudWatch (AC-5)
# Se dispara en 1 minuto si al menos 1 agendamiento es descartado sin persistir.
resource "aws_cloudwatch_metric_alarm" "alarma_agendamientos_descartados" {
  alarm_name          = "AndysMotors-CRITICO-Agendamientos-Descartados"
  alarm_description   = "CRITICO (Nivel 1): Agenda responde 201 pero descarta agendamientos sin persistir en BD. Perdida estimada: CLP 279.720 por evento."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "AgendamientosDescartados"
  namespace           = "AndysMotors/Negocio"
  period              = 60
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alertas_criticas.arn]
  ok_actions    = [aws_sns_topic.alertas_criticas.arn]

  tags = {
    Name      = "AndysMotors-Alarma-Agenda"
    Severidad = "Nivel-1"
    Capa      = "Alertas"
  }
}

# 7. Dashboard Unificado en AWS CloudWatch (AC-4)
resource "aws_cloudwatch_dashboard" "unificado_incidente" {
  dashboard_name = "AndysMotors-Incidente-Unificado"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6
        properties = {
          title   = "CRITICO: Agendamientos Descartados sin Persistir (por minuto)"
          region  = var.aws_region
          stat    = "Sum"
          period  = 60
          view    = "timeSeries"
          stacked = false
          metrics = [
            ["AndysMotors/Negocio", "AgendamientosDescartados", { "color" = "#d62728", "label" = "Agendamientos Perdidos" }]
          ]
          annotations = {
            horizontal = [
              {
                label = "Umbral Alarma Nivel 1 (>= 1)"
                value = 1
                color = "#d62728"
              }
            ]
          }
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6
        properties = {
          title   = "Oportunidades CRM Huerfanas y Errores de Plataforma (por minuto)"
          region  = var.aws_region
          stat    = "Sum"
          period  = 60
          view    = "timeSeries"
          stacked = false
          metrics = [
            ["AndysMotors/Negocio", "OportunidadesHuerfanas", { "color" = "#ff7f0e", "label" = "CRM Sin Cliente" }],
            ["AndysMotors/Aplicacion", "ErroresPlataforma", { "color" = "#9467bd", "label" = "Logs Nivel Error" }]
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 8
        height = 6
        properties = {
          title   = "Contraste Post-Mortem: CPU EC2 (%) vs Falla de Negocio"
          region  = var.aws_region
          stat    = "Average"
          period  = 60
          view    = "timeSeries"
          metrics = [
            ["AWS/EC2", "CPUUtilization", "InstanceId", aws_instance.andysmotors_server.id, { "color" = "#2ca02c", "label" = "CPU EC2 %" }]
          ]
          yAxis = {
            left = { min = 0, max = 100 }
          }
        }
      },
      {
        type   = "log"
        x      = 8
        y      = 6
        width  = 16
        height = 6
        properties = {
          title  = "Logs Centralizados de Fallas Criticas (warn y error)"
          region = var.aws_region
          view   = "table"
          query  = "SOURCE '${aws_cloudwatch_log_group.plataformas.name}' | fields @timestamp, servicio, nivel, mensaje, sucursal, duracion_ms | filter nivel in ['warn', 'error'] | sort @timestamp desc | limit 50"
        }
      }
    ]
  })
}
