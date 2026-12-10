# ==============================================================================
# Provider AWS con Etiquetado FinOps Global (default_tags)
# Aplica automaticamente la taxonomia FinOps a todos los recursos compatibles.
# ==============================================================================
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Proyecto    = "AndysMotors-EFT"
      Asignatura  = "ADY1103"
      Ambiente    = "Produccion"
      Componente  = "Observabilidad"
      CentroCosto = "TI-Operaciones"
      Responsable = var.responsable
      Gestionado  = "Terraform"
    }
  }
}
