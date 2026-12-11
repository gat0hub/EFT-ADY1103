# Informe Técnico Ejecutivo - EFT ADY1103: Plan de Observabilidad Andys Motors

## Declaración de Uso de IA

* **Herramienta utilizada:** Claude.
* **Propósito específico:** Apoyo en el diseño de la infraestructura como código en Terraform. 
* **Prompts utilizados:**
  1. *"Análisis de las instrucciones y pauta de corrección de la EFT ADY1103 junto al documento Post-Mortem INC-2026-1114 y el script `simular_incidente.py`."*
  2. *"Edita la infra como código incluyendo instancia EC2 `t3.medium`, Prometheus, `node_exporter`, Grafana, CloudWatch, filtros métricos, alarma SNS y etiquetado global."*
  3. *"Asistencia en la verificación operativa en EC2, prueba dirigida de disparo de alerta SNS, análisis de la bitácora CSV real (`bitacora_incidente.csv`)"*
  4. *"Ayudar corregir el README de incongruencias basadas en las capturas tomadas."*
  5. *"Crear una guía para hacer el paso paso de la implementacion"*

---

## 1. Introducción

**Andys Motors** es una empresa del rubro automotriz dedicada a la comercialización de vehículos nuevos y usados en cinco sucursales (Santiago Centro, Providencia, Maipú, Concepción y Viña del Mar). Su operación comercial depende de un ecosistema digital compuesto por seis plataformas detrás de un balanceador **HAProxy** y respaldadas por una base de datos central (**PostgreSQL / RDS**):

* **Sitio Web (`web`):** catálogo público, solicitudes de contacto y agendamiento de visitas.
* **Inventario (`stock`):** consulta de disponibilidad de vehículos por sucursal.
* **Agendamiento (`agenda`):** registro y persistencia de visitas comerciales en base de datos.
* **CRM (`crm`):** registro de clientes, creación y vinculación de oportunidades comerciales.
* **Pagos (`pagos`) y Proveedor Externo (`gateway`):** autorización y cobro de reservas o pies en caja.

El presente informe documenta el diseño, implementación y validación del plan de mejora de observabilidad (acciones correctivas **AC-1 a AC-7**) solicitado tras el incidente crítico de Nivel 1 **INC-2026-1114 ("Sábado de agendas fantasma")**.

---

## 2. Planteamiento del Problema

El sábado 14 de noviembre de 2026, durante la **Feria de Usados Certificados**, cuatro fallas encadenadas degradaron la operación comercial durante **4 horas y 38 minutos** (10:12 a 14:50) sin que se disparara **ninguna alerta automática**:

1. **`agenda_silenciosa` (10:12 – 14:50):** Tras desplegar Agenda 2.3.0, el servicio siguió respondiendo `201 Created` en ~30 ms sin persistir en la base de datos (**486 agendamientos perdidos**).
2. **`db_lenta` (11:05 – 13:50):** Un reporte de Marketing sin índice sobre la base de datos primaria agregó entre 300 y 900 ms de latencia transversal a todas las plataformas.
3. **`gateway_lento` y `gateway_rechazos` (11:40 – 14:20):** El proveedor externo de pagos elevó su latencia de ~250 ms a 3–8 segundos y rechazó cerca del 45% de las autorizaciones frente al 4% normal (**229 de 412 pagos fallidos**).
4. **`crm_huerfano` (12:10 – 14:35):** Al desactivar la vinculación para aliviar la base de datos, se generaron **163 oportunidades sin cliente asociado**.

**Causa raíz:** Ausencia de observabilidad orientada al negocio. Mientras el negocio perdía **CLP 154.843.440** ($\approx$ USD 162.993), la CPU de las instancias EC2 no superó el 46%, los *health checks* respondieron `200 OK` y la alarma tradicional (`CPUUtilization > 80%`) jamás se activó. El incidente tuvo un **MTTD de 3 horas y 8 minutos** y solo fue descubierto cuando clientes con confirmación llegaron a la sucursal Maipú y no figuraban en el sistema.

### Niveles de Servicio (SLI / SLO / SLA) Afectados

