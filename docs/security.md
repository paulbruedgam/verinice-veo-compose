---
layout: default
title: Sicherheit
---

# Sicherheit

Diese Seite beschreibt die eingebauten Schutzmaßnahmen, die Lieferkette der Images und Punkte, die am Betrieb liegen.

## Eingebaute Maßnahmen

### Netzwerk

- Traefik ist der einzige Eintrittspunkt. Nur Port 80 und 443 sind nach außen geöffnet, im lokalen Modus nur `127.0.0.1`.
- Die Datenbank und RabbitMQ hängen nur im internen Netz `backend`. Dieses Netz ist als `internal` markiert und hat keinen Zugang nach außen.
- Traefik spricht den Docker-Socket nicht direkt an. Der Socket-Proxy (`tecnativa/docker-socket-proxy`) stellt nur die von Traefik benötigten Teile der Docker-API bereit.

### Container

- `no-new-privileges` für alle Dienste.
- Schreibgeschützte Dateisysteme bei mehreren Diensten. Beschreibbare Pfade sind `tmpfs`.
- Bei einzelnen Diensten sind alle Linux-Capabilities entfernt (`cap_drop: ALL`).
- Speicherlimits und Prozesslimits pro Dienst.
- Log-Rotation, damit Logs den Speicher nicht füllen.
- veo-rest und veo-reporting laufen auf Distroless-Basisimages ohne Shell und Paketmanager.

### Transport und Browser

- HTTPS mit Let's-Encrypt-Zertifikaten über die HTTP-01-Challenge.
- Umleitung von HTTP auf HTTPS.
- Referrer-Policy und entfernter `Server`-Header.
- Rate-Limit für `/auth` (Mittelwert 10 Anfragen pro Sekunde, Burst 40), um Anmelde-Versuche zu bremsen.

### Anwendung

- Keine Secrets im Repo. Alle Geheimnisse stehen in der `.env`, die nicht ins Git gehört.
- Die Setup-Skripte erzeugen zufällige Werte für Passwörter, API-Keys und Salts.
- Die Realm-Vorlage enthält keine Client-Secrets. Keycloak erzeugt sie beim Import.
- Die API-Dokumentation (SpringDoc) lässt sich nicht über die Spring-Konfiguration abschalten, ohne den Start von veo-rest zu brechen. Siehe [Fehlerbehebung](troubleshooting.md).
- Die Swagger-Oberfläche lässt sich mit `springdoc.swagger-ui.enabled=false` abschalten. Dieser Schalter betrifft nur die Oberfläche, nicht die API-Dokumentation selbst.

## Lieferkette

Jede Änderung am Repo durchläuft in GitHub Actions:

| Prüfung | Werkzeug | Wirkung |
|---|---|---|
| Secret-Scan | gitleaks | Bricht den Build bei Treffern ab |
| Workflow-Lint | actionlint | Bricht bei Fehlern ab |
| Dockerfile-Lint | hadolint | Bricht bei Warnungen ab |
| Compose-Validierung | `docker compose config` | Prüft beide Compose-Dateien |
| Image-Scan | Trivy | Bricht bei HIGH und CRITICAL mit verfügbarem Fix ab, Ergebnisse als SARIF |
| Signatur | Cosign (keyless) | Signiert die Images auf `main` |
| SBOM | Trivy (CycloneDX) | Wird als Attestierung am Image hinterlegt |
| Wöchentlicher Scan | Trivy und Cosign | Prüft die aktuell veröffentlichten Images |
| Upstream-Check | Wöchentlicher Workflow | Meldet neue Upstream-Versionen |

Befristete Ausnahmen für den Image-Scan stehen mit Begründung und Ablaufdatum in `deploy/trivy/ausnahmen.yaml`. Nach dem Ablauf bricht der Scan wieder ab. Die SARIF-Ergebnisse bleiben ungefiltert.

Die Signatur lässt sich prüfen:

```bash
cosign verify ghcr.io/<owner>/<image>@<digest> \
  --certificate-identity-regexp 'https://github.com/<owner>/<repo>/' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

## Offene Punkte

Diese Punkte sind bewusst nicht umgesetzt oder brauchen eine Entscheidung:

- **TLS-Vorgaben:** Die Empfehlung für Post-Quantum-Schlüsseltausch (TLS 1.3, nur PQ-Gruppen) lehnt ältere Clients ab. Das ist eine Entscheidung für den Betreiber.
- **Keycloak-Datenbank:** Keycloak nutzt aktuell den Datenbank-Benutzer des Stacks. Ein eigener Benutzer mit eingeschränkten Rechten ist sauberer.
- **Admin-Pfade:** Die Admin-Konsole `/auth/admin` ist über das Internet erreichbar. Eine Beschränkung auf bestimmte IP-Adressen oder ein VPN ist empfehlenswert.
- **Passwort-Policy:** Die Realm-Vorlage setzt nur Mindestlänge und Namensprüfung. Eine Blacklist für häufige Passwörter lässt sich nachrüsten, sie muss dann im Image vorhanden sein.

## Betreiber-Aufgaben

Diese Punkte liegen beim Betrieb des Servers, nicht im Repo:

- Firewall: nur die nötigen Ports öffnen, SSH nur mit Schlüsseln
- Automatische Sicherheitsupdates für das Betriebssystem
- Regelmäßige Backups, auch der `.env`, getrennt vom Server, und ein Test der Wiederherstellung
- Überwachung der Logs und Alarme bei Fehlern
- Begrenzung des Zugangs zur Keycloak-Admin-Konsole

## Meldung von Schwachstellen

Siehe `SECURITY.md` im Repo.
