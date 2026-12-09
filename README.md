# Iskaar Deploy

Gemeinsames Deployment-Repository für das Iskaar-Projekt. Enthält die Docker-Compose-Konfiguration für den Full-Stack (PostgreSQL, Spring Boot Backend, Nginx Frontend), die HTTPS-Erweiterung mit Caddy sowie die Release-Prüfung.

## Struktur

```
├── .github/workflows/release.yml    # Release-Pipeline (Prüfung + Build eines Tags)
├── docker-compose.full-stack.yml    # Full-Stack: PostgreSQL + Backend + Frontend
├── docker-compose.https.yml         # Erweiterung: Caddy mit HTTPS (Server-Betrieb)
├── Caddyfile                        # Caddy-Konfiguration
├── nginx.compose.conf               # Nginx-Konfiguration des Frontend-Containers
├── .env.example                     # Vorlage für die .env (PUBLIC_HOST usw.)
├── docs/
│   └── BACKEND-MEMORY.md            # Speicherlimit und JVM-Einstellungen des Backends
├── scripts/
│   ├── check-release.sh             # Prüft, dass alle Repos auf demselben Release-Tag stehen
│   └── test-check-release.sh        # Test für check-release.sh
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
└── Iskaar-deploy/               # Deployment-Repository (dieses Repo)
    ├── docker-compose.full-stack.yml
    ├── docker-compose.https.yml
    └── scripts/
```

> **Wichtig:** Die `docker-compose.full-stack.yml` referenziert die Geschwister-Repos über relative Pfade (`../iskaarBE`, `../iskaarFE/iskaar-frontend`). Die Verzeichnisstruktur darf nicht geändert werden, sonst schlägt der Build fehl.

---

## Docker Compose

Mit Docker Compose lässt sich das komplette Iskaar-Kartenspiel (Frontend + Backend + Datenbank) auf einem Rechner oder Server starten.

### Voraussetzungen

