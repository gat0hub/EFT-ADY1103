# Guía Rápida de Despliegue desde Visual Studio Code a AWS con Terraform

Sigue estos pasos exactos para levantar todo tu entorno de la EFT ADY1103 en menos de 10 minutos.

---

## Paso 1: Abrir el proyecto en Visual Studio Code
1. Descomprime `andysmotors-eft-terraform.zip`.
2. Abre la carpeta `andysmotors-eft-terraform` en **Visual Studio Code**.
3. Abre una terminal integrada en VS Code (`Ctrl + ñ` o `Terminal > New Terminal`).

## Paso 2: Configurar tus credenciales de AWS Academy Learner Lab
1. Inicia tu **AWS Learner Lab** (botón *Start Lab* hasta que el punto esté verde).
2. Haz clic en **AWS Details** $ightarrow$ **Show** en *AWS CLI* y copia las 3 líneas (`aws_access_key_id`, `aws_secret_access_key`, `aws_session_token`).
3. Pégalas en tu archivo `~/.aws/credentials` (en Windows: `C:\Users\<TuUsuario>\.aws\credentials`) bajo `[default]`, **o** expórtalas en la terminal de VS Code:
   ```powershell
   # En PowerShell (Windows):
   $env:AWS_ACCESS_KEY_ID="TU_ACCESS_KEY"
   $env:AWS_SECRET_ACCESS_KEY="TU_SECRET_KEY"
   $env:AWS_SESSION_TOKEN="TU_SESSION_TOKEN"
   ```
4. Descarga tu llave privada `vockey.pem` desde *AWS Details* y guárdala en la raíz del proyecto.

## Paso 3: Configurar `terraform.tfvars`
1. Entra a la carpeta `terraform/`.
2. Copia `terraform.tfvars.example` y renómbralo a **`terraform.tfvars`**.
3. Edita `terraform.tfvars` con:
   * `responsable = "TuNombre-TuApellido"`
   * `email_alertas = "tu.correo@duocuc.cl"`
   * *(Opcional)* `mi_ip = "TU_IP_PUBLICA/32"` (puedes ver tu IP en https://ifconfig.me).

## Paso 4: Desplegar en AWS con Terraform
En la terminal de VS Code:
```bash
cd terraform
terraform init
terraform plan
terraform apply -auto-approve
```
Al terminar (~2 minutos), Terraform te mostrará en pantalla las URLs listas de:
* `url_sitio_andysmotors`
* `url_grafana` (usuario `admin`, clave `admin`)
* `url_prometheus`
* `comando_ssh`

> **IMPORTANTE:** Espera unos **3 a 4 minutos** después del `terraform apply` para que el script `user_data` termine de compilar los contenedores Docker e instalar CloudWatch Agent.

## Paso 5: Confirmar SNS y verificar Targets (ANTES de simular)
1. **Revisa tu correo electrónico** (incluyendo Spam) y haz clic en **"Confirm subscription"** en el correo de AWS Notifications (Amazon SNS).
2. Entra a **Prometheus** (`http://<IP>:9090/targets`) y verifica que todos los targets estén en estado **UP**.
3. Entra a **Grafana** (`http://<IP>:3000`, `admin` / `admin`) $ightarrow$ **Dashboards** $ightarrow$ carpeta **Andys Motors EFT**: ya verás los **3 dashboards creados y funcionando** (`01 - Infraestructura`, `02 - Negocio`, `03 - Costos y Pérdidas`).

## Paso 6: Ejecutar la simulación y grabar evidencias
Conéctate por SSH a tu instancia usando el `comando_ssh` que entregó Terraform:
```bash
cd ~/ADY1103-Activities/Casos/AndysMotors/eft
export ANDYS_ADMIN_TOKEN=andys-lab

# Para prueba rápida (~31 min):
python3 scripts/simular_incidente.py --velocidad 12 --salida ~/evidencias

# O simulación completa oficial (~62 min):
python3 scripts/simular_incidente.py --salida ~/evidencias
```
Mientras corre:
* Graba los GIFs/videos de los 3 dashboards en Grafana (con rango `Last 1 hour` y refresco `10s`).
* Toma capturas de CloudWatch Logs, el Dashboard Unificado, la Alarma en estado `ALARM` y el correo de SNS recibido.
* Descarga la bitácora CSV desde la instancia (`scp -i vockey.pem ubuntu@<IP>:~/evidencias/bitacora_incidente_*.csv ./evidencias/`).

## Paso 7: Limpieza al terminar (OBLIGATORIO en Learner Lab)
Cuando ya tengas todas tus capturas, GIFs y bitácora descargadas en tu PC:
```bash
cd terraform
terraform destroy -auto-approve
```
