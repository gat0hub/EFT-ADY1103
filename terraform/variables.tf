# ==============================================================================
# Variables de configuracion del despliegue - EFT ADY1103 Andys Motors
# ==============================================================================

variable "aws_region" {
  description = "Region de AWS (en AWS Academy Learner Lab suele ser us-east-1)"
  type        = string
  default     = "us-east-1"
}

variable "responsable" {
  description = "Nombre del estudiante / Ingeniero de Observabilidad (Tag FinOps)"
  type        = string
  default     = "Estudiante-ADY1103"
}

variable "email_alertas" {
  description = "Correo electronico para recibir las alertas de Amazon SNS (OBLIGATORIO confirmar suscripcion)"
  type        = string
}

variable "key_name" {
  description = "Nombre del Key Pair en AWS EC2 (en Learner Lab suele ser vockey)"
  type        = string
  default     = "vockey"
}

variable "mi_ip" {
  description = "Tu IP publica en formato CIDR (ej: 190.100.50.25/32) para restringir SSH, Grafana y Prometheus. Por defecto 0.0.0.0/0 para pruebas rapidas."
  type        = string
  default     = "0.0.0.0/0"
}

variable "instance_type" {
  description = "Tipo de instancia EC2. Recomendado t3.medium (4 GB RAM) para 11 contenedores."
  type        = string
  default     = "t3.medium"
}

variable "iam_instance_profile" {
  description = "Perfil IAM existente en AWS Academy Learner Lab con permisos para CloudWatch"
  type        = string
  default     = "LabInstanceProfile"
}

variable "andys_admin_token" {
  description = "Token de administracion para el panel de fallas y script de simulacion"
  type        = string
  default     = "andys-lab"
  sensitive   = true
}

variable "log_retention_days" {
  description = "Dias de retencion en CloudWatch Logs (buena practica FinOps: evitar Never Expire)"
  type        = number
  default     = 14
}
