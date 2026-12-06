# Iskaar Deploy

Gemeinsames Deployment-Repository für das Iskaar-Projekt. Enthält alle Kubernetes-Manifeste und Docker-Compose-Konfigurationen für den Full-Stack (PostgreSQL, Spring Boot Backend, Nginx Frontend).

## Struktur

```
├── k8s/                             # Kubernetes Manifeste
│   ├── namespace.yaml               # Namespace "iskaar"
│   ├── postgres-secret.yaml         # DB-Credentials (Platzhalter)
│   ├── postgres-pvc.yaml            # PersistentVolumeClaim (1Gi)
│   ├── postgresql-deployment.yaml
│   ├── postgresql-service.yaml
│   ├── backend-deployment.yaml
│   ├── backend-service.yaml
│   ├── frontend-deployment.yaml
│   ├── frontend-service.yaml
│   ├── ingress.yaml                 # Nginx Ingress + WebSocket + TLS
│   ├── cluster-issuer.yaml          # cert-manager SelfSigned ClusterIssuer
│   └── monitoring/                  # Monitoring & Alerting Stack
│       ├── 00-namespace.yaml            # Namespace "monitoring"
│       ├── 01-prometheus-servicemonitor.yaml  # Scraping-Config für Backend
│       ├── 02-prometheus-rules.yaml     # Alert-Regeln (6 Alerts)
│       ├── 03-alertmanager-config.yaml  # Routing + Webhook-Receiver
│       ├── 04-alertmanager-deployment.yaml
│       ├── 05-grafana-datasource-config.yaml
│       ├── 06-grafana-dashboard-config.yaml
│       ├── 07-grafana-dashboard-json.yaml   # "Iskaar Overview" Dashboard
│       ├── 08-grafana-deployment.yaml
│       ├── 09-grafana-ingress.yaml
│       └── 10-prometheus-cr.yaml        # Prometheus Operator CR + RBAC
├── docker-compose.full-stack.yml    # Full-Stack für LAN/WLAN-Spiel
├── scripts/                         # Deploy- und Validierungsskripte
└── README.md
```

## Projekt-/Repo-Struktur (Workspace)

Alle Iskaar-Repos liegen als Geschwister-Verzeichnisse im selben Workspace:

```
Workspace/
├── iskaarBE/                    # Backend-Repository
│   └── iskaar-be/
│       └── iskaar/              # Maven Multi-Module Root
│           ├── iskaar-domain/       # Reine Spiellogik (keine Frameworks)
│           ├── iskaar-application/  # Use Cases, Orchestrierung
│           ├── iskaar-infrastructure/ # WebSocket, Persistence, Metriken
│           └── iskaar-bootstrap/    # Spring Boot Entry Point, REST, Config
├── iskaarFE/                    # Frontend-Repository
│   └── iskaar-frontend/
│       └── src/                 # React + Phaser 3 (TypeScript, Vite)
├── Iskaar-deploy/               # Deployment-Repository (dieses Repo)
│   ├── k8s/                     # Kubernetes-Manifeste (App + Monitoring)
│   ├── docker-compose.full-stack.yml
│   └── scripts/
└── docs/                        # Übergreifende Dokumentation, Roadmap
```

> **Wichtig:** Die `docker-compose.full-stack.yml` referenziert die Geschwister-Repos über relative Pfade (`../iskaarBE`, `../iskaarFE/iskaar-frontend`). Die Verzeichnisstruktur darf nicht geändert werden, sonst schlägt der Build fehl.

---

## Deployment: Readiness- und Minikube-Modus

Das Deployment wird über `scripts/deploy.sh` (bzw. den PowerShell-/WSL-Wrapper `scripts/deploy.ps1`) orchestriert. Es gibt genau zwei Modi, gesteuert über `--deploy`:

- **Readiness-Modus (`deploy=false`, sicherer Standard):** Baut, testet und validiert alles für ein Deployment Nötige (Backend-/Frontend-Builds und -Tests, lokale Image-Builds, `helm lint`/`helm template`, Client-Dry-Run der Manifeste), **ohne** eine einzige Cluster-Ressource anzuwenden und **ohne** `docker push`.
- **Minikube-Modus (`deploy=true`, nur `dev`):** Bereitet ausschließlich das **lokale** Minikube-Ziel vor und rollt den Stack in fester Reihenfolge aus. Es werden keine Remote-Kubeconfig, kein fremder Kontext und keine Remote-Registry akzeptiert.

