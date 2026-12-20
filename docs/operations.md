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
| `pgdata` | Alle Datenbanken: veo, Keycloak, veo-history, veo-forms |
| `letsencrypt` | Zertifikate und ACME-Konto (nur Produktion) |

Ein Datenbank-Dump ist der sicherste Weg:

```bash
docker compose exec postgres sh -c 'pg_dumpall -U "$POSTGRES_USER"' > backup-$(date +%F).sql
```

Den Dump außerhalb des Servers ablegen und die `.env` getrennt sichern. Die `.env` enthält alle Passwörter und Secrets. Ohne sie passen die wiederhergestellten Dienste nicht zur Datenbank.

Die Wiederherstellung testen, bevor sie gebraucht wird.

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
