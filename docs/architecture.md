---
layout: default
title: Architektur
---

# Architektur

## Überblick

```
Internet ──► Traefik (80/443) ──┬─► veo-web        /
                                ├─► veo-rest       /api
                                ├─► veo-forms      /api/forms
                                ├─► veo-history    /api/history
                                ├─► veo-reporting  /api/reporting
                                ├─► veo-accounts   /api/accounts
                                └─► keycloak       /auth
                                        │
                  backend-Netz (intern) │
                  postgres · rabbitmq ◄─┴─ alle Java-Dienste
```

Traefik ist der einzige Eintrittspunkt. Die Dienste sind nur über Traefik erreichbar.

## Routen

Alle Routen gelten für den Host aus `VEO_DOMAIN`.

| Pfad | Dienst | Präfix-Entfernung | Hinweis |
|---|---|---|---|
| `/` | veo-web | nein | Web-Oberfläche |
| `/api` | veo-rest | ja | Backend-API (Kern) |
| `/api/forms` | veo-forms | ja | Formularvorlagen |
| `/api/history` | veo-history | ja | Änderungshistorie |
| `/api/reporting` | veo-reporting | ja | Berichte |
| `/api/accounts` | veo-accounts | ja | Benutzerverwaltung |
| `/auth` | keycloak | nein | Anmeldung und Admin-Konsole, mit Rate-Limit |

Der Präfix (`/api/...`) wird vor der Weiterleitung entfernt. Die Dienste sehen also dieselben Pfade wie vorher.

## Dienste

| Dienst | Image | Aufgabe |
|---|---|---|
| traefik | `traefik` (gepinnt) | Reverse Proxy, TLS, Routing |
| docker-socket-proxy | `tecnativa/docker-socket-proxy` (gepinnt) | Lesender Zugriff auf die Docker-API für Traefik |
| postgres | `postgres` (gepinnt) | Datenbanken veo, keycloak, veo-history, veo-forms |
| rabbitmq | `rabbitmq` (gepinnt) | Nachrichten zwischen den Diensten |
| keycloak | `quay.io/keycloak/keycloak` (gepinnt) | Identität, Realm `verinice-veo` |
| veo-rest | `veo-backend` (Distroless) | Backend-API |
| veo-web | `veo-web` | Web-Oberfläche |
| veo-forms | `veo-forms` | Formulare |
| veo-history | `veo-history` | Historie |
| veo-accounts | `veo-accounts` | Benutzerverwaltung |
| veo-reporting | `veo-reporting` (Distroless) | Berichte |

## Netze

| Netz | Eigenschaft | Mitglieder |
|---|---|---|
| `veo-edge` | erreichbar | Traefik und alle Dienste mit Route |
| `backend` | intern, ohne Internet | Postgres, RabbitMQ, Java-Dienste, Keycloak |
| `proxy` | intern | Traefik und der Docker-Socket-Proxy |

Der Docker-Socket wird nie direkt in Traefik eingebunden. Der Socket-Proxy liefert nur Container- und Netzwerk-Informationen.

## Volumes

| Volume | Inhalt |
|---|---|
| `pgdata16` | Datenbanken (Postgres 16, Mount unter `/var/lib/postgresql/data`) |
| `letsencrypt` | Zertifikate und ACME-Konto (nur Produktion) |

## Images und Versionen

Alle Versionen stehen in `versions.env`. Die Images für Traefik, Postgres, RabbitMQ und Keycloak sind auf eine feste Version gepinnt. veo-rest und veo-reporting nutzen Distroless-Basisimages.

Die Images bauen wir in GitHub Actions. Jeder Build durchläuft:

1. Hadolint für die Dockerfiles
2. Trivy-Scan auf HIGH und CRITICAL, Ergebnisse als SARIF
3. Signatur mit Cosign (keyless) und SBOM-Attestierung für Produktions-Builds

## Härtung im Überblick

- `no-new-privileges` für alle Dienste
- Schreibgeschützte Dateisysteme bei mehreren Diensten, mit `tmpfs` für beschreibbare Pfade
- Speicherlimits pro Dienst
- Log-Rotation (10 MB, 3 Dateien) für alle Dienste
- Rate-Limit für Anmeldungen über `/auth`
- Referrer-Policy und entfernter `Server`-Header auf dem HTTPS-Eingang

Details in [Sicherheit](security.md).