| SLI | Definición | SLO (09:00–19:00) | SLA Comprometido | Valor Observado en Incidente | Estado |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **Disponibilidad técnica** | Respuestas no-5xx / respuestas totales | $\ge 99,5\%$ | $\ge 99,0\%$ | 98,6% global (Pagos: 85,9%) | **Incumplido** |
| **Latencia p95 – Sitio web** | Percentil 95 de tiempo de respuesta | $\le 2,0\text{ s}$ | $\le 3,0\text{ s}$ | 1,9 s | **Al límite** |
| **Latencia p95 – Pagos** | Percentil 95 de tiempo de respuesta | $\le 2,0\text{ s}$ | $\le 3,0\text{ s}$ | 7,4 s | **Incumplido** |
| **Éxito de negocio – Agenda** | Agendamientos confirmados en BD / solicitados | $\ge 99,0\%$ | $\ge 98,0\%$ | **0%** (10:12 a 14:50) | **Incumplido** |

El presupuesto de error mensual de los tres SLO se consumió por completo en una sola jornada.

---

## 3. Objetivos de la Observabilidad

1. **Correlacionar infraestructura, aplicación y negocio:** Unificar métricas de servidor (EC2), rendimiento técnico (RED y dependencias externas) y resultados comerciales reales (persistencia en Agenda, vinculación en CRM y aprobación de Pagos).
2. **Reducir el MTTD de horas a minutos:** Detectar fallas silenciosas en menos de 2 minutos mediante alertas automatizadas basadas en logs estructurados y métricas personalizadas en AWS CloudWatch + Amazon SNS.
3. **Visibilizar el impacto financiero en tiempo real (FinOps):** Traducir cada evento perdido a pesos chilenos (CLP) según los parámetros de Gerencia Comercial y contrastarlo con el costo real de operar la plataforma de observabilidad.

---

## 4. Desarrollo de la Solución

### 4.1 Arquitectura Integral y Paso a Paso de Implementación

Se implementó una arquitectura automatizada como código (**Terraform IaC**) sobre AWS Academy Learner Lab en una instancia **EC2 `t3.medium`** (2 vCPU, 4 GB RAM, disco raíz de 30 GB `gp3`), elegida específicamente para soportar sin agotamiento de memoria los **11 contenedores** simultáneos (8 del caso Andys Motors + 3 del stack Open Source) junto al **Amazon CloudWatch Agent**.

```text
                          EC2 (t3.medium · LabInstanceProfile)
                 +---------------------------------------------------------+
 Internet :80 -> |  HAProxy :80 :8404                                      |
                 |    web :8081  stock :8082  agenda :8083                 |
                 |    crm :8084  pagos :8085  gateway :8086   postgres     |
                 |         |  /metrics          |  /var/log/andysmotors/    |
                 |         v                    v                          |
                 |  Prometheus :9090 <-- node_exporter :9100               |
                 |         |                CloudWatch Agent ---------------+--> CloudWatch Logs (14d)
                 |         v                                               |      Filtros Métricos
                 |  Grafana :3000  (Infraestructura · Negocio · Costos)    |      Métrica Personalizada
                 +---------------------------------------------------------+      Alarma -> SNS -> Correo
```

#### Paso a paso ejecutado para el despliegue y validación

1. **Aprovisionamiento con Terraform desde Visual Studio Code:** Se configuraron las credenciales temporales de AWS Academy Learner Lab y el archivo `terraform/terraform.tfvars` (responsable y correo de alertas). Mediante `terraform init` y `terraform apply`, se crearon de manera reproducible el Security Group, la instancia EC2 `t3.medium` con `LabInstanceProfile`, el Log Group con retención de 14 días, los 3 filtros métricos, el tópico SNS con suscripción por correo, la alarma operativa de negocio, el Dashboard Unificado en CloudWatch y el etiquetado FinOps global (`default_tags`).
2. **Despliegue automatizado (`user_data.sh.tftpl`):** Al iniciar la instancia Ubuntu 22.04 LTS, se instaló Docker, se clonó el repositorio oficial del caso Andys Motors, se compiló y levantó la plataforma (`docker compose --profile todo up -d`), se desplegó el stack Open Source (**Prometheus**, **node_exporter** y **Grafana** en `network_mode: host` con los 3 dashboards aprovisionados en JSON) y se instaló el **Amazon CloudWatch Agent** apuntando a `/var/log/andysmotors/`.
3. **Verificación previa al incidente:** Mediante conexión directa a la instancia EC2 (`docker ps`), se validó que los **11 contenedores** operaran en estado `Up (healthy)`, que todos los *targets* de Prometheus estuvieran en verde (`UP`) y que los 3 dashboards de Grafana mostraran datos en estado normal.
4. **Simulación del incidente INC-2026-1114:** Desde la terminal de la instancia EC2 se ejecutó el script del caso con velocidad x12 (~31 minutos reales):
   ```bash
   cd /home/ubuntu/ADY1103-Activities/Casos/AndysMotors/eft
   export ANDYS_ADMIN_TOKEN=andys-lab
   python3 scripts/simular_incidente.py --velocidad 12 --salida /home/ubuntu/evidencias
   ```
   Mientras se ejecutó la simulación se capturaron las evidencias de Prometheus, PromQL, los 3 dashboards de Grafana, CloudWatch Logs, Metric Filter, Alarma y Dashboard Unificado, y se rescató el archivo real `evidencias/bitacora_incidente.csv`.
