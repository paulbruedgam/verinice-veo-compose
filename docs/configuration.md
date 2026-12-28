---
layout: default
title: Konfiguration
---

# Konfiguration

Alle Einstellungen stehen in der `.env`. Die Vorlage ist `.env.example`. Die `.env` wird nicht ins Git committet.

`scripts/setup-env.sh` erledigt die Routinearbeit:

- legt die `.env` aus der Vorlage an, falls sie fehlt
- erzeugt zufällige Werte für alle Geheimnisse, die noch leer oder `change-me` sind
- setzt `VEO_PUBLIC_URL` aus `VEO_DOMAIN` (`http://localhost:<port>` bei `localhost`, sonst `https://<domain>`)
- übernimmt die Image-Versionen aus `versions.env`
- rendert die Keycloak-Realm-Datei (`scripts/render-realm.sh`)

Das Skript ist idempotent. Bereits gesetzte Werte bleiben erhalten.

## Variablen

### Öffentliche Adresse

| Variable | Bedeutung | Beispiel |
|---|---|---|
| `VEO_DOMAIN` | Host-Name, unter dem der Stack erreichbar ist | `veo.example.org` |
| `VEO_PUBLIC_URL` | Schema und Host, wird von Setup gesetzt | `https://veo.example.org` |
| `VEO_HTTP_PORT` | Lokaler Port (nur `127.0.0.1`) | `8080` |
| `VEO_ACME_EMAIL` | Kontakt für Let's Encrypt (nur Produktion) | `it@example.org` |

### Datenbank und Message-Queue

| Variable | Bedeutung |
|---|---|
| `POSTGRES_USER` / `POSTGRES_PASSWORD` | Datenbank-Benutzer. Wird auch von Keycloak genutzt. |
| `RABBITMQ_USER` / `RABBITMQ_PASSWORD` | Benutzer für RabbitMQ |

### Keycloak

| Variable | Bedeutung |
|---|---|
| `KC_BOOTSTRAP_ADMIN_USERNAME` / `KC_BOOTSTRAP_ADMIN_PASSWORD` | Erster Admin im Realm `master`. Wirkt nur, wenn noch kein Admin existiert. |

### Backend und Dienste (Pflicht)

Diese Werte müssen gesetzt sein, sonst startet der jeweilige Dienst nicht:

| Variable | Dienst | Bedeutung |
|---|---|---|
| `VEO_API_KEYS_UNIT_COUNT` | veo-rest, veo-accounts | API-Key für die Abfrage der Unit-Anzahl (Lizenzprüfung) |
| `VEO_API_KEYS_SYSTEM_MESSAGES` | veo-rest, veo-accounts | API-Key für Systemnachrichten (Lizenzhinweise) |
| `VEO_API_KEYS_DOMAIN_TEMPLATE_UPLOAD` | veo-rest | API-Key für Domain-Vorlagen |
| `VEO_API_KEYS_CREATE_DOMAINS` | veo-rest | API-Key zum Anlegen von Domains |
| `VEO_ETAG_SALT` | veo-rest | Salt für ETags |
| `VEO_FORMS_ETAG_SALT` | veo-forms | Salt für ETags |
| `VEO_FORMS_AUTH_APIKEYS_FORMTEMPLATEBUNDLEUPLOAD` | veo-forms | API-Key für den Upload von Formularvorlagen |
| `VEO_ACCOUNTS_KEYCLOAK_CLIENTS_SERVICE_SECRET` | veo-accounts | Client-Secret des Keycloak-Clients `veo-accounts` |
| `VEO_ACCOUNTS_AUTH_APIKEYS_CLIENTINIT` | veo-accounts | API-Key für `POST /clients` und `POST /initial`. Pflicht. |

Alle API-Keys und Salts erzeugt das Setup-Skript zufällig. Das Client-Secret kommt aus Keycloak, siehe unten.

### Lizenzprüfung und Developer-Mode

| Variable | Dienst | Standard | Bedeutung |
|---|---|---|---|
| `VEO_ACCOUNTS_DEVELOPER_MODE_ENABLED` | veo-accounts | `false` | `true` schaltet die Lizenzprüfung ab. Nur für Tests. |

`veo-accounts` prüft die Lizenz beim Start und danach stündlich:

- **Keine, abgelaufene oder überschrittene Lizenz:** Die Gruppe `veo-write-access` verliert die Rolle `veo-write`. Alle Benutzer können dann nur noch lesen. Ohne Lizenz antwortet `POST /clients` mit `403`.
- **Developer-Mode:** Die Prüfung entfällt, die Rolle wird wieder gesetzt, und die Oberfläche zeigt eine Warnung an.

Nach dem Umschalten:

1. `docker compose up -d veo-accounts` ausführen (in Produktion mit beiden Compose-Dateien).
2. Neu anmelden. Ein altes Token behält die alten Rollen.

Der Weg zurück auf `false` ohne gültige Lizenz macht das System schreibgeschützt.

Ist `veo-rest` beim Start von `veo-accounts` noch nicht bereit, schlägt die erste Prüfung fehl. Die nächste folgt erst nach einer Stunde. `docker compose restart veo-accounts` löst sie sofort aus.

### Spring-Profil `background-tasks`

`compose.yaml` setzt das Profil fest bei `veo-rest`. Ohne das Profil verarbeitet das Backend keine Mandanten-Nachrichten und versendet keine Events. `veo-rest` darf damit nur in einer Instanz laufen.

### Images

| Variable | Bedeutung |
|---|---|
| `REGISTRY` | Registry der Images, Standard laut `.env.example` |
| `VEO_*_VERSION` | Versions-Tags der Images, aus `versions.env` übernommen |

## Client-Secret `veo-accounts`

Die Realm-Vorlage enthält bewusst keine Secrets. Keycloak erzeugt das Secret beim ersten Import neu.

1. In der Keycloak-Admin-Konsole den Realm `verinice-veo` öffnen.
2. **Clients → veo-accounts → Credentials** öffnen.
3. Den Wert **Client secret** kopieren.
4. In der `.env` die Variable `VEO_ACCOUNTS_KEYCLOAK_CLIENTS_SERVICE_SECRET` setzen, ohne Anführungszeichen und Leerzeichen.
5. `veo-accounts` neu starten.

Nach einem Zurücksetzen der Keycloak-Datenbank ändert sich das Secret. Die `.env` muss dann angepasst werden.

## Keycloak-Realm

- Die Vorlage liegt unter `deploy/keycloak/verinice-veo-realm.template.json`.
- `scripts/render-realm.sh` setzt darin `VEO_PUBLIC_URL` ein und schreibt `deploy/keycloak/verinice-veo-realm.json`. Die erzeugte Datei steht in `.gitignore`.
- Keycloak ersetzt `${env.*}`-Platzhalter beim Import nicht. Deshalb läuft die Ersetzung vorher.
- Nach einer Domain-Änderung `scripts/setup-env.sh` erneut ausführen.
- Der Realm wird nur importiert, wenn er in der Datenbank noch nicht existiert.
- Die Vorlage enthält keine Benutzer und keine Mandanten-Gruppen. Mandanten entstehen über die Accounts-API (`POST /clients`), siehe [Betrieb](operations.md#benutzer-und-admins-anlegen). Jeder Benutzer braucht genau eine Gruppe `veo_client:<UUID>`. Der Gruppen-Mapper ist am Client `veo-on-premise` mit `full.path` eingerichtet, sodass der volle Pfad im Token steht.
- Die Themes sind eingebaute Keycloak-Themes. Eigene Themes müssten ins Image.

> **Screenshot-Platzhalter:** Clients → veo-on-premise → Client scopes / Mappers.

## Keycloak-Datenbank

Keycloak nutzt die Datenbank `keycloak` in Postgres. Die Verbindung setzt Compose über `KC_DB`, `KC_DB_URL`, `KC_DB_USERNAME` und `KC_DB_PASSWORD`. Die Zugangsdaten kommen aus `POSTGRES_USER` und `POSTGRES_PASSWORD`.

## Änderungen an der `.env`

Nach einer Änderung braucht der betroffene Dienst einen Neustart:

```bash
docker compose -f compose.yaml -f compose.prod.yaml up -d <dienst>
```

Geänderte Werte wirken erst, wenn Compose den Container neu erstellt. `docker compose ... up -d` erledigt das. Ein reiner `restart` übernimmt die neuen Werte nicht.
