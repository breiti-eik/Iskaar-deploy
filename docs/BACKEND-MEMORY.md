# Backend: Speichergrenze und Limits (ISKAAR-0105)

Das Backend (Spring Boot, Java 21) läuft im Container mit einem Speicherlimit. Die JVM richtet ihren
Heap (Objektspeicher) nach diesem Limit aus. Dieses Dokument begründet die gewählten Werte für die
geplanten Server (Phase 1: 2 vCPU und 4 GB RAM mit Docker Compose, Phase 2: 4 vCPU und 8 GB RAM mit k3s).
Die Limits sind bewusst großzügig gewählt.

## Einstellungen

| Wo | CPU | Speicher |
|---|---|---|
| Backend-`Dockerfile` | | `ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=50"` (im Container überschreibbar) |
| `docker-compose.full-stack.yml` | kein Limit | Limit 1536 MiB |
| `k8s/backend-deployment.yaml` | Request 200m, Limit 2000m | Request 512 MiB, Limit 1536 MiB |
| `helm/iskaar/values-stage.yaml` | Request 200m, Limit 2000m | Request 512 MiB, Limit 1536 MiB |
| `helm/iskaar/values-prod.yaml` (2 Replikas) | Request 200m, Limit 2000m | Request 512 MiB, Limit 1536 MiB |

Mit 1536 MiB Limit darf der Heap bis ca. 740 MiB wachsen (50 %). Der Normalbetrieb braucht weniger als
die Hälfte davon, der Rest ist Reserve.

## Warum 50 %

Ohne Angabe nimmt die JVM nur 25 % des Container-Limits als maximalen Heap. Der Container braucht
außerdem Speicher außerhalb des Heaps: Metaspace, Code-Cache, Thread-Stacks, GC-Strukturen. Das sind
**ca. 300 MiB**, weitgehend unabhängig von der Heap-Größe.

Der Worst Case ist ein Heap, der bis zur Obergrenze wächst. Gemessen wurde er mit
`-XX:InitialRAMPercentage=<wie MaxRAMPercentage> -XX:+AlwaysPreTouch` (der Heap ist sofort voll belegt)
und 20 parallelen Spielen mit je 3 Bots ohne Bot-Pause:

| Limit | MaxRAMPercentage | Heap max | Prozess max (RSS) | Ergebnis |
|---|---|---|---|---|
| 512 MiB | 75 | 371 MiB | nicht startfähig | **OOMKilled** (Exit 137) |
| 768 MiB | 50 | 371 MiB | 684 MiB | stabil, 84 MiB Reserve |
| 1024 MiB | 50 | 495 MiB | 816 MiB | stabil, 208 MiB Reserve |
| **1536 MiB** | **50** | 742 MiB | 1085 MiB | stabil, **451 MiB Reserve** |

Faustregel: Heap max plus ca. 300 MiB muss unter dem Limit liegen. 75 % ist zu viel (unter 1024 MiB
wären es 768 + 300 > 1024), 50 % passt immer mit Reserve.

## Normalbetrieb

Mit den echten Einstellungen (Compose, Limit 1536 MiB, natürliche Bot-Pause, 20 Spiele) lag der Prozess
bei **351 bis 401 MiB**, der belegte Heap bei 86 MiB. Ohne Limit und ohne Option, wie vorher, waren es bei
einem Spiel 446 bis 526 MiB, weil die JVM sich dann am RAM des ganzen Rechners orientiert.

CPU: Im Mittel nutzt das Backend etwa 10 % eines Kerns. Die Spitzen von bis zu 3 Kernen in den
Lasttests entstanden nur ohne Bot-Pause und mit 20 Spielen gleichzeitig. Das CPU-Limit von 2000m entspricht
den 2 vCPU des Servers und drosselt nicht.

## Bilanz für die Zielserver

Der Betrieb ist in zwei Phasen geplant. Die Limits (Backend 1536 MiB, 2000m CPU) passen zu beiden.

### Phase 1: Testbetrieb, Server S (2 vCPU, 4 GB RAM, 100 GB NVMe-SSD), nur Docker Compose

Es läuft `docker-compose.full-stack.yml` ohne Monitoring und ohne Kubernetes.

| Posten | Speicher |
|---|---|
| Betriebssystem + Docker | ca. 0,5 GB (Schätzung) |
| PostgreSQL | 0,03 bis 0,25 GB (gemessen 25 bis 52 MiB) |
| Frontend (nginx) | unter 0,05 GB |
| Backend, im Normalbetrieb | ca. 0,4 GB |
| Backend, Worst Case (Limit) | 1,5 GB |
| **Summe mit Backend am Limit** | **ca. 2,3 GB, 1,7 GB frei** |

Die Spielstände sind klein, die 100 GB SSD sind kein Engpass. Abgeschlossene und verwaiste Spiele werden
regelmäßig gelöscht (ISKAAR-0041).

### Phase 2: k3s mit Monitoring, Server M (4 vCPU, 8 GB RAM, 200 GB NVMe-SSD)

Dann gelten `k8s/` bzw. `helm/` mit dem Monitoring aus `k8s/monitoring`.

| Posten | Speicher (Worst Case = Limits) |
|---|---|
| Betriebssystem + k3s | ca. 1,0 GB (Schätzung) |
| PostgreSQL | 0,25 GB |
| Frontend (nginx) | 0,1 GB |
| Backend, 2 Replikas (`values-prod.yaml`) | 2 × 1,5 GB = 3,0 GB |
| Monitoring (Prometheus 1 GiB, Grafana 256 MiB, Alertmanager 128 MiB) | ca. 1,4 GB |
| **Summe, alles am Limit** | **ca. 5,8 GB, 2,2 GB frei** |

Im Normalbetrieb braucht jedes Backend nur ca. 0,4 GB, die Summe liegt dann bei rund 3,5 GB. Die
2000m CPU je Backend passen zu 4 vCPU. Die Werte in Phase 2 sind eine Rechnung aus den Limits und
den Messwerten des Backends, nicht gemessen; Prometheus, Grafana und k3s wurden nicht ausgemessen.

## Messung nachvollziehen

- Das Backend-Image wird mit Limit und JVM-Optionen gestartet (`mem_limit`, `JAVA_TOOL_OPTIONS`).
- Last: mehrere Spiele mit je einem skriptgesteuerten Menschen und 3 Bots. Für den Worst Case war die
  Bot-Pause auf 0 gesetzt (`game.bot.action-delay.min-ms` und `max-ms`), damit die Bots dauernd handeln.
- Kontrolle: `docker stats` (Prozessspeicher), Actuator `jvm.memory.max` (Heap-Grenze) und
  `docker inspect` (`OOMKilled`).
- Die Werte gelten für den Stand vom 05.12.2026 (Backend 0.9.0-SNAPSHOT). Mit größeren Spielständen oder
  deutlich mehr gleichzeitigen Spielen sollte die Messung wiederholt werden.

## Im Cluster prüfen

Nach dem Deployment sollte kein Pod `OOMKilled` melden:

```bash
kubectl -n iskaar get pods
kubectl -n iskaar describe pod -l app.kubernetes.io/name=iskaar-backend | grep -A3 "Last State"
```