5. **Validación de notificación automática por Amazon SNS:** Confirmada la suscripción del correo en Amazon SNS (estado `Confirmed`), se realizó una activación controlada del escenario `agenda_silenciosa` con generación de agendamientos para verificar y evidenciar la recepción real del correo de alerta `ALARM` en la bandeja de soporte.
6. **Limpieza controlada FinOps:** Finalizada la captura de todas las evidencias y descargada la bitácora CSV, se eliminó toda la infraestructura en AWS mediante `terraform destroy` para evitar consumo ocioso de recursos.

---

### 4.2 Métricas de Infraestructura, Prometheus y Consultas PromQL

La recolección centralizada se configuró con un `scrape_interval` de **15 segundos** y retención TSDB acotada (**15 días / 5 GB**) en `network_mode: host` para leer directamente los endpoints `/metrics` de las 6 plataformas, HAProxy y `node_exporter`.

* Configuración comentada línea por línea: [`monitoring/prometheus/prometheus.yml`](./monitoring/prometheus/prometheus.yml) y [`monitoring/docker-compose.yml`](./monitoring/docker-compose.yml).
* Detalle completo de consultas: [`promql/consultas_promql.md`](./promql/consultas_promql.md).

> **📌 <img width="1479" height="874" alt="image" src="https://github.com/user-attachments/assets/b262c394-b0ae-4c53-847e-aed9817e0eb1" />
<img width="1459" height="334" alt="image" src="https://github.com/user-attachments/assets/777c2bb5-045a-401c-b4e1-47bfe75c1ebf" />

:** Captura de Prometheus (`Status > Targets`) mostrando todos los targets (`prometheus`, `node_exporter`, `haproxy` y `andysmotors_plataformas` 6/6) en estado **UP**.
>
> `![Targets Prometheus UP](evidencias/01_prometheus_targets.png)`

#### Consultas PromQL optimizadas para aislamiento de fallas de infraestructura

1. **Latencia p95 por plataforma (aislamiento de `db_lenta` y `gateway_lento`):**
   ```promql
   histogram_quantile(0.95, sum by (le, servicio) (rate(http_request_duration_seconds_bucket[2m])))
   ```
   > **📌 <img width="1880" height="829" alt="image" src="https://github.com/user-attachments/assets/dcf90c8b-e50a-4dec-bc36-204c0e90ed9e" />
** Captura en Prometheus (`Graph`) ejecutando la consulta de latencia p95 por plataforma durante la falla.
   >
   > `![PromQL Latencia p95](evidencias/10a_promql_latencia.png)`

2. **Latencia p95 del proveedor externo de pagos (aislamiento de dependencia externa):**
   ```promql
   histogram_quantile(0.95, sum by (le) (rate(dependencia_request_duration_seconds_bucket{destino="gateway-externo"}[2m])))
   ```
   > **📌 <img width="1889" height="711" alt="image" src="https://github.com/user-attachments/assets/518f521b-a088-449f-996a-9cc33c096b1a" />
** Captura en Prometheus (`Graph`) ejecutando la consulta de latencia del proveedor externo de pagos.
   >
   > `![PromQL Gateway Externo](evidencias/10b_promql_gateway.png)`

3. **Disponibilidad técnica global (respuestas no-5xx):**
   ```promql
   100 * (1 - (sum(rate(http_requests_total{status_code=~"5.."}[2m])) / clamp_min(sum(rate(http_requests_total[2m])), 0.001)))
   ```
   > **📌 <img width="1884" height="713" alt="image" src="https://github.com/user-attachments/assets/1f3a28e8-fa05-46a6-b78e-1d05b925de09" />
