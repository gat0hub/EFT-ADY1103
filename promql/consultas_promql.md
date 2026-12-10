# Consultas PromQL Optimizadas - EFT ADY1103 (Andys Motors)

## 1. Consultas de Infraestructura (Aislamiento de Fallas - Indicador 4)

### 1.1 Latencia p95 por plataforma (detecta `db_lenta` y `gateway_lento`)
```promql
histogram_quantile(0.95, sum by (le, servicio) (rate(http_request_duration_seconds_bucket[2m])))
```
* **Propósito:** Calcula el percentil 95 de latencia de respuesta por microservicio en una ventana móvil de 2 minutos. Permite contrastar inmediatamente con el SLO ($\le 2	ext{ s}$) y SLA ($\le 3	ext{ s}$).

### 1.2 Latencia p95 del proveedor externo de pagos (aislamiento de dependencia)
```promql
histogram_quantile(0.95, sum by (le) (rate(dependencia_request_duration_seconds_bucket{destino="gateway-externo"}[2m])))
```
* **Propósito:** Aísla la latencia exclusiva del proveedor externo de pagos. Permite demostrar a gerencia y soporte que la lentitud de pagos proviene de un tercero y no de saturación de CPU propia.

### 1.3 Disponibilidad técnica global (respuestas no-5xx)
```promql
100 * (1 - (sum(rate(http_requests_total{status_code=~"5.."}[2m])) / clamp_min(sum(rate(http_requests_total[2m])), 0.001)))
```
* **Propósito:** Mide el cumplimiento del SLI de disponibilidad técnica (SLO $\ge 99.5\%$, SLA $\ge 99.0\%$) evitando divisiones por cero mediante `clamp_min`.

### 1.4 Utilización de CPU del host EC2 (`node_exporter`)
```promql
100 - (avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[2m])) * 100)
```
* **Propósito:** Demuestra el hallazgo central del Post-Mortem: durante fallas críticas de negocio, la CPU se mantiene por debajo del umbral tradicional del 80%.

---

## 2. Consultas de Negocio (Detección de Fallas Silenciosas)

### 2.1 Tasa de éxito real de agendamientos (%)
```promql
100 * (sum(increase(agendamientos_confirmados_total[5m])) / clamp_min(sum(increase(agendamientos_solicitados_total[5m])), 1))
```

### 2.2 Tasa de pagos rechazados o con error (%)
```promql
100 * (sum(rate(pagos_total{resultado!="aprobado"}[2m])) / clamp_min(sum(rate(pagos_total[2m])), 0.001))
```

---

## 3. Consultas FinOps (Valorización en CLP - Sección 4.2 Post-Mortem)

### 3.1 Pérdida estimada por agendamientos no persistidos (CLP 279.720 c/u)
```promql
clamp_min(sum(increase(agendamientos_solicitados_total[$__range])) - sum(increase(agendamientos_confirmados_total[$__range])), 0) * 279720
```

### 3.2 Pérdida estimada por oportunidades CRM huérfanas (CLP 186.480 c/u)
```promql
clamp_min(sum(increase(oportunidades_creadas_total[$__range])) - sum(increase(oportunidades_vinculadas_total[$__range])), 0) * 186480
```

### 3.3 Pérdida estimada por pagos fallidos sobre la tasa normal del 4% (22% abandono × CLP 1.132.200)
```promql
clamp_min(sum(increase(pagos_total{resultado!="aprobado"}[$__range])) - (0.04 * sum(increase(pagos_total[$__range]))), 0) * 0.22 * 1132200
```
