---
layout: default
title: verinice.veo – Docker-Compose-Betrieb
---

# verinice.veo – Docker-Compose-Betrieb

Diese Dokumentation beschreibt den Betrieb von verinice.veo als Docker-Compose-Stack. Sie ist allgemein gehalten. Platzhalter wie `<domain>` und `<install-dir>` ersetzt du durch deine Werte.

## Inhalt

| Seite | Inhalt |
|---|---|
| [Installation](installation.md) | Voraussetzungen, lokaler Start, Produktionsbetrieb mit HTTPS |
| [Konfiguration](configuration.md) | Alle Variablen der `.env`, Secrets, Realm-Vorlage |
| [Betrieb](operations.md) | Updates, Backups, Logs, Admin-Zugang, Herunterfahren |
| [Fehlerbehebung](troubleshooting.md) | Typische Fehler mit Ursache und Lösung |
| [Architektur](architecture.md) | Dienste, Routen, Netze, Volumes |
| [Sicherheit](security.md) | Härtung, Lieferkette, offene Punkte |

## Schnellübersicht

- Einstiegspunkt ist **Traefik**. Alle Dienste laufen hinter einem Host mit Pfad-Routing.
- Die Images kommen aus der Registry `ghcr.io`. Lokal lassen sich die Images auch aus den Submodulen bauen.
- Konfiguration und Geheimnisse stehen in einer `.env`, die nicht ins Git gehört.
- Die Keycloak-Vorlage für den Realm `verinice-veo` wird aus einer Vorlage erzeugt.

## Kurzfassung der Befehle

```bash
cp .env.example .env
./scripts/setup-env.sh          # Secrets erzeugen, Realm rendern
docker compose pull
docker compose up -d             # lokal
docker compose -f compose.yaml -f compose.prod.yaml up -d   # Produktion mit HTTPS
```

Bei Fehlern zuerst [Fehlerbehebung](troubleshooting.md) lesen. Die Logs zeigen mit `docker compose logs <dienst>` meist die Ursache.