** Captura en Prometheus (`Graph`) ejecutando la consulta de disponibilidad técnica (o uso de CPU EC2).
   >
   > `![PromQL Disponibilidad](evidencias/10c_promql_disponibilidad.png)`

---

### 4.3 Umbrales de Alerta Fundamentados en SLA/SLO

Todos los paneles de Grafana y las alarmas de CloudWatch se semaforizaron con base estricta en los acuerdos de servicio y la tolerancia a fallos comercial de Andys Motors:

| Indicador | Verde (Normal) | Amarillo (SLO / Alerta) | Rojo (SLA / Crítico) | Fundamento de Negocio (Post-Mortem) |
| :--- | :---: | :---: | :---: | :--- |
| **Latencia p95 plataformas** | $\le 2,0\text{ s}$ | $2,0\text{ s} - 3,0\text{ s}$ | $> 3,0\text{ s}$ | Cumplimiento del SLO ($\le 2\text{ s}$) y SLA ($\le 3\text{ s}$); evita abandono en caja y sitio web. |
| **Disponibilidad técnica** | $\ge 99,5\%$ | $99,0\% - 99,5\%$ | $< 99,0\%$ | Protege el presupuesto de error mensual y detecta errores HTTP 5xx. |
| **Éxito de Agendamiento** | $\ge 99,0\%$ | $98,0\% - 99,0\%$ | $< 98,0\%$ | Cada agendamiento no persistido implica CLP 279.720 perdidos y daño reputacional. |
| **Tasa de rechazo de pagos** | $\le 4,0\%$ | $4,0\% - 10,0\%$ | $> 10,0\%$ | 4% es la tasa base normal; superar 10% evidencia anomalía del proveedor antifraude. |
| **Agendamientos descartados (CloudWatch)** | 0 / min | — | $\ge 1$ / min | Tolerancia cero frente a fallas silenciosas (`201 Created` sin escritura en BD). |

---

### 4.4 Instrumentación, Logs Centralizados, Alarma y Notificación SNS en AWS

El **Amazon CloudWatch Agent** ([`monitoring/cloudwatch/amazon-cloudwatch-agent.json`](./monitoring/cloudwatch/amazon-cloudwatch-agent.json)) centraliza en tiempo real los 6 archivos JSON de `/var/log/andysmotors/` en el Log Group `/andysmotors/plataformas` (un Log Stream por servicio, con **retención FinOps de 14 días**).

La trazabilidad completa de la falla silenciosa en AWS sigue este pipeline verificado:
1. **Origen del Log:** Agenda escribe un evento JSON con `"mensaje": "agendamiento descartado sin persistir"`.
2. **Filtro Métrico (`AndysMotors-AgendamientosDescartados`):** Transforma el patrón `{ $.mensaje = "agendamiento descartado sin persistir" }` en la métrica personalizada `AndysMotors/Negocio :: AgendamientosDescartados` (valor `1`).
3. **Alarma Operativa (`AndysMotors-CRITICO-Agendamientos-Descartados`):** Evalúa `Sum >= 1` en 1 período de **60 segundos**, pasando de `OK` a `In alarm`.
4. **Notificación Automática:** Dispara el tópico **Amazon SNS** (`andysmotors-alertas-criticas`), enviando el correo de alerta inmediato al equipo de soporte.
5. **Dashboard Unificado (`AndysMotors-Incidente-Unificado`):** Centraliza en CloudWatch las métricas personalizadas de Agenda y CRM, errores de aplicación, CPU de EC2 y la consulta Logs Insights de eventos `warn`/`error`.

> **📌 <img width="1663" height="172" alt="image" src="https://github.com/user-attachments/assets/9b654ebd-01d6-4926-83bb-bee422bcf6f6" />
** Captura de AWS CloudWatch Logs (`/andysmotors/plataformas`, stream `agenda-...`) mostrando el JSON con `"mensaje": "agendamiento descartado sin persistir"`.
>
> `![CloudWatch Logs Agenda](evidencias/05_cw_logs_agenda.png)`

> **📌 <img width="509" height="564" alt="image" src="https://github.com/user-attachments/assets/a3dcb92a-0b5f-4943-9683-4df29a24cbdb" />
** Captura de la pestaña **Metric filters** del Log Group mostrando `AndysMotors-AgendamientosDescartados`.
>
> `![CloudWatch Metric Filter](evidencias/06_cw_metric_filter.png)`

