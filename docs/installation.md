---
layout: default
title: Installation
---

# Installation

## Voraussetzungen

| Bereich | Anforderung |
|---|---|
| Betriebssystem | Linux mit Docker Engine und Compose v2 (`docker compose version`) |
| Ressourcen | Speicher für alle Dienste zusammen, mindestens mehrere GB RAM |
| Netz (Produktion) | DNS-Eintrag für `VEO_DOMAIN` zeigt auf den Server; Ports 80 und 443 sind erreichbar |
| Zugriff | Lesezugriff auf die GHCR-Images (öffentlich oder mit Login) |

## Lokaler Start (HTTP, ohne Domain)

```bash
git clone <repo-url> <install-dir>
cd <install-dir>
cp .env.example .env
VEO_DOMAIN=localhost ./scripts/setup-env.sh
docker compose pull
docker compose up -d
```

Danach ist die Oberfläche unter `http://localhost:8080` erreichbar. Der Port lässt sich mit `VEO_HTTP_PORT` ändern.

Lokal wird nur `127.0.0.1` gebunden. Von anderen Rechnern im Netz ist der Stack nicht erreichbar.

## Produktion (HTTPS mit Let's Encrypt)

1. **DNS:** Ein A-Eintrag für `<domain>` zeigt auf die öffentliche IP des Servers.
2. **Firewall:** Ports 80 und 443 sind offen. Port 80 wird für die HTTP-01-Challenge von Let's Encrypt gebraucht.
3. **Konfiguration:**

   ```bash
   cp .env.example .env
   VEO_DOMAIN=<domain> ./scripts/setup-env.sh
   ```

   In der `.env` `VEO_ACME_EMAIL` auf eine echte Adresse setzen. Das Setup-Skript warnt, wenn sie fehlt oder ein Beispielwert ist.

4. **Datenbank für Keycloak anlegen** (nur bei bestehendem Datenbank-Volume nötig, siehe unten).
5. **Start:**

   ```bash
   docker compose pull
   docker compose -f compose.yaml -f compose.prod.yaml up -d
   ```

6. **Zertifikat prüfen:** Beim ersten Start holt Traefik das Zertifikat. Das dauert meist wenige Sekunden bis eine Minute. Der Status steht im Log von `traefik`.

### Keycloak-Datenbank auf bestehendem Volume

Das Init-Skript der Postgres-Container legt Datenbanken nur an, wenn das Volume leer ist. Auf einem bestehenden Volume fehlt die Datenbank `keycloak` deshalb. Einmalig anlegen:

```bash
docker compose exec postgres sh -c 'psql -U "$POSTGRES_USER" -d veo -c "CREATE DATABASE keycloak;"'
```

Meldet `psql` `already exists`, ist alles in Ordnung.

## Erster Login

1. Keycloak-Admin-Konsole unter `<VEO_PUBLIC_URL>/auth/admin/` öffnen.
2. Mit dem Benutzer aus `KC_BOOTSTRAP_ADMIN_USERNAME` und dem Passwort aus der `.env` anmelden. Der Bootstrap-Admin wird nur angelegt, wenn in der Datenbank noch kein Admin existiert. Siehe [Betrieb](operations.md#admin-zugang).
3. Mandant und Erstadmin über die Accounts-API anlegen, weitere Nutzer danach. Ablauf in [Betrieb](operations.md#benutzer-und-admins-anlegen). Jeder Benutzer braucht genau eine Gruppe `veo_client:<UUID>`, sonst lehnt veo-rest die Anmeldung ab (siehe [Fehlerbehebung](troubleshooting.md#expected-1-client-for-the-account-got-0-veo-rest)).

   > **Screenshot-Platzhalter:** Benutzer → Groups → Join Group.
4. Das Client-Secret des Clients `veo-accounts` aus Keycloak in die `.env` übernehmen, danach `veo-accounts` neu starten. Details in [Konfiguration](configuration.md#client-secret-veo-accounts).

## Update auf eine neue Version

Siehe [Betrieb: Updates](operations.md#updates).
