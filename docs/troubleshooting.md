---
layout: default
title: Fehlerbehebung
---

# Fehlerbehebung

Vorgehen bei jedem Problem:

1. Status prüfen: `docker compose ps`. Welche Dienste laufen nicht?
2. Log des betroffenen Dienstes lesen: `docker compose logs --tail=200 <dienst>`.
3. Den ersten Fehler im Log suchen. Spätere Fehler sind oft Folgefehler.
4. Den passenden Abschnitt unten nachschlagen.

## Dienst startet nicht oder startet ständig neu

### `Could not resolve placeholder 'veo.…'` (veo-rest, veo-forms)

**Ursache:** Eine Pflicht-Variable fehlt in der `.env` oder ist nicht an den Container übergeben.

**Lösung:**

1. Name der Property aus der Fehlermeldung ablesen.
2. Sicherstellen, dass die Variable in `compose.yaml` steht und in `.env.example` dokumentiert ist.
3. `./scripts/setup-env.sh` ausführen. Es erzeugt fehlende Secrets.
4. `docker compose ... up -d <dienst>`.

Die Fehlermeldung nennt nur den ersten fehlenden Wert. Es können weitere folgen. Das Log dann nach jedem Schritt prüfen.

### `SpringDocConfigProperties` fehlt (veo-rest)

**Ursache:** Die SpringDoc-Autokonfiguration wurde abgeschaltet, etwa über `SPRINGDOC_API_DOCS_ENABLED=false`. Das Backend braucht die Konfigurationsklasse aber für andere Teile.

**Lösung:** Die Variable entfernen. Die Dokumentation wird besser am Proxy abgesichert, nicht über die Spring-Konfiguration.

### `Could not find network named "edge"` im Traefik-Log

**Ursache:** Compose hängt an den Netznamen den Projektnamen an, also `veo_edge`. Traefik sucht aber `edge`.

**Lösung:** Im aktuellen Stand heißt das Netz `veo-edge` und das Traefik-Flag `--providers.docker.network=veo-edge`. Ältere Stände anpassen.

## Keycloak

### `Failed to find LOGIN theme veo-on-prem, using built-in themes`

**Ursache:** Die Realm-Vorlage verweist auf ein Theme, das es im Image nicht gibt. Keycloak fällt auf die eingebauten Themes zurück. Der Login funktioniert trotzdem, der Eintrag bleibt aber im Log.

**Lösung:** Die Vorlage nutzt jetzt die eingebauten Themes (Login `keycloak`, Account `keycloak.v3`, E-Mail `keycloak`). Auf einer bestehenden Installation, deren Realm schon importiert ist, ändert die Vorlage nichts. Dort in der Admin-Konsole umstellen:

1. **Realm settings → Themes**: Login theme `keycloak`, Account theme `keycloak.v3`, Email theme `keycloak`, speichern.
2. **Clients → veo-on-premise → Advanced**: Login theme auf den Standard setzen, falls dort noch `veo-on-prem` steht.

> **Screenshot-Platzhalter:** Realm settings → Themes in der Admin-Konsole.

### `hostname is not configured`

**Ursache:** Im Produktionsmodus (`start`) fehlt der Hostname. Die alte Option `KC_HOSTNAME_URL` reicht nicht.

**Lösung:** `KC_HOSTNAME` mit `VEO_PUBLIC_URL` und `/auth` setzen. Die Option `KC_HOSTNAME_PATH` ist veraltet.

### `Password denylist … not found`

**Ursache:** Die Passwort-Policy im Realm verweist auf eine Datei, die im Image fehlt.

**Lösung:** Die Klausel `passwordBlacklist(...)` aus der Realm-Vorlage entfernen.

### `Invalid client … A web origin is not a valid URI`

**Ursache:** Die Realm-Vorlage enthält `${env.VEO_PUBLIC_URL}` unersetzt. Keycloak ersetzt diese Platzhalter beim Import nicht.

**Lösung:** `scripts/render-realm.sh` ausführen, bzw. `scripts/setup-env.sh`. Dann prüfen, dass `deploy/keycloak/verinice-veo-realm.json` die echte Adresse enthält.

### `Feature … should not be disabled using a versioned key`

**Ursache:** Die Option `KC_FEATURES_DISABLED` akzeptiert für `twitter-broker` keine Versionsnummer.