> **📌 <img width="1657" height="806" alt="image" src="https://github.com/user-attachments/assets/1edfb575-ae5a-42ce-9034-8b6ce0f0e73f" />
** Captura de la alarma `AndysMotors-CRITICO-Agendamientos-Descartados` en estado **In alarm** cruzando el umbral `>= 1`.
>
> `![CloudWatch Alarma Disparada](evidencias/07_cw_alarma_disparada.png)`

> **📌 <img width="1502" height="736" alt="image" src="https://github.com/user-attachments/assets/3341880e-246e-4b3a-b0a9-1a5148a92fdf" />

** Captura del **correo electrónico recibido desde Amazon SNS** mostrando asunto, detalle de la alarma y hora de llegada.
> **Nota metodológica sobre la diferencia horaria entre la Alarma y el Correo SNS:** El tiempo oficial de detección (**MTTD de 59 segundos**) se determinó durante la simulación principal del incidente a partir del historial de AWS CloudWatch: `agenda_silenciosa` se activó a las `02:55:06 UTC`, el primer evento descartado se registró en Logs a las `02:55:39 UTC` y la alarma transitó de `OK` a `In alarm` ejecutando la acción de SNS a las `02:56:05 UTC`. Dado que en ese instante la suscripción del correo en Amazon SNS aún estaba pendiente de confirmación, posteriormente se confirmó la suscripción (estado `Confirmed`) y se realizó la prueba dirigida descrita en el paso 5 de la sección 4.1, generando la notificación real `OK -> ALARM` recibida a las `03:50:05 UTC` (`00:50` hora de Chile) tras detectarse 4 agendamientos descartados en 1 minuto.
> `![Notificación SNS Correo](evidencias/08_sns_correo_recibido.png)`

> **📌 <img width="1912" height="569" alt="image" src="https://github.com/user-attachments/assets/cfac03d2-f04b-40cf-9405-d51c98ab25c2" />
** Captura del **Dashboard Unificado en AWS CloudWatch** (`AndysMotors-Incidente-Unificado`) con sus 4 widgets mostrando los datos del incidente.
>
> `![Dashboard Unificado CloudWatch](evidencias/13_cw_dashboard_unificado.png)`

---

### 4.5 Estrategia FinOps: Etiquetado y Proyección Financiera

#### Taxonomía de Etiquetas (Tags)
Todos los recursos desplegados en AWS (instancia EC2, Security Group, Log Group, tópico SNS y alarma de CloudWatch) fueron etiquetados automáticamente mediante el bloque `default_tags` en [`terraform/providers.tf`](./terraform/providers.tf):

| Clave (Key) | Valor (Value) | Propósito FinOps |
| :--- | :--- | :--- |
| `Proyecto` | `AndysMotors-EFT` | Agrupa el gasto total de la iniciativa. |
| `Asignatura` | `ADY1103` | Identificación académica / unidad de proyecto. |
| `Ambiente` | `Produccion` | Separa costos productivos de entornos de prueba. |
| `Componente` | `Observabilidad` | Aísla el costo específico del stack de monitoreo. |
| `CentroCosto` | `TI-Operaciones` | Atribuye el presupuesto al área responsable. |
| `Responsable` | `Brandon Figueroa` | Trazabilidad del ingeniero propietario del recurso. |
| `Gestionado` | `Terraform` | Identifica recursos bajo gobierno de IaC. |

> **📌 <img width="668" height="413" alt="image" src="https://github.com/user-attachments/assets/f033f14e-4d5b-41b8-a307-d71492ceec0d" />
** Captura de la pestaña **Tags** de la instancia EC2 `andysmotors-eft-server` en AWS.
>
> `![Tags FinOps EC2](evidencias/02_aws_tags_ec2.png)`

> **📌 <img width="999" height="818" alt="image" src="https://github.com/user-attachments/assets/c5e116ae-482a-496c-a922-f4db164f2fba" />
** Captura de AWS CloudWatch Log Group `/andysmotors/plataformas` mostrando la **retención de 14 días** y sus **Tags**.
>
> `![Retención y Tags Log Group](evidencias/03_aws_loggroup_tags.png)`

#### Proyección Financiera (Costo de Observabilidad vs. Pérdidas del Post-Mortem)
Utilizando el tipo de cambio de referencia de la sección 4.2 del Post-Mortem (**1 USD = CLP 950**) y precios de referencia On-Demand en `us-east-1`:

| Recurso de Observabilidad (`us-east-1`) | Costo Mensual (USD) | Costo Anual (USD) | Costo Anual (CLP) |
| :--- | :---: | :---: | :---: |
| Instancia EC2 `t3.medium` On-Demand (730 h/mes) | USD 30,37 | USD 364,44 | CLP 346.218 |
| Volumen EBS 30 GB `gp3` | USD 2,40 | USD 28,80 | CLP 27.360 |
| CloudWatch Logs (~10 GB/mes ingesta + retención 14 días) | USD 5,50 | USD 66,00 | CLP 62.700 |
| CloudWatch Custom Metrics (3) + Alarma (1) + Dashboard (1) | USD 4,00 | USD 48,00 | CLP 45.600 |
| Amazon SNS (notificaciones vía email) | USD 0,00 | USD 0,00 | CLP 0 |
| **Total Plataforma de Observabilidad** | **USD 42,27** *(CLP 40.156)* | **USD 507,24** | **CLP 481.878** |

> **Nota:** En el Dashboard 03 de Grafana se muestra un valor referencial redondeado de **CLP 45.000/mes** como margen conservador frente a fluctuaciones del tipo de cambio y volumen de ingesta de logs, mientras que el cálculo exacto On-Demand corresponde a **CLP 40.156/mes** (USD 42,27 a 1 USD = CLP 950) y **CLP 481.878/año**.
> 
**Justificación económica para Gerencia:**
* **Pérdida directa del incidente INC-2026-1114:** **CLP 154.843.440** ($\approx$ USD 162.993) en una sola tarde.
* **Relación costo-beneficio:** Operar toda la arquitectura de observabilidad durante **un año completo (CLP 481.878)** equivale apenas al **0,31%** de las pérdidas sufridas en ese único incidente.
* **Punto de equilibrio (*Break-even*):** Con un valor esperado de **CLP 279.720** por agendamiento perdido, **evitar tan solo 2 agendamientos perdidos al año** (CLP 559.440) **cubre el 100% del presupuesto anual de observabilidad**. Además, fijar la retención de CloudWatch Logs en 14 días y de Prometheus en 15 días/5 GB evita el crecimiento indefinido de costos de almacenamiento.

---

### 4.6 Evidencias de los 3 Dashboards (Grafana) y Análisis de la Bitácora Real

La simulación del incidente se ejecutó el **10 de diciembre de 2026** (velocidad x12, duración total real de **30 minutos y 51 segundos**, equivalente a la jornada completa de 09:00 a 15:10). El archivo íntegro se encuentra en [`evidencias/bitacora_incidente.csv`](./evidencias/bitacora_incidente.csv).

> **Nota horaria:** La instancia EC2 registra la bitácora en horario **UTC**, mientras que Grafana (`TZ=America/Santiago`) y el correo local muestran **hora de Chile continental (UTC-3)**. Ambas referencias se presentan en la tabla para facilitar la correlación exacta con las capturas.

#### Cronología Real Ejecutada (Bitácora `bitacora_incidente.csv`)

| Hora Incidente | Hora Real EC2 (UTC) | Hora Chile (UTC-3) | Escenario / Hito | Acción | Duración Real | Detección con Nuestra Solución |
| :---: | :---: | :---: | :--- | :---: | :---: | :--- |
| 09:00 | 02:49:06 | 23:49:06 | Inicio Feria de Usados Certificados | Hito | — | Línea base saludable en los 3 dashboards |
| **10:12** | **02:55:06** | **23:55:06** | **`agenda_silenciosa`** (responde 201 sin guardar) | **ON** | 23 min 10 s | **~1 min:** CloudWatch Alarm `In alarm` + SNS y caída a 0% en Dashboard Negocio |
| 10:30 | 02:56:36 | 23:56:36 | Correo masivo de campaña (+9 req/s) | Tráfico | — | Aumento de tasa de peticiones y aceleración de pérdida CLP |
| **11:05** | **02:59:31** | **23:59:31** | **`db_lenta`** (consulta sin índice en BD) | **ON** | 13 min 45 s | **~15–30 s:** Latencia p95 transversal sube en Dashboard Infraestructura |
| **11:40** | **03:02:26** | **00:02:26** | **`gateway_lento`** (proveedor de pagos saturado) | **ON** | 12 min 05 s | **~15–30 s:** Panel *Proveedor Externo p95* pasa a rojo (> 3 s) con CPU EC2 baja |
| **12:10** | **03:04:56** | **00:04:56** | **`crm_huerfano`** (oportunidades sin cliente) | **ON** | 12 min 04 s | **~15–30 s:** Separación de líneas en panel CRM (Dashboard Negocio) y subida CLP |
| **12:30** | **03:06:36** | **00:06:36** | **`gateway_rechazos`** (rechaza ~45% pagos) | **ON** | 9 min 10 s | **~15–30 s:** Tasa de rechazo de pagos supera 10% (rojo) y dispara pérdida en CLP |
| 13:20 | 03:10:46 | 00:10:46 | *Hito Post-Mortem: Detección manual en Maipú* | Hito | — | Nuestra solución ya llevaba **~14–15 min reales** (~3 h simuladas) alertando |
| 13:50–14:50 | 03:13:16–03:18:16 | 00:13:16–00:18:16 | Apagado secuencial de las 5 fallas | OFF | — | Retorno progresivo a verde en Grafana y estado `OK` en CloudWatch |
| 15:10 | 03:19:56 | 00:19:56 | Cierre del incidente | Hito | Total: 30m 51s | Operación normalizada |