```bash
# Sicherer Standard: Readiness ohne Cluster-Mutation (deploy=false ist Default)
./scripts/deploy.sh dev
# Readiness auch für stage/prod (reine Validierung, keine Mutation)
./scripts/deploy.sh stage
./scripts/deploy.sh prod

# Lokaler Minikube-Deploy (nur dev; Local_Secret vorher bereitstellen)
./scripts/deploy.sh dev --deploy true
# Optional mit Monitoring-Stack
./scripts/deploy.sh dev --deploy true --monitoring true
```

Details zu Voraussetzungen, kopierbaren Bash-/WSL-/PowerShell-Aufrufen, der Konsolenausgabe (Modus, Ziel, Phasenstatus, effektive URLs, Rollback), lokalen Secrets und den Sicherheitsgrenzen stehen in [`docs/DEPLOYMENT-READINESS.md`](docs/DEPLOYMENT-READINESS.md). Die folgenden Abschnitte (Docker Compose, Kubernetes-Manifeste, TLS, Monitoring) beschreiben die zugrunde liegenden Ressourcen; für den orchestrierten Ablauf gilt der Modusvertrag oben.

---

## Docker Compose — LAN/WLAN-Spiel

Mit Docker Compose lässt sich das komplette Iskaar-Kartenspiel (Frontend + Backend + Datenbank) lokal starten und für alle Geräte im selben Netzwerk spielbar machen.

### Voraussetzungen