**Lösung:** Ohne Suffix angeben, also `identity-brokering-api,twitter-broker`.

### `URLDecoder: Illegal hex characters in escape (%)` oder `invalid_client_credentials`

**Ursache:** Das Client-Secret des Clients `veo-accounts` in der `.env` stimmt nicht mit Keycloak überein. Nach dem Zurücksetzen der Keycloak-Datenbank wird das Secret neu erzeugt.

**Lösung:** Das aktuelle Secret in Keycloak unter **Clients → veo-accounts → Credentials** kopieren, in die `.env` eintragen und `veo-accounts` neu starten. Details in [Konfiguration](configuration.md#client-secret-veo-accounts).

### `Expected 1 client for the account. Got 0.` (veo-rest)

**Ursache:** veo-rest liest die Mandanten-ID aus den Gruppen im Token. Der Benutzer muss genau einer Gruppe `/veo_client:<UUID>` angehören.

- `Got 0`: der Benutzer ist in keiner `veo_client`-Gruppe, oder der Aufruf kommt von einem Service-Account (z. B. `veo-accounts`) ohne Benutzergruppen.
- `Got 2`: der Benutzer ist in zwei Gruppen.

**Lösung:** In der Admin-Konsole unter **Users → <Benutzer> → Groups** genau eine `veo_client:`-Gruppe zuordnen (**Join Group**) bzw. überzählige entfernen (**Leave**). Danach neu anmelden, da ein altes Token die alten Gruppen behält.

> **Screenshot-Platzhalter:** Benutzer → Groups mit einer `veo_client:`-Gruppe.

### Admin-Anmeldung mit dem Benutzer aus der `.env` schlägt fehl

**Ursache:** Der Bootstrap-Admin wird nur bei einer leeren Datenbank angelegt. Existiert schon ein Admin, bleibt der alte gültig.

**Lösung:** Mit dem vorhandenen Admin anmelden oder einen Notfall-Admin anlegen, siehe [Betrieb: Admin-Zugang](operations.md#admin-zugang).

### `Deprecated feature` oder `shouldAttachRoute`-Warnungen

Diese Warnungen blockieren den Betrieb nicht. Sie lassen sich über die Option `KC_SPI_STICKY_SESSION_ENCODER_INFINISPAN_SHOULD_ATTACH_ROUTE=false` und die Feature-Liste beheben.

## Erreichbarkeit im Browser

### 502 Bad Gateway

**Ursache:** Traefik findet die Route, der Zieldienst antwortet aber nicht. Das kann sein:

- der Dienst ist abgestürzt oder startet gerade neu
- der Port im Traefik-Label passt nicht zu dem Port, auf dem der Container lauscht

**Beispiel aus der Praxis (`/` → veo-web):** Der nginx im Image lauscht auf Port 5000, das Label stand auf 80. Traefik fand die Route, aber niemand antwortete. Ergebnis: 502. Der Port steht in der Konfiguration des Containers:

```bash
docker compose -f compose.yaml -f compose.prod.yaml exec veo-web grep -n listen /etc/nginx/conf.d/custom.conf
```

Stimmt der Port nicht mit dem Label `traefik.http.services.<dienst>.loadbalancer.server.port` überein, das Label in `compose.yaml` anpassen und den Dienst neu erstellen:

```bash
docker compose -f compose.yaml -f compose.prod.yaml up -d veo-web
```

> **Screenshot-Platzhalter:** Traefik-Dashboard oder `docker compose ps` mit dem Dienst im Status `running`.

**Prüfung:**

```bash
docker compose ps
curl -sk -o /dev/null -w "%{http_code}\n" --resolve "<domain>:443:127.0.0.1" "https://<domain>/"
```

Danach den Dienst prüfen, dessen Route betroffen ist. Für `/` ist das `veo-web`, für `/api` `veo-rest`.

### 404 Not Found

**Ursache:** Der Host-Name stimmt nicht mit `VEO_DOMAIN` überein, oder der Pfad hat keine Route.

**Prüfung:** Die Routen-Tabelle in [Architektur](architecture.md#routen) gegen die aufgerufene URL prüfen.

### Let's Encrypt stellt kein Zertifikat aus

**Ursache:** Port 80 ist von außen nicht erreichbar, der DNS-Eintrag zeigt nicht auf den Server, oder die Anfrage ist durch ein Rate-Limit gesperrt.

**Prüfung:**

```bash
docker compose -f compose.yaml -f compose.prod.yaml logs traefik | grep -i acme
```

- DNS: `dig +short <domain>` muss die öffentliche IP des Servers liefern.
- Erreichbarkeit: `curl -I http://<domain>/.well-known/acme-challenge/test` von außen.
- Bei Rate-Limits zum Testen die Staging-CA von Let's Encrypt über `--certificatesresolvers.le.acme.caserver` setzen, bis die Konfiguration stimmt. Danach die Produktions-CA wieder verwenden.

### Redirect-Schleife (`ERR_TOO_MANY_REDIRECTS`)

**Ursache:** Die Umleitung von HTTP auf HTTPS läuft vor einem weiteren Proxy im Kreis. Typisch ist Cloudflare im Modus **Flexible**: Cloudflare spricht mit dem Server über HTTP, Traefik leitet auf HTTPS um, Cloudflare schickt es erneut über HTTP.

**Lösung:** Im Cloudflare-Dashboard unter **SSL/TLS** den Modus **Full (strict)** wählen, sobald am Server ein gültiges Zertifikat liegt.

### Fehlercodes von Cloudflare

| Code | Bedeutung | Typische Ursache |
|---|---|---|
| 521 | Ursprung antwortet nicht | Traefik läuft nicht, Ports 443 oder 80 gesperrt |
| 522 | Zeitüberschreitung | Firewall oder falsches Routing |
| 525 | TLS-Handshake mit dem Ursprung scheitert | Zertifikat fehlt oder ist ungültig |
| 526 | Ungültiges Zertifikat am Ursprung | Modus Full (strict) mit selbstsigniertem oder abgelaufenem Zertifikat |

### Zugriff nur über `localhost` oder den Port

**Ursache:** Die Produktion bindet Port 80 und 443 an alle Schnittstellen. Der lokale Modus bindet nur `127.0.0.1:8080`.

**Prüfung:** `ss -ltnp | grep -E ':(80|443|8080)\b'` zeigt, auf welchen Adressen Traefik lauscht.

## Datenbank

### Postgres 18 startet nicht mit dem Volume unter `/var/lib/postgresql/data`

**Ursache:** Postgres 18 erwartet das Volume unter `/var/lib/postgresql`, nicht unter `/var/lib/postgresql/data`.

**Lösung:** Den Mount in `compose.yaml` korrigieren, siehe aktuellen Stand im Repo.

### Daten fehlen nach einem Update von Postgres 17 auf 18

Die Datenverzeichnisse von Postgres 17 und 18 sind nicht kompatibel. Ein Upgrade braucht `pg_upgrade` oder einen Dump und Restore. Vorher immer ein Backup erstellen.

### Keycloak startet, aber die Datenbank fehlt

**Ursache:** Das Init-Skript legt Datenbanken nur bei einem leeren Volume an.

**Lösung:** `CREATE DATABASE keycloak;` einmalig ausführen, siehe [Installation](installation.md#keycloak-datenbank-auf-bestehendem-volume).

## Build und Images

### Gradle-Abhängigkeit `foojay-resolver-convention` lässt sich nicht auflösen

**Ursache:** Meist ein vorübergehender Netzfehler beim Abrufen der Plugins.

**Lösung:** Den Lauf erneut starten. Hilft das nicht, den Build-Cache leeren und neu bauen.

### CI-Checkout scheitert mit `Could not connect to server`

**Ursache:** Der Runner konnte GitHub nicht erreichen. Das ist keine Änderung am Code.

**Lösung:** Die fehlgeschlagenen Jobs erneut ausführen.

## Wenn nichts hilft

Diese Angaben sammeln, bevor du um Hilfe bittest:

- Ausgabe von `docker compose ps`
- Logs des betroffenen Dienstes mit `--tail=200`
- Version aus `versions.env` und Version des Repos (`git rev-parse --short HEAD`)
- Ob Änderungen an der `.env` oder der Realm-Vorlage zuletzt gemacht wurden
- Ob ein Datenbank-Volume neu angelegt oder zurückgesetzt wurde

Keine Passwörter, Secrets oder vollständigen `.env`-Dateien weitergeben.