**Comparación de MTTD:**
* **En el Post-Mortem (sin observabilidad de negocio):** **3 horas y 8 minutos** (detectado por reclamos presenciales).
* **Con nuestra solución implementada:** **~1 minuto** en CloudWatch Alarm/SNS (período de evaluación de 60 s) y **~15 a 30 segundos** en los tableros de Grafana (`scrape_interval: 15s`), reduciendo el tiempo de detección en más de un **99%**.

#### Evidencias Visuales de los 3 Dashboards en Grafana

> **📌 <img width="1588" height="638" alt="image" src="https://github.com/user-attachments/assets/8bbae03b-b16b-43e4-a608-f997a46fd8a5" />
<img width="1589" height="638" alt="image" src="https://github.com/user-attachments/assets/8263316c-b2c4-4487-883c-ee5693ee4672" />
<img width="1611" height="592" alt="image" src="https://github.com/user-attachments/assets/0341bbce-dbaa-4646-8deb-3cda1740c677" />
** Estado inicial saludable (verde) antes del incidente.
>
> `![Estado Inicial Normal](evidencias/00_grafana_estado_normal.png)`

1. **Dashboard 01 – Infraestructura y Performance (Técnico – AC-1):**
   * Muestra cómo la latencia p95 por plataforma y la latencia del proveedor externo cruzan el umbral rojo (> 3 s) durante `db_lenta` y `gateway_lento`, mientras la CPU del host EC2 permanece baja.
   > **📌 <img width="1606" height="643" alt="image" src="https://github.com/user-attachments/assets/9a9f92b4-eb65-49da-893c-429abca7bfa5" />
** Captura del Dashboard **01 - Infraestructura** durante la falla (`db_lenta` y `gateway_lento`).
   >
   > `![Dashboard Infraestructura en Falla](evidencias/09_grafana_infra_falla.png)`

2. **Dashboard 02 – Operaciones y Negocio (Ejecutivo – AC-2):**
   * Revela las fallas silenciosas invisibles para la infraestructura: separación inmediata de *Agendamientos Solicitados vs. Confirmados*, *Oportunidades CRM Creadas vs. Vinculadas* y disparo de la *Tasa de Pagos Rechazados*.
   > **📌 <img width="1603" height="653" alt="image" src="https://github.com/user-attachments/assets/75c11934-e17d-40fb-a610-b6363eb1895b" />
** Captura del Dashboard **02 - Negocio** detectando `agenda_silenciosa` (éxito cae a rojo).
   >
   > `![Dashboard Negocio Agenda](evidencias/04_grafana_negocio_agenda.png)`
   >
   > **📌 <img width="1604" height="647" alt="image" src="https://github.com/user-attachments/assets/7150d936-034b-4551-bc2a-184ab43e68e0" />
** Captura del Dashboard **02 - Negocio** en el pico de fallas (`crm_huerfano` y `gateway_rechazos`).
   >
   > `![Dashboard Negocio Completo](evidencias/11_grafana_negocio_completo.png)`

3. **Dashboard 03 – Costos y Pérdidas en Tiempo Real (FinOps – AC-3):**
   * Valoriza automáticamente cada pérdida en CLP usando los parámetros de la sección 4.2 del Post-Mortem y lo contrasta contra el costo mensual de observabilidad (~CLP 45.000 de referencia redondeada en el panel; CLP 40.156 exactos según la tabla FinOps de la sección 4.5).
   > **📌 <img width="1603" height="571" alt="image" src="https://github.com/user-attachments/assets/69ae63aa-2a0d-4ecc-ba01-21248d9c3f5a" />