- [Docker Desktop](https://www.docker.com/products/docker-desktop/) installiert und gestartet
- Die App-Repos (`iskaarBE`, `iskaarFE`) liegen als Geschwister-Verzeichnisse neben diesem Repo

### Spiel starten

```bash
docker compose -f docker-compose.full-stack.yml up --build
```

Das startet:
- **PostgreSQL** — Datenbank (intern, kein externer Port)
- **Backend** — Spring Boot auf Port 8080 (optional von außen erreichbar, z. B. für Swagger oder Health-Checks)
- **Frontend** — Nginx auf Port 3000; leitet REST (`/games`, `/auth`, `/profile`) und WebSocket (`/ws`) an das Backend weiter (`nginx.compose.conf`)

> **Speicher:** Das Backend ist auf 1,5 GiB (1536 MiB) begrenzt und die JVM richtet ihren Heap danach aus (`-XX:MaxRAMPercentage=50`). Das passt zu einem Server mit 2 vCPU und 4 GB RAM. Gemessene Werte und Begründung: [`docs/BACKEND-MEMORY.md`](docs/BACKEND-MEMORY.md).

> **Tipp:** Mit `-d` im Hintergrund starten:
> ```bash
> docker compose -f docker-compose.full-stack.yml up --build -d
> ```

### Mitspieler im LAN/WLAN einladen

Andere Geräte im gleichen Netzwerk können über die lokale IP-Adresse des Host-Rechners beitreten:

```
http://<HOST-IP>:3000
```

#### IP-Adresse herausfinden

| Betriebssystem | Befehl |
|---|---|
| Windows | `ipconfig` → IPv4-Adresse unter "WLAN" oder "Ethernet" |
| macOS | `ipconfig getifaddr en0` |
| Linux | `hostname -I \| awk '{print $1}'` |

### Firewall konfigurieren

Für das Spielen reicht **Port 3000**: Das Frontend leitet alle Anfragen an das Backend weiter. Port 8080 muss nur freigegeben werden, wenn das Backend direkt erreichbar sein soll.

**Windows (PowerShell als Admin):**
```powershell
New-NetFirewallRule -DisplayName "Iskaar LAN" -Direction Inbound -Protocol TCP -LocalPort 3000,8080 -Action Allow -Profile Private
```

**Linux (ufw):**
```bash
sudo ufw allow 3000/tcp
sudo ufw allow 8080/tcp
```

### Spiel stoppen

```bash
# Stoppen (Daten bleiben erhalten)
docker compose -f docker-compose.full-stack.yml down

# Stoppen + Datenbank-Reset
docker compose -f docker-compose.full-stack.yml down -v
```

### HTTPS für den Server (Testbetrieb)

Für einen Server im Internet läuft zusätzlich **Caddy** davor (`docker-compose.https.yml`). Caddy holt und erneuert das Let's-Encrypt-Zertifikat selbst, leitet HTTP auf HTTPS um und ist der einzige öffentliche Einstieg (Ports **80** und **443**). Die Ports 3000 und 8080 werden in diesem Modus nicht mehr veröffentlicht. Ohne HTTPS gehen Passwörter und Tokens der Accounts im Klartext übers Netz, deshalb gehört dieser Modus auf jeden öffentlichen Server.

1. **Hostnamen wählen:**
   - ohne DNS: die IP-Adresse des Servers mit Bindestrichen plus `.sslip.io`, z. B. `203-0-113-5.sslip.io`
   - mit eigener Domain: einen `A`-Eintrag anlegen, z. B. `test.iskaar.com` → IP des Servers. Bei Cloudflare den Eintrag auf „Nur DNS“ (graue Wolke) stellen.
2. **`.env` anlegen:** `.env.example` nach `.env` kopieren und `PUBLIC_HOST` setzen (die Datei wird von Git ignoriert).
3. **Starten:**
   ```bash
   docker compose -f docker-compose.full-stack.yml -f docker-compose.https.yml up --build -d
   ```
4. **Firewall:** Ports 80 und 443 eingehend freigeben (80 braucht Let's Encrypt für die Prüfung).
5. **Prüfen:**
   ```bash
   curl -I https://<PUBLIC_HOST>/games        # HTTP/2 200
   curl -I http://<PUBLIC_HOST>/              # 308, Location: https://...
   ```

Hinweise:
- **Registrierung abschalten:** In der `.env` `REGISTRATION_ENABLED=false` setzen und den Stack mit demselben `up -d`-Befehl neu starten (nur das Backend wird neu erstellt). Das Backend lehnt `POST /auth/register` dann mit 403 ab, das Frontend blendet die Registrieren-Buttons zur Laufzeit aus (kein neuer Frontend-Build nötig). Bestehende Accounts können sich weiter anmelden. Ohne die Variable ist die Registrierung an.
- Die Zertifikate liegen im Ordner `caddy-data/` (von Git ignoriert). Nicht löschen: Let's Encrypt begrenzt, wie oft pro Hostname ein Zertifikat ausgestellt wird. Der Ordner ist absichtlich kein Docker-Volume, damit `down -v` ihn nicht entfernt.
- Es wird Docker Compose **2.24 oder neuer** gebraucht (`!reset`).
- Der Browser verbindet den WebSocket automatisch über `wss://`.
- Das Backend läuft mit dem Profil `local,docker` und erlaubt alle CORS-Origins. Für den Testbetrieb ist das gewollt.
- Lokal testen: `PUBLIC_HOST=localhost` (Caddy nutzt dann seine eigene Test-CA, der Browser zeigt eine Warnung). Ist Port 80 belegt, `HTTP_PORT=8081` in der `.env` setzen.
- Fehlersuche: `docker compose -f docker-compose.full-stack.yml -f docker-compose.https.yml logs caddy`. Typische Ursachen sind ein DNS-Eintrag auf die falsche IP oder eine geschlossene Firewall für Port 80/443.

### Nur Releases deployen (ISKAAR-0111)

Auf einen Server kommt nur ein Release, niemals `develop` oder ein Feature-Branch. Backend, Frontend und Deployment tragen dieselbe Version und sind jeweils mit dem Tag `vX.Y.Z` markiert. Vor jedem Start prÜft `scripts/check-release.sh`, dass alle drei Repositories genau auf demselben Release-Tag stehen und dass POM-`<revision>` und `package.json` diese Version tragen.

```bash
cd /opt/iskaar
for r in iskaarBE iskaarFE Iskaar-deploy; do git -C $r fetch --tags; git -C $r checkout vX.Y.Z; done
cd Iskaar-deploy
./scripts/check-release.sh && docker compose -f docker-compose.full-stack.yml -f docker-compose.https.yml up --build -d
```

Das Skript bricht mit `NOT A RELEASE` ab, wenn ein Repository auf einem Branch oder einem anderen Tag steht oder die Versionen nicht zusammenpassen. PrÜfen ohne Server: `scripts/test-check-release.sh`.

### Release-Pipeline (ISKAAR-0114)

Der Workflow `.github/workflows/release.yml` (GitHub Actions) prüft und baut ein Release. Er startet, wenn im Deploy-Repository ein Tag `vX.Y.Z` gepusht wird (der Tag liegt auf `main`). Er veröffentlicht und deployt nichts und pusht nichts; das Deployment bleibt manuell (siehe oben).

1. Backend und Frontend werden mit demselben Tag ausgecheckt.
2. Die getaggten Commits müssen auf den Release-Branches liegen: Deploy `main`, Backend `main`, Frontend `master`.
3. `scripts/check-release.sh`: gleicher Tag überall, POM und `package.json` tragen diese Version.
4. Backend: `./mvnw clean install`. Frontend: `tsc`, `vitest` und `npm run build`.
5. Die Docker-Images des Compose-Stacks werden gebaut (nicht gepusht).

Einmalig einzurichten: im Deploy-Repository das Secret `RELEASE_READ_TOKEN` anlegen (Settings, Secrets and variables, Actions). Es ist ein Fine-grained Token mit Lesezugriff auf *Contents* von `iskaar-be` und `Iskaar-fe`.
### Troubleshooting

| Problem | Lösung |
|---------|--------|
| Seite nicht erreichbar | Firewall-Regeln prüfen |
| „502 Bad Gateway" | Backend noch nicht gestartet — warten oder Logs prüfen |
| WebSocket schlägt fehl | Port 3000 muss offen sein; `nginx.compose.conf` muss im Frontend-Container unter `/etc/nginx/conf.d/default.conf` eingebunden sein |
| Keine Lobby-Verbindung | Alle Geräte im selben LAN/WLAN? |
| Build schlägt fehl | `docker compose build --no-cache` |

```bash
# Logs anzeigen
docker compose -f docker-compose.full-stack.yml logs -f

# Nur Backend-Logs
docker compose -f docker-compose.full-stack.yml logs backend
```

### Portübersicht

| Port | Exponiert | Zweck |
|------|-----------|-------|
| 3000 | ✅ | Spiel (Frontend + API-Proxy) |
| 8080 | ✅ | Direkter Backend-Zugriff, Swagger UI, Health Check |
| 5432 | ❌ | PostgreSQL — nur intern |

---

## Kubernetes Deployment

> **Hinweis:** Der empfohlene Weg ist der orchestrierte Minikube-Modus `./scripts/deploy.sh dev --deploy true` (siehe [`docs/DEPLOYMENT-READINESS.md`](docs/DEPLOYMENT-READINESS.md)). Er übernimmt Reihenfolge, Gates, lokales Secret, TLS und Smoke-Tests automatisch und ist auf das lokale Minikube-`dev`-Ziel begrenzt. Die folgenden manuellen `kubectl apply`-Schritte beschreiben die zugrunde liegenden Ressourcen und sind als Referenz bzw. für gezielte Einzelanwendung gedacht — sie sind **kein** Remote-/Produktionsdeployment.

### Voraussetzungen

- Kubernetes Cluster (lokal, z.B. minikube oder kind)
- `kubectl` auf den lokalen Kontext konfiguriert
- Nginx Ingress Controller installiert
- Container-Images lokal gebaut und im Ziel verfügbar (lokale Registry oder Minikube-Docker-Daemon)

### Alle Manifeste anwenden (manuell)

```bash
kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/postgres-secret.yaml
kubectl apply -f k8s/postgres-pvc.yaml
kubectl apply -f k8s/postgresql-deployment.yaml
kubectl apply -f k8s/postgresql-service.yaml
kubectl apply -f k8s/backend-deployment.yaml
kubectl apply -f k8s/backend-service.yaml
kubectl apply -f k8s/frontend-deployment.yaml
kubectl apply -f k8s/frontend-service.yaml
kubectl apply -f k8s/ingress.yaml
```

### Status prüfen

```bash
kubectl -n iskaar get pods
kubectl -n iskaar get services
kubectl -n iskaar get ingress
```

### Konfiguration

#### Secrets

Die Datei `postgres-secret.yaml` enthält bewusst **nicht produktive** base64-Platzhalter (Placeholder_Secret). Diese Platzhalter sind **kein** lokaler Standard für echte Credentials und werden vom Deploy-Skript ausdrücklich als produktive Quelle abgelehnt.

Der sichere lokale Weg ist das **Local_Secret** `postgres-credentials`, das der Minikube-Modus aus Umgebungsvariablen oder einer git-ignorierten Datei unter `secrets/` bezieht — ohne versionierte Klartext-Credentials. Bereitstellung und Regeln sind in [`docs/DEPLOYMENT-READINESS.md`](docs/DEPLOYMENT-READINESS.md) (Abschnitt „Placeholder_Secret vs. Local_Secret") beschrieben. Zum gezielten manuellen Anlegen (Platzhalter unbedingt durch lokale Werte ersetzen):

```bash
kubectl -n iskaar create secret generic postgres-credentials \
  --from-literal=POSTGRES_DB=<YOUR_LOCAL_DB_NAME> \
  --from-literal=POSTGRES_USER=<YOUR_LOCAL_DB_USER> \
  --from-literal=POSTGRES_PASSWORD=<YOUR_LOCAL_DB_PASSWORD> \
  --dry-run=client -o yaml | kubectl apply -f -
```

#### Images

Die Deployment-Manifeste verwenden Platzhalter-Images (`iskaar-backend:latest`, `iskaar-frontend:latest`). Im Minikube-Modus baut `deploy.sh` die Images lokal (Minikube-Docker-Daemon oder geprüfte lokale Registry) und reicht Tag/Registry/`imagePullPolicy` an Helm durch — kein Remote-Push. Details in [`docs/DEPLOYMENT-READINESS.md`](docs/DEPLOYMENT-READINESS.md).

#### Ingress Hostname

In `k8s/ingress.yaml` den Host `iskaar.example.com` durch den tatsächlichen Hostnamen ersetzen.

---

## TLS/HTTPS (Minikube mit Self-Signed Cert)

Für eine produktionsnahe lokale Entwicklung kann TLS/HTTPS mit cert-manager und einem selbstsignierten Zertifikat aktiviert werden.

> **Hinweis:** Im Minikube-Modus (`./scripts/deploy.sh dev --deploy true`) werden cert-manager, ClusterIssuer, TLS-Ingress und der Zugriff (`minikube tunnel`/Port-Forward) automatisch in fester Reihenfolge eingerichtet und verifiziert — siehe [`docs/DEPLOYMENT-READINESS.md`](docs/DEPLOYMENT-READINESS.md). Die folgende manuelle Sequenz ist die Referenz für die einzelnen Ressourcen; die Windows-/Tunnel-Details stehen in [`k8s/MINIKUBE-TUNNEL.md`](k8s/MINIKUBE-TUNNEL.md).

### Voraussetzungen

| Tool | Mindestversion | Prüfung |
|------|---------------|---------|
| kubectl | v1.28+ | `kubectl version --client` |
| Minikube | v1.32+ | `minikube version` |
| Ingress-Addon | aktiviert | `minikube addons list \| grep ingress` |

### Setup

```bash
# 1. cert-manager installieren
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.17.2/cert-manager.yaml

# 2. Warten bis alle Pods ready (~2 Min)
kubectl get pods -n cert-manager --watch

# 3. ClusterIssuer anwenden
kubectl apply -f k8s/cluster-issuer.yaml

# 4. ClusterIssuer prüfen (READY=True)
kubectl get clusterissuer

# 5. Ingress mit TLS anwenden
kubectl apply -f k8s/ingress.yaml

# 6. Zertifikat prüfen (READY=True)
kubectl get certificate -n iskaar

# 7. Tunnel starten (separates Terminal)
minikube tunnel

# 8. HTTPS testen
curl -k https://iskaar.games
```

### Verifikation

| Prüfung | Kommando | Erwartung |
|---------|----------|-----------|
| cert-manager Pods | `kubectl get pods -n cert-manager` | 3× Running 1/1 |
| ClusterIssuer | `kubectl get clusterissuer` | Ready=True |
| Zertifikat | `kubectl get certificate -n iskaar` | Ready=True |
| TLS Secret | `kubectl get secret iskaar-games-tls -n iskaar` | Typ `kubernetes.io/tls` |
| HTTPS | `curl -k https://iskaar.games` | HTTP 200 |
| SSL-Redirect | `curl -I http://iskaar.games` | 308 → https:// |

### Hinweis: Selbstsigniertes Zertifikat

Da ein selbstsigniertes Zertifikat verwendet wird, zeigt der Browser eine Sicherheitswarnung an. Das ist erwartetes Verhalten für die lokale Entwicklung. Zertifikat im Browser manuell akzeptieren.

### Troubleshooting

| Problem | Lösung |
|---------|--------|
| cert-manager Pods starten nicht | `kubectl describe pod -n cert-manager` — Ressourcen prüfen |
| ClusterIssuer nicht Ready | cert-manager-Logs prüfen |
| Zertifikat nicht ausgestellt | `kubectl describe certificate -n iskaar` |
| HTTPS nicht erreichbar | `minikube tunnel` aktiv? hosts-Eintrag vorhanden? |

---

## Monitoring & Alerting Stack

Der Monitoring-Stack wird im separaten Kubernetes-Namespace `monitoring` deployed und überwacht das Iskaar-Backend.

### Komponenten

| Komponente | Funktion | Port |
|---|---|---|
| **Prometheus** | Metriken-Sammlung (Operator-basiert) | 9090 |
| **Grafana** | Dashboard-Visualisierung | 3000 |
| **Alertmanager** | Alert-Routing & Notifications | 9093 |

### Voraussetzungen

- Kubernetes Cluster mit [Prometheus Operator](https://github.com/prometheus-operator/prometheus-operator) installiert (für CRDs: Prometheus, ServiceMonitor, PrometheusRule)
- Nginx Ingress Controller (für Grafana-Zugriff)

### Monitoring-Stack deployen

```bash
# Namespace + alle Manifeste auf einmal
kubectl apply -f k8s/monitoring/
```

### Grafana-Zugriff (lokaler Cluster)

```bash
kubectl port-forward svc/grafana 3000:3000 -n monitoring
# → http://localhost:3000 (Login: admin / admin)
```

Das Dashboard "Iskaar Overview" wird automatisch provisioniert und enthält 10 Panels:
- **Game Metrics:** Active Games, Connected Players, WebSocket Connections
- **WebSocket:** Message Throughput, Deserialization Errors
- **JVM:** Heap Memory, Non-Heap Memory, GC Pause Duration
- **HTTP:** Response Time Percentiles, Request Rate by Status

### Alert-Regeln

| Alert | Severity | Trigger |
|---|---|---|
| IskaarHighErrorRate | critical | HTTP 5xx > 5% über 5 Min |
| IskaarWebSocketConnectionDrop | warning | Connections > 50% Drop in 2 Min |
| IskaarHighMemoryUsage | warning | Heap > 85% über 5 Min |
| IskaarDeserializationFailures | critical | > 3 Fehler in 5 Min |
| IskaarServiceDown | critical | Backend nicht erreichbar > 1 Min |
| IskaarScrapeFailure | warning | Kein Scrape > 2 Min |

### Webhook-URLs anpassen

Die Alertmanager-Konfiguration (`03-alertmanager-config.yaml`) enthält Platzhalter-URLs für Webhook-Receiver. Vor dem produktiven Einsatz anpassen:

```yaml
# In 03-alertmanager-config.yaml
url: 'http://webhook-receiver.monitoring.svc.cluster.local:5001/alerts'       # Default
url: 'http://critical-webhook-receiver.monitoring.svc.cluster.local:5001/alerts'  # Critical
```

---

## Zusammengehörige Repos

| Repo | Beschreibung |
|------|-------------|
| iskaarBE | Spring Boot Backend (Java 21) |
| iskaarFE | React Frontend (TypeScript, Vite, Phaser 3) |
| **Iskaar-deploy** | Deployment-Konfiguration (dieses Repo) |