- [Docker Desktop](https://www.docker.com/products/docker-desktop/) (bzw. Docker Engine mit Compose) installiert und gestartet
- Die App-Repos (`iskaarBE`, `iskaarFE`) liegen als Geschwister-Verzeichnisse neben diesem Repo

### Spiel starten

```bash
docker compose -f docker-compose.full-stack.yml up --build
```

Das startet:
- **PostgreSQL** — Datenbank (intern, kein externer Port)
- **Backend** — Spring Boot auf Port 8080 (optional von außen erreichbar, z. B. für Swagger oder Health-Checks)
- **Frontend** — Nginx auf Port 3000; leitet REST (`/games`, `/auth`, `/profile`) und WebSocket (`/ws`) an das Backend weiter (`nginx.compose.conf`)

Das Spiel ist danach unter `http://localhost:3000` erreichbar.

> **Speicher:** Das Backend ist auf 1,5 GiB (1536 MiB) begrenzt und die JVM richtet ihren Heap danach aus (`-XX:MaxRAMPercentage=50`). Das passt zu einem Server mit 2 vCPU und 4 GB RAM. Gemessene Werte und Begründung: [`docs/BACKEND-MEMORY.md`](docs/BACKEND-MEMORY.md).

> **Tipp:** Mit `-d` im Hintergrund starten:
> ```bash
> docker compose -f docker-compose.full-stack.yml up --build -d
> ```

### Spiel stoppen

```bash
# Stoppen (Daten bleiben erhalten)
docker compose -f docker-compose.full-stack.yml down

# Stoppen + Datenbank-Reset
docker compose -f docker-compose.full-stack.yml down -v
```

### Datenbankzugriff

PostgreSQL veröffentlicht keinen Port auf dem Host. Die Datenbank ist nur im Compose-Netzwerk erreichbar. Zugangsdaten laut `docker-compose.full-stack.yml`:

| Eigenschaft | Wert |
|---|---|
| Datenbank | `iskaar` |
| Benutzer | `iskaar` |
| Passwort | `iskaar` |

Wichtige Tabellen: `games` (Spielstände als JSONB-Snapshots), `accounts`, `player_profiles`, `auth_sessions`.

#### Lokal und auf dem Server: psql im Container (ohne Änderung)

Dieser Weg funktioniert auf dem eigenen Rechner und auf dem Server gleich. Auf dem Server vorher per SSH anmelden und ins Verzeichnis `Iskaar-deploy` wechseln. Das Passwort ist auf dem Server derselbe Standardwert, weil die Compose-Datei keine eigenen Zugangsdaten setzt.

```bash
# Interaktive SQL-Shell
docker compose -f docker-compose.full-stack.yml exec postgres psql -U iskaar -d iskaar

# Einzelne Abfrage
docker compose -f docker-compose.full-stack.yml exec postgres psql -U iskaar -d iskaar -c "SELECT count(*) FROM games;"
```

Nützliche psql-Befehle: `\dt` (Tabellen), `\d games` (Spalten), `\q` (beenden).

Ein Backup lässt sich auf demselben Weg erstellen:

```bash
docker compose -f docker-compose.full-stack.yml exec -T postgres pg_dump -U iskaar -d iskaar > iskaar-backup.sql
```

#### Lokal: Zugriff mit einem SQL-Client (DBeaver, IntelliJ, pgAdmin)

Für einen Client auf dem Host muss der Port 5432 veröffentlicht werden. Dafür eine Override-Datei `docker-compose.db.yml` neben der Compose-Datei anlegen (nicht committen) und den Stack damit starten:

```yaml
services:
  postgres:
    ports:
      - "127.0.0.1:5432:5432"
```

```bash
docker compose -f docker-compose.full-stack.yml -f docker-compose.db.yml up -d
```

Verbindung: `localhost:5432`, Datenbank `iskaar`, Benutzer `iskaar`, Passwort `iskaar` (JDBC: `jdbc:postgresql://localhost:5432/iskaar`). Die Bindung an `127.0.0.1` sorgt dafür, dass nur der eigene Rechner zugreifen kann. Ist lokal schon ein PostgreSQL auf 5432 aktiv, stattdessen z. B. `"127.0.0.1:5433:5432"` verwenden.

#### Server: SQL-Client über SSH-Tunnel

Auf dem Server den Port 5432 niemals öffentlich veröffentlichen und die Firewall dafür geschlossen lassen. Das Passwort ist der Standardwert `iskaar`. Für einen SQL-Client auf dem eigenen Rechner die Override-Datei wie oben auf dem Server anlegen, aber mit Bindung an `127.0.0.1` (nur der Server selbst erreicht den Port), und den Stack damit starten:

```bash
# auf dem Server (HTTPS-Betrieb)
docker compose -f docker-compose.full-stack.yml -f docker-compose.https.yml -f docker-compose.db.yml up -d
```

Dann auf dem eigenen Rechner einen SSH-Tunnel öffnen und den Client auf `localhost:5432` richten:

```bash
ssh -N -L 5432:127.0.0.1:5432 <benutzer>@<PUBLIC_HOST>
```

Nach der Arbeit den Stack wieder ohne die Override-Datei starten (`up -d` ohne `-f docker-compose.db.yml`), damit der Port wieder geschlossen ist.

### Troubleshooting

| Problem | Lösung |
|---------|--------|
| Seite nicht erreichbar | Firewall-Regeln prüfen |
| „502 Bad Gateway" | Backend noch nicht gestartet — warten oder Logs prüfen |
| WebSocket schlägt fehl | Port 3000 muss offen sein; `nginx.compose.conf` muss im Frontend-Container unter `/etc/nginx/conf.d/default.conf` eingebunden sein |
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

Im HTTPS-Modus (siehe unten) sind stattdessen nur die Ports 80 und 443 veröffentlicht.

---

## HTTPS für den Server (Testbetrieb)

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

---

## Nur Releases deployen (ISKAAR-0111)

Auf einen Server kommt nur ein Release, niemals `develop` oder ein Feature-Branch. Backend, Frontend und Deployment tragen dieselbe Version und sind jeweils mit dem Tag `vX.Y.Z` markiert. Vor jedem Start prüft `scripts/check-release.sh`, dass alle drei Repositories genau auf demselben Release-Tag stehen und dass POM-`<revision>` und `package.json` diese Version tragen.

```bash
cd /opt/iskaar
for r in iskaarBE iskaarFE Iskaar-deploy; do git -C $r fetch --tags; git -C $r checkout vX.Y.Z; done
cd Iskaar-deploy
./scripts/check-release.sh && docker compose -f docker-compose.full-stack.yml -f docker-compose.https.yml up --build -d
```

Das Skript bricht mit `NOT A RELEASE` ab, wenn ein Repository auf einem Branch oder einem anderen Tag steht oder die Versionen nicht zusammenpassen. Prüfen ohne Server: `scripts/test-check-release.sh`.

## Release-Pipeline (ISKAAR-0114)

Der Workflow `.github/workflows/release.yml` (GitHub Actions) prüft und baut ein Release. Er startet, wenn im Deploy-Repository ein Tag `vX.Y.Z` gepusht wird (der Tag liegt auf `main`). Er veröffentlicht und deployt nichts und pusht nichts; das Deployment bleibt manuell (siehe oben).

1. Backend und Frontend werden mit demselben Tag ausgecheckt.
2. Die getaggten Commits müssen auf den Release-Branches liegen: Deploy `main`, Backend `main`, Frontend `master`.
3. `scripts/check-release.sh`: gleicher Tag überall, POM und `package.json` tragen diese Version.
4. Backend: `./mvnw clean install`. Frontend: `tsc`, `vitest` und `npm run build`.
5. Die Docker-Images des Compose-Stacks werden gebaut (nicht gepusht).

Einmalig einzurichten: im Deploy-Repository das Secret `RELEASE_READ_TOKEN` anlegen (Settings, Secrets and variables, Actions). Es ist ein Fine-grained Token mit Lesezugriff auf *Contents* von `iskaar-be` und `Iskaar-fe`.

---

## Zusammengehörige Repos

| Repo | Beschreibung |
|------|-------------|
| iskaarBE | Spring Boot Backend (Java 21) |
| iskaarFE | React Frontend (TypeScript, Vite, Phaser 3) |
| **Iskaar-deploy** | Deployment-Konfiguration (dieses Repo) |