** Captura del Dashboard **03 - Costos y Pérdidas** durante el pico máximo de fallas mostrando las pérdidas en CLP.
   >
   > `![Dashboard Costos y Pérdidas](evidencias/12_grafana_costos_perdidas.png)`
   > Los montos acumulados visualizados en Grafana durante el pico y el cierre de la prueba (CLP 358 M y CLP 718 M respectivamente) son superiores a la pérdida histórica del Post-Mortem (**CLP 154.843.440**) debido a que la simulación se ejecutó en modo acelerado (`--velocidad 12`) con ráfagas intensivas de tráfico sintético de campaña (`+9 req/s`), generando un volumen de transacciones por minuto mayor al de la jornada original. Sin embargo, las fórmulas PromQL aplican estrictamente los parámetros comerciales oficiales del Post-Mortem (CLP 279.720 por agendamiento descartado, CLP 186.480 por oportunidad CRM huérfana y CLP 1.132.200 × 22% de abandono sobre el exceso del 4% en pagos rechazados), y la proyección financiera FinOps oficial (**CLP 481.878/año** frente a **CLP 154.843.440** perdidos) se calcula exclusivamente sobre las cifras reales del incidente INC-2026-1114.

4. **Vista de Ciclo Completo (Antes -> Durante -> Recuperación):**
   > **📌 
:** Capturas finales de los 3 dashboards al cierre de la simulación (`Last 1 hour`) mostrando inicio normal, pico de incidente y recuperación a verde.
   > <img width="1596" height="658" alt="image" src="https://github.com/user-attachments/assets/896e510d-7b49-49b1-bcce-64c8aec3f3be" />
   > `![Resumen Ciclo Completo Infraestructura](evidencias/14_grafana_resumen_infra.png)`
   > 
   > <img width="1597" height="637" alt="image" src="https://github.com/user-attachments/assets/e7619d10-12bd-4c04-b5c7-dc798d1655db" />

   > `![Resumen Ciclo Completo Negocio](evidencias/15_grafana_resumen_negocio.png)`
   > 
   > <img width="1603" height="558" alt="image" src="https://github.com/user-attachments/assets/066e97d1-2dbc-4cd1-b585-7cc9a0b093de" />

   > `![Resumen Ciclo Completo Costos](evidencias/16_grafana_resumen_costos.png)`
   > *"Los montos en el gráfico de Grafana son más altos que los del Post-Mortem porque la simulación acelerada (`--velocidad 12`) inyecta tráfico sintético mucho más intenso por minuto; no obstante, las fórmulas usan exactamente las valorizaciones unitarias de Gerencia Comercial y toda nuestra evaluación FinOps (**CLP 481.878 al año** contra **CLP 154,8 millones** perdidos) está respaldada con las cifras reales del Post-Mortem."*

---

## 5. Conclusiones

La reproducción controlada del incidente **INC-2026-1114** confirmó empíricamente el hallazgo central del Post-Mortem: depender exclusivamente de métricas de infraestructura (CPU y *health checks* HTTP) deja a la empresa completamente ciega frente a fallas de persistencia de datos, degradaciones de terceros y desconexiones de lógica comercial.

Al integrar **Prometheus y Grafana** (observabilidad técnica, de negocio y financiera en tiempo real) con **AWS CloudWatch Logs, filtros métricos y Amazon SNS** (alertamiento proactivo sobre logs estructurados), Andys Motors transforma su capacidad de respuesta:
* **Detección temprana:** El MTTD pasa de **3 horas y 8 minutos** a **~1 minuto**, permitiendo ejecutar un *rollback* inmediato antes de acumular cientos de clientes afectados en sucursales.
* **Decisión gerencial informada:** Visibilizar la pérdida en pesos chilenos por minuto elimina la subestimación de incidentes (evitando que fallas críticas queden estancadas como tickets P3).
* **Inversión FinOps indiscutible:** Con un costo anual proyectado de **CLP 481.878** (0,31% del impacto de un solo incidente) y controles explícitos de retención y etiquetado, la plataforma de observabilidad se autofinancia evitando la pérdida de apenas dos agendamientos al año.
