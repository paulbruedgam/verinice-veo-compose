---
layout: default
title: Betrieb
---

# Betrieb

## Status prüfen

```bash
docker compose -f compose.yaml -f compose.prod.yaml ps
docker compose -f compose.yaml -f compose.prod.yaml logs --tail=100 <dienst>
docker compose -f compose.yaml -f compose.prod.yaml logs -f <dienst>
```

Alle Dienste sollten `running` sein, die mit Healthcheck `healthy`. Ein Dienst im Zustand `restarting` startet immer wieder neu, das Log zeigt dann die Ursache.

## Updates

1. Aktuellen Stand sichern (siehe [Backups](#backups)).
2. Neue Version des Repos holen:

   ```bash
   git pull --ff-only
   ```

3. `.env` prüfen. Neue Pflicht-Variablen kommen mit den Release-Notes. Danach `./scripts/setup-env.sh` ausführen.
4. Images holen und Dienste neu starten:

   ```bash
   docker compose -f compose.yaml -f compose.prod.yaml pull
   docker compose -f compose.yaml -f compose.prod.yaml up -d
   ```

5. Logs und Status prüfen.

Die Image-Tags sind in `versions.env` festgelegt. Ein Update ist also immer eine bewusste Änderung im Repo.

## Backups

Wichtige Daten liegen in Volumes:

| Volume | Inhalt |
|---|---|
| `pgdata16` | Alle Datenbanken: veo, Keycloak, veo-history, veo-forms |
| `letsencrypt` | Zertifikate und ACME-Konto (nur Produktion) |

Ein Datenbank-Dump ist der sicherste Weg:

```bash
docker compose exec postgres sh -c 'pg_dumpall -U "$POSTGRES_USER"' > backup-$(date +%F).sql
```

Den Dump außerhalb des Servers ablegen und die `.env` getrennt sichern. Die `.env` enthält alle Passwörter und Secrets. Ohne sie passen die wiederhergestellten Dienste nicht zur Datenbank.

Die Wiederherstellung testen, bevor sie gebraucht wird.

## Umzug von PostgreSQL 18 auf 16

Nur nötig, wenn die Installation bisher mit PostgreSQL 18 lief. Das Datenverzeichnis von 18 läuft nicht unter 16, die Daten ziehen deshalb per Dump um. Während des Umzugs ist die Anwendung nicht erreichbar.

> **Reihenfolge beachten:** Die Schritte 1 bis 3 laufen vor dem `git pull`. Startet der neue Stand ohne Umzug, legen die Dienste eine leere Datenbank an. Die alten Daten bleiben dabei im Volume `pgdata` erhalten.

1. Im Repo-Verzeichnis die Compose-Dateien festlegen. Lokal ohne Produktions-Overlay nur `compose.yaml` angeben:

   ```bash
   export COMPOSE_FILE=compose.yaml:compose.prod.yaml
   ```

2. Alle Dienste stoppen und nur die Datenbank starten:

   ```bash
   docker compose stop
   docker compose up -d --wait postgres
   docker compose exec -T postgres postgres --version   # muss 18.x zeigen
   ```

3. Jede Datenbank einzeln sichern. Der Ordner enthält danach alle Daten und gehört nicht ins Git:

   ```bash
   mkdir -m 700 ../veo-umzug
   for db in veo veo-history veo-forms keycloak; do
     docker compose exec -T postgres sh -c 'pg_dump -U "$POSTGRES_USER" --no-owner --no-privileges -d "$1"' _ "$db" \
       > "../veo-umzug/$db.sql" || echo "FEHLER: $db"
   done
   tail -n 5 ../veo-umzug/*.sql   # jede Datei muss "PostgreSQL database dump complete" enthalten
   ```

   Bei einem Fehler hier abbrechen. Eine Kopie der Dumps außerhalb des Servers ablegen.

4. Neuen Stand holen und nur PostgreSQL 16 starten:

   ```bash
   docker compose down
   git pull --ff-only
   docker compose up -d --wait postgres
   docker compose exec -T postgres postgres --version   # muss 16.x zeigen
   docker compose exec -T postgres sh -c 'psql -U "$POSTGRES_USER" -d veo -l'   # veo, veo-history, veo-forms, keycloak
   ```

5. Daten einspielen. `transaction_timeout` kennt PostgreSQL 16 nicht, die Zeile wird deshalb entfernt:

   ```bash
   for db in veo veo-history veo-forms keycloak; do
     sed '/^SET transaction_timeout/d' "../veo-umzug/$db.sql" |
       docker compose exec -T postgres sh -c 'psql -q -v ON_ERROR_STOP=1 --single-transaction -U "$POSTGRES_USER" -d "$1"' _ "$db" \
       > /dev/null && echo "OK: $db" || echo "FEHLER: $db"
   done
   ```

6. Erst wenn alle vier Datenbanken `OK` melden, die übrigen Dienste starten:

   ```bash
   docker compose up -d
   ```

7. Anmeldung, Mandanten und einige Objekte prüfen.

**Zurück auf 18:** `docker compose down`, den vorherigen Commit auschecken und `docker compose up -d` ausführen. Das alte Volume `pgdata` ist unverändert. Änderungen seit dem Umzug fehlen dort.

**Aufräumen:** Das alte Volume und die Dumps erst löschen, wenn der Betrieb stabil läuft und ein neues Backup existiert.

## Admin-Zugang

Der Bootstrap-Admin aus `KC_BOOTSTRAP_ADMIN_USERNAME` wird nur angelegt, wenn die Datenbank noch keinen Admin enthält. Wenn der Zugang verloren geht:

1. Im Realm `master` mit einem anderen Admin anmelden und den Benutzer prüfen.
2. Wenn kein Admin mehr funktioniert, lässt sich ein Notfall-Admin im Container anlegen. Das Passwort wird lokal eingegeben und nicht in den Chat oder ins Log geschrieben:

   ```bash
   read -rs -p "Passwort: " KC_TMP_PASS; echo
   docker compose -f compose.yaml -f compose.prod.yaml exec \
     -e KC_TMP_USER=notfall -e KC_TMP_PASS="$KC_TMP_PASS" keycloak \
     /opt/keycloak/bin/kc.sh bootstrap-admin user --username:env KC_TMP_USER --password:env KC_TMP_PASS
   unset KC_TMP_PASS
   ```

3. Mit dem Notfall-Admin anmelden und die Rolle `admin` im Realm `master` für den dauerhaften Admin vergeben. Erst danach den Notfall-Admin löschen.

Die Datenbank für Keycloak zurückzusetzen ist die letzte Option. Dabei gehen alle Keycloak-Benutzer und Clients verloren. Vorher die Konfiguration sichern.

## Benutzer und Admins anlegen

Benutzer legen wir über die Accounts-API an. Die Keycloak-Admin-Konsole ist nur der Notfallweg, siehe unten. Der manuelle Weg umgeht Nutzerlimit und Gruppenlogik und hat schon zu Fehlern geführt.

Alle Aufrufe gehen über die öffentliche Adresse, Traefik entfernt den Präfix `/api/accounts`:

```
https://<domain>/api/accounts/...
```

> **Screenshot-Platzhalter:** Übersicht der Rollen im Realm `verinice-veo` (Groups → veo-userclass).

### Begriffe

| Begriff | Bedeutung |
|---|---|
| Mandant (Client) | Ein Mandant hat eine Gruppe `veo_client:<UUID>`, Nutzerlimit `maxUsers` und Einheitenlimit `maxUnits`. |
| Erstadmin | Der erste Nutzer eines Mandanten. Er erhält `veo-write-access` und `veo-accountmanagers`. |
| Kontoverwalter | Mitglied von `veo-userclass/veo-accountmanagers`. Darf Nutzer anlegen, ändern und löschen. |
| Mandanten-Admin | Oberbegriff für Erstadmin und Kontoverwalter. |
| Lizenz-Admin | Mitglied von `veo-userclass/veo-admin`. Darf den Lizenzschlüssel setzen (`license-key:set`). Die API vergibt diese Gruppe nicht. |

### 1. Mandant anlegen

Der Aufruf braucht den Initial-Schlüssel aus der `.env` (`VEO_ACCOUNTS_AUTH_APIKEYS_CLIENTINIT`) im Header `X-API-KEY`.

```bash
curl -sS -X POST "https://<domain>/api/accounts/clients" \
  -H "X-API-KEY: <init-key>" \
  -H "Content-Type: application/json" \
  -d '{
    "name": "<mandant-name>",
    "maxUsers": 10,
    "maxUnits": 1000,
    "domainProducts": {
      "<domain-name>": ["<profil-name>"]
    }
  }'
```

Voraussetzungen:

- Eine gültige Lizenz ist hinterlegt, oder der [Developer-Mode](configuration.md#lizenzprüfung-und-developer-mode) ist für Tests aktiv. Sonst kommt `403`.
- Die Domain-Vorlage ist vorher in `veo-rest` importiert. Fehlt sie, entsteht der Mandant ohne diese Domain, und im Log steht nur `Default domain template … not found`. Nach dem Import die Domain mit `PUT /clients/<client-uuid>` und demselben Body nachziehen.

Die Antwort enthält die UUID des Mandanten. Sie wird für alle weiteren Schritte gebraucht.

### 2. Erstadmin anlegen

Nur möglich, solange der Mandant noch keinen Nutzer hat. Sonst kommt `409 Conflict`.

```bash
curl -sS -X POST "https://<domain>/api/accounts/initial" \
  -H "X-API-KEY: <init-key>" \
  -H "Content-Type: application/json" \
  -d '{
    "clientId": "<client-uuid>",
    "username": "<benutzername>",
    "emailAddress": "<adresse@example.org>",
    "firstName": "<vorname>",
    "lastName": "<nachname>",
    "language": "de"
  }'
```

Der Erstadmin bekommt eine Einladung per E-Mail, sofern das Mailing aktiviert ist. Er setzt dort sein Passwort.

> **Screenshot-Platzhalter:** E-Mail mit Einladung zum Setzen des Passworts.

### 3. Weitere Nutzer anlegen

Der Aufruf braucht ein Access-Token eines Kontoverwalters. Ohne `account:create` kommt `403 Forbidden`.

```bash
curl -sS -X POST "https://<domain>/api/accounts/" \
  -H "Authorization: Bearer <token>" \
  -H "Content-Type: application/json" \
  -d '{
    "username": "<benutzername>",
    "emailAddress": "<adresse@example.org>",
    "firstName": "<vorname>",
    "lastName": "<nachname>",
    "language": "de",
    "groups": ["veo-write-access"],
    "accessGroups": [],
    "enabled": true
  }'
```

- `groups: ["veo-write-access"]` gibt Schreibrechte. Ohne diese Gruppe ist der Nutzer lesend.
- Die API vergibt nur `veo-write-access`. Kontoverwalter und Lizenz-Admins müssen manuell zugeordnet werden (Abschnitt 4).
- `enabled: false` legt den Nutzer deaktiviert an. Das Limit zählt nur aktive Nutzer.

### 4. Admins manuell zuordnen (Keycloak-Admin-Konsole)

Gruppen für Kontoverwalter und Lizenz-Admins vergibt die API nicht. Das passiert in der Admin-Konsole im Realm `verinice-veo`:

1. **Users** → den Benutzer öffnen → **Groups** → **Join Group**.
2. Gewünschte Gruppe wählen:
   - `veo-userclass/veo-accountmanagers` für Kontoverwalter
   - `veo-userclass/veo-admin` für Lizenz-Admins (nur nach bewusster Entscheidung, siehe Sicherheit)
3. Zusätzlich muss der Benutzer genau eine Mandanten-Gruppe `veo_client:<UUID>` haben. Die Gruppe legt Schritt 1 automatisch an, samt Attributen `maxUsers` und `maxUnits`. Den Nutzer dieser Gruppe zuordnen, die Gruppe nicht umbenennen.
4. Danach neu anmelden. Ein altes Token behält die alten Gruppen.

> **Screenshot-Platzhalter:** Users → Groups → Join Group mit der Gruppe `veo-accountmanagers`.

### Notfallweg: Benutzer manuell anlegen

Nur, wenn die API nicht erreichbar ist. Checkliste:

- [ ] Benutzer in Keycloak anlegen (Realm `verinice-veo`)
- [ ] Genau eine Gruppe `veo_client:<UUID>` zuordnen
- [ ] Gruppe `veo-userclass/veo-user` zuordnen (wird als Default-Gruppe ohnehin vergeben, prüfen)
- [ ] Bei Schreibrechten `veo-userclass/veo-write-access` zuordnen
- [ ] Nutzerlimit des Mandanten prüfen (Attribut `maxUsers` der Mandanten-Gruppe)
- [ ] Anmeldung testen

### Sicherheit

- **Initial-Schlüssel:** `VEO_ACCOUNTS_AUTH_APIKEYS_CLIENTINIT` ist ein Geheimnis. Er schützt `POST /clients` und `POST /initial`. Nach dem Anlegen der Mandanten ändern und `veo-accounts` neu erstellen. Der Default `3` aus dem Quellcode darf nie gelten.
- **Lizenz-Admins:** Die Gruppe `veo-admin` darf Lizenzschlüssel setzen. Vergeben Sie sie nur an Betreiber.
- **Mandantenlimit:** `maxUsers` begrenzt aktive Nutzer. Wer es erhöht, muss es wissen.

## Realm-Änderungen

Änderungen an Clients oder Rollen in der Admin-Konsole bleiben in der Datenbank. Die Vorlage im Repo wird beim Start nur importiert, wenn der Realm noch fehlt. Änderungen an der Vorlage wirken daher nicht auf einen bestehenden Realm.

## Herunterfahren

```bash
docker compose -f compose.yaml -f compose.prod.yaml down
```

Ohne `-v`. Mit `-v` werden die Volumes gelöscht, also alle Datenbanken und Zertifikate.

## Logs und Rotation

Alle Dienste schreiben Logs als JSON-Datei mit Rotation: 10 MB pro Datei, maximal 3 Dateien. Die Logs erreichen so keine unbegrenzte Größe.

## Ressourcen

Jeder Dienst hat ein Speicherlimit (`mem_limit`). Der Dienst wird vom Kernel beendet, wenn er es überschreitet. Im Log steht dann `OOMKilled` oder ein Exit-Code 137. Die Limits stehen in `compose.yaml` und lassen sich dort anpassen.
