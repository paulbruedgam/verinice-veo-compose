# verinice-veo-compose

Docker-Compose-Stack für **verinice.veo**, die browserbasierte Anwendung für Informationssicherheit und
Datenschutz. Das Repository bündelt die Dienste als Git-Submodule, baut daraus Container-Images und
startet den Verbund mit einer Compose-Datei.

Es gibt kein offizielles Compose-Setup von SerNet. Dieses Repository ist ein inoffizieller Ansatz und
steht in keiner Verbindung zur SerNet GmbH (siehe [Marken](#marken)).

## Inhalt

- `services/` – Upstream-Repositories als Git-Submodule, auf gepinnte Versionen festgelegt
- `compose.yaml` – Stack mit allen Diensten, Traefik als Einstiegspunkt (lokal per HTTP)
- `compose.prod.yaml` – Overlay für den Betrieb: HTTPS mit Let's Encrypt (HTTP-01) und Security-Header
- `deploy/traefik/dynamic.yml` – Traefik-Middlewares (Security-Header, Rate-Limit für Keycloak)
- `deploy/config/` – Konfigurations-Overrides je Dienst (werden als `application.properties` eingebunden)
- `deploy/keycloak/` – Realm-Vorlage `verinice-veo` (ohne Schlüssel und Secrets, Keycloak erzeugt sie beim Import)
- `deploy/db/init/` – Anlage der zusätzlichen Datenbanken für History und Forms
- `deploy/docker/` – Dockerfiles für Backend und Reporting (Distroless) sowie die OS-Patch-Schicht für Web
- `scripts/setup-env.sh` – erzeugt die `.env` mit zufälligen Secrets
- `versions.env` – zentrale Versionspins für Images und CI
- `.github/workflows/` – Image-Build, Sicherheitsprüfung und Wochen-Scan

## Dienste, Routen und Ports

Alle Dienste laufen hinter Traefik. Nur Traefik ist vom Host erreichbar.
Alle Pfade liegen auf dem Host `VEO_DOMAIN`.

| Pfad | Dienst | Hinweis |
|---|---|---|
| `/` | veo-web | Browser-Oberfläche |
| `/api` | veo-rest | Backend-API (Kern) |
| `/api/forms` | veo-forms | Formularvorlagen |
| `/api/history` | veo-history | Änderungshistorie |
| `/api/reporting` | veo-reporting | Berichte |
| `/api/accounts` | veo-accounts | Benutzerverwaltung |
| `/auth` | keycloak | Anmeldung und Autorisierung (OIDC) |

Der Präfix (`/api/...`) wird vor der Weiterleitung entfernt. Die Dienste sehen also dieselben Pfade wie vorher.

| Port (Host) | Dienst | Hinweis |
|---|---|---|
| `127.0.0.1:8080` | traefik | nur lokal, `VEO_HTTP_PORT` ändert den Port |
| `80`, `443` | traefik | nur mit `compose.prod.yaml` |
| postgres, rabbitmq, keycloak | – | intern, nicht veröffentlicht |

Netze: `edge` (Traefik und die HTTP-Dienste), `backend` (Datenbank, Queue, interne Dienste, keine Internetverbindung),
`proxy` (nur Traefik und der Socket-Proxy). Alle Dienste laufen mit `no-new-privileges`, Speicherlimits und
Root-Dateisystem nur lesbar, wo es geht. RabbitMQ läuft ohne Management-Oberfläche.

Die Dienste sprechen über RabbitMQ miteinander. Das Routing-Präfix ist `veo.message.`
und muss bei allen Diensten gleich sein.

## Voraussetzungen

- Docker Engine mit Compose v2 (`docker compose version`)
- Git
- Ca. 4 GB RAM für den vollständigen Stack (Richtwert)
- Für lokale Builds (optional): Submodule und JDK 25

## Schnellstart

```bash
git clone https://github.com/paulbruedgam/verinice-veo-compose.git
cd verinice-veo-compose

# .env mit zufälligen Secrets erzeugen
./scripts/setup-env.sh

# Fertige Images aus GHCR laden (die Versionen stehen in versions.env) und Stack starten
docker compose pull
docker compose up -d
```

Die Submodule sind für den Schnellstart nicht nötig. Die Images werden im CI gebaut und nach GHCR gepusht.
Falls die GHCR-Pakete nicht öffentlich sind: `docker login ghcr.io` vor `docker compose pull`.

Die `.env` enthält `VEO_DOMAIN` und `VEO_PUBLIC_URL`. Für lokale Tests ist `VEO_DOMAIN=localhost` gesetzt,
dann läuft der Stack unter `http://localhost:8080`:

```bash
VEO_DOMAIN=localhost ./scripts/setup-env.sh
```

### Produktivbetrieb (HTTPS)

```bash
VEO_DOMAIN=veo.example.de ./scripts/setup-env.sh   # VEO_ACME_EMAIL in der .env setzen
docker compose -f compose.yaml -f compose.prod.yaml up -d
```

Voraussetzungen: DNS-Eintrag für `VEO_DOMAIN` zeigt auf den Server, Ports 80 und 443 sind erreichbar.
Let's Encrypt prüft über HTTP-01 auf Port 80.

Danach:

1. Keycloak öffnen: `$VEO_PUBLIC_URL/auth/admin` (Benutzer und Passwort aus der `.env`).
2. Das Realm `verinice-veo` ist beim ersten Start automatisch importiert.
3. Einen Benutzer im Realm anlegen.
4. Das Secret des Clients `veo-accounts` unter *Clients → veo-accounts → Credentials* auslesen und als
   `VEO_ACCOUNTS_KEYCLOAK_CLIENTS_SERVICE_SECRET` in die `.env` eintragen. Danach
   `docker compose up -d veo-accounts` ausführen.
5. Web-Oberfläche öffnen: `$VEO_PUBLIC_URL`

Die Anwendung ist für lokale Tests gedacht. Für den Serverbetrieb siehe [Produktivbetrieb](#produktivbetrieb).

## Konfiguration

**Secrets und Versionen** stehen in der `.env`. Vorlage ist `.env.example`. `scripts/setup-env.sh` füllt sie
aus. Die `.env` ist per `.gitignore` vom Commit ausgeschlossen.

**Dienstkonfiguration** liegt in `deploy/config/*.properties`. Diese Dateien werden in den Container nach
`/app/config/application.properties` eingebunden. Enthalten sind Datenbank-URLs, Issuer und JWK-Adressen,
Routing-Präfixe und CORS-Ursprünge. Passwörter kommen nie aus diesen Dateien, sondern aus der `.env`.

**Realm:** Die Vorlage `deploy/keycloak/verinice-veo-realm.template.json` enthält Clients, Rollen und Gruppen. Schlüssel und
Client-Secrets sind entfernt. `scripts/render-realm.sh` setzt `VEO_PUBLIC_URL` ein und erzeugt
`deploy/keycloak/verinice-veo-realm.json` (nicht im Git). `scripts/setup-env.sh` ruft das Skript auf. Nach einer
Änderung der Domain also `scripts/setup-env.sh` erneut ausführen.

**Keycloak-Datenbank:** Keycloak nutzt die Datenbank `keycloak` in Postgres. Das Init-Skript legt sie nur bei einem
leeren Volume an. Auf einem bestehenden Server einmalig anlegen:

```bash
docker compose exec postgres psql -U "$POSTGRES_USER" -d veo -c 'CREATE DATABASE keycloak;'
```

## Versionen und Pins

- Anwendungen: Tags in `versions.env` und Submodule auf denselben Tag.
- Infrastruktur: `postgres:16.16`, `rabbitmq:4.4.2` (ohne Management-Plugin), `quay.io/keycloak/keycloak:26.8.3`.
- **PostgreSQL 16:** Entspricht der Version, mit der SerNet testet. Die Daten liegen im Volume `pgdata16`. Wer vorher PostgreSQL 18 genutzt hat, muss die Daten umziehen, siehe [Betrieb](docs/operations.md#umzug-von-postgresql-18-auf-16).
- Base-Images der eigenen Dockerfiles: `gcr.io/distroless/java25-debian13:nonroot` (Digest gepinnt, identisch zu den Upstream-Images).
- GitHub Actions sind auf Commit-SHAs gepinnt. Dependabot pflegt die Pins (`.github/dependabot.yml`).

## Lokal bauen (optional)

Nur nötig, wenn die Images nicht aus GHCR kommen sollen oder eigene Änderungen getestet werden.

1. `git submodule update --init --recursive`. Die Submodule stehen auf den Tags aus `versions.env`.
2. JARs bauen, wie im Workflow `.github/workflows/build-images.yml`: pro Java-Dienst `./gradlew bootJar -x test`.
   Backend (`:veo-rest:bootJar`) und Reporting liefern ihr JAR als `app.jar`.
3. Images bauen: `docker compose build veo-web` für das Web-Image. Die anderen Images entsprechen den Einträgen
   im Build-Workflow (Dockerfile und Kontext).
4. `docker compose up -d` nutzt dann die lokalen Images, sofern die Tags aus `.env` passen.

## Versionen aktualisieren

1. `versions.env` auf die gewünschten Tags setzen.
2. Submodule auf den Tag umstellen:
   `cd services/<repo> && git fetch --tags && git checkout <tag> && cd ../..`
3. `git add services/<repo> versions.env && git commit`
4. Push auf `main` startet den Image-Build. Danach `scripts/setup-env.sh` ausführen, damit die `.env` die
   neuen Versionen übernimmt.

## CI und Sicherheitsprüfungen

Die Workflows liegen unter `.github/workflows/`:

- **Build images:** Lint der Dockerfiles mit hadolint, dann pro Dienst JAR-Build, Image-Build, Trivy-Scan und
  Push nach GHCR. Ein Scan mit CRITICAL- oder HIGH-Findings mit verfügbarem Fix bricht den Build ab.
  Nur das Web-Image (Ubuntu-/Alpine-basiert) bekommt vor dem Scan ein `apt upgrade`.
- **Weekly image scan:** Montags 03:17 UTC werden die aktuellen Images aus GHCR erneut mit Trivy geprüft.
- **Validate:** `docker compose config` und shellcheck für `scripts/setup-env.sh` laufen vor dem Build.
- **Supply Chain:** Auf `main` werden Images mit Cosign keyless signiert (GitHub-OIDC) und mit einer
  CycloneDX-SBOM attestiert. Der Weekly-Scan prüft Signatur und Attestation. Images, die vor dieser Umstellung
  gebaut wurden, haben keine Signatur. Ein neuer Build auf `main` ersetzt sie.
- **Weitere Prüfungen:** gitleaks (Secret-Scan) und actionlint (Workflow-Lint) laufen bei jedem Build.
- **Tags:** Auf `main` wird nur die Versionsnummer aus `versions.env` gepusht. Auf anderen Branches entstehen
  kurzlebige Tags `branch-<name>` und `sha-<kurz-sha>`. Ein täglicher Job (`cleanup-branch-images.yml`) löscht sie nach 7 Tagen oder sobald der Branch nicht mehr existiert. Release-Tags bleiben erhalten.
- **Cache:** Docker-Layer liegen im GitHub-Actions-Cache (je Image), Gradle-Abhängigkeiten über `setup-java`.
- Doku-Änderungen (`*.md`, LICENSE, NOTICE) lösen keinen Build aus.

Sicherheitsrelevante Entscheidungen:

- `veo-backend` und `veo-reporting` laufen auf Distroless: keine Shell, kein Paketmanager, kein `pebble`.
  Dadurch entfällt der OS-Patch-Schritt für diese beiden Images.
- **Offen:** PDF-Export von `veo-reporting` (openhtmltopdf) braucht Schriften. Distroless hat keine
  Systemschriften. Vor dem Produktivbetrieb PDF-Export auf dem Server testen.
- Das Upstream-Webimage ist auf einen Digest gepinnt und wird unverändert gebaut.

## Produktivbetrieb

Dieser Stack ist für Tests gebaut. Vor einem Betrieb mit echten Daten ist mindestens Folgendes nötig:

- **Umgesetzt mit `compose.prod.yaml`:** HTTPS über Traefik mit Let's Encrypt (HTTP-01), Keycloak mit `start`,
  Security-Header, Rate-Limit für `/auth`, Traefik-Dashboard aus.
- **Domain:** `VEO_DOMAIN` setzen (DNS muss auf den Server zeigen). Alle Adressen werden daraus abgeleitet.
  Die Realm-Vorlage nutzt `${env.VEO_PUBLIC_URL}` für Redirect-URIs und Web-Origins. Das bitte beim ersten
  Start prüfen (Keycloak-Log und Client `veo-on-premise`).
- **Anderer Reverse Proxy:** Möglich. Die Routen stehen in der Tabelle oben, die Präfixe werden vom Proxy entfernt.
  Die Labels in `compose.yaml` müssten dann nach der Konfiguration des Proxys angepasst werden.
- **Backups** für die Volumes `pgdata16`, `letsencrypt` und die Keycloak-Daten.
- **Secrets:** Passwörter in der `.env` rotieren. Die `.env` nie committen.
- **Images öffentlich oder mit Login:** Die GHCR-Pakete müssen auf dem Server ladbar sein.

## Sicherheit melden

Sicherheitslücken in diesem Repository bitte über die private Meldefunktion von GitHub melden (siehe [SECURITY.md](SECURITY.md)).
Sicherheitslücken in verinice.veo selbst gehören an die SerNet GmbH bzw. in die Upstream-Repositories.
Fragen zu diesem Compose-Setup gehören in die Issues dieses Repositories.

## Lizenz

Dieses Repository steht unter der **GNU Affero General Public License v3.0** (siehe [LICENSE](LICENSE)).
Die eingebundenen Anwendungen stehen ebenfalls unter AGPL-3.0. Details und Copyright-Hinweise stehen in [NOTICE](NOTICE).

## Marken

"SerNet" und "verinice" sind eingetragene Marken der SerNet GmbH. Dieses Repository ist kein Produkt
und keine Empfehlung der SerNet GmbH. Die Namen dienen nur der Beschreibung der eingebundenen Software.
