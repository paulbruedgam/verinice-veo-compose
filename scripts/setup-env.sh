#!/usr/bin/env bash
# Erzeugt bzw. aktualisiert die .env fuer den verinice.veo-Stack auf dem Server.
#  - legt .env aus .env.example an, falls sie fehlt
#  - ersetzt Platzhalter ("change-me") durch zufaellige Secrets
#  - uebernimmt die Versionen aus versions.env
# Idempotent: bereits gesetzte, nicht-Platzhalter-Werte bleiben erhalten.
# Das Accounts-Secret kann erst nach dem Realm-Import in Keycloak erzeugt werden;
# das Skript warnt, solange der Platzhalter dort steht.
set -euo pipefail

cd "$(dirname "$0")/.."

ENV_FILE=".env"
EXAMPLE_FILE=".env.example"
VERSIONS_FILE="versions.env"
PLACEHOLDER="change-me"

command -v openssl >/dev/null 2>&1 || { echo "Fehlt: openssl" >&2; exit 1; }
for f in "$EXAMPLE_FILE" "$VERSIONS_FILE"; do
  [[ -f "$f" ]] || { echo "Fehlt: $f" >&2; exit 1; }
done

if [[ ! -f "$ENV_FILE" ]]; then
  cp "$EXAMPLE_FILE" "$ENV_FILE"
  echo "Angelegt: $ENV_FILE (aus $EXAMPLE_FILE)"
fi
chmod 600 "$ENV_FILE"

# set_kv KEY VALUE: setzt KEY=VALUE in .env (ersetzt oder haengt an)
set_kv() {
  local key="$1" value="$2"
  if grep -q "^${key}=" "$ENV_FILE"; then
    sed -i "s|^${key}=.*|${key}=${value}|" "$ENV_FILE"
  else
    printf '%s=%s\n' "$key" "$value" >> "$ENV_FILE"
  fi
}

# get_kv KEY: liefert den aktuellen Wert oder leer
get_kv() {
  grep -E "^${1}=" "$ENV_FILE" | tail -n1 | cut -d= -f2- || true
}

# Secrets erzeugen, wenn noch Platzhalter oder leer
for key in POSTGRES_PASSWORD RABBITMQ_PASSWORD KC_BOOTSTRAP_ADMIN_PASSWORD VEO_FORMS_ETAG_SALT \
    VEO_API_KEYS_UNIT_COUNT VEO_API_KEYS_SYSTEM_MESSAGES VEO_API_KEYS_DOMAIN_TEMPLATE_UPLOAD VEO_API_KEYS_CREATE_DOMAINS VEO_ETAG_SALT \
    VEO_FORMS_AUTH_APIKEYS_FORMTEMPLATEBUNDLEUPLOAD VEO_ACCOUNTS_AUTH_APIKEYS_CLIENTINIT; do
  current="$(get_kv "$key")"
  if [[ -z "$current" || "$current" == "$PLACEHOLDER" ]]; then
    set_kv "$key" "$(openssl rand -hex 24)"
    echo "Generiert: $key"
  fi
done

# Oeffentliche Adresse: VEO_DOMAIN kann per Umgebungsvariable ueberschrieben werden
#   (z. B. VEO_DOMAIN=veo.intern.example ./scripts/setup-env.sh)
if [[ -n "${VEO_DOMAIN:-}" ]]; then
  set_kv VEO_DOMAIN "$VEO_DOMAIN"
fi
domain="$(get_kv VEO_DOMAIN)"
[[ -n "$domain" ]] || { echo "VEO_DOMAIN ist leer." >&2; exit 1; }
if [[ "$domain" == "localhost" ]]; then
  set_kv VEO_PUBLIC_URL "http://localhost:$(get_kv VEO_HTTP_PORT)"
else
  set_kv VEO_PUBLIC_URL "https://${domain}"
fi
echo "Oeffentliche Adresse: $(get_kv VEO_PUBLIC_URL)"

# Benutzernamen aus .env.example, falls nicht gesetzt
for key in POSTGRES_USER RABBITMQ_USER KC_BOOTSTRAP_ADMIN_USERNAME; do
  if [[ -z "$(get_kv "$key")" ]]; then
    set_kv "$key" "$(grep -E "^${key}=" "$EXAMPLE_FILE" | cut -d= -f2-)"
  fi
done

# Versionen aus versions.env uebernehmen (Quelle der Wahrheit)
while IFS='=' read -r key value; do
  [[ -z "$key" || "$key" == \#* ]] && continue
  set_kv "$key" "$value"
done < "$VERSIONS_FILE"

# Accounts-Secret: nur Warnung, Wert kommt aus Keycloak
accounts_secret="$(get_kv VEO_ACCOUNTS_KEYCLOAK_CLIENTS_SERVICE_SECRET)"
if [[ -z "$accounts_secret" || "$accounts_secret" == "$PLACEHOLDER" ]]; then
  echo "WARNUNG: VEO_ACCOUNTS_KEYCLOAK_CLIENTS_SERVICE_SECRET ist noch Platzhalter." >&2
  echo "         Nach dem Realm-Import das Secret von Client 'veo-accounts' in Keycloak auslesen und eintragen." >&2
fi

# Developer-Mode: Standard false, Warnung bei true
if [[ -z "$(get_kv VEO_ACCOUNTS_DEVELOPER_MODE_ENABLED)" ]]; then
  set_kv VEO_ACCOUNTS_DEVELOPER_MODE_ENABLED false
fi
if [[ "$(get_kv VEO_ACCOUNTS_DEVELOPER_MODE_ENABLED)" != "false" ]]; then
  echo "WARNUNG: VEO_ACCOUNTS_DEVELOPER_MODE_ENABLED ist nicht 'false'. Die Lizenzpruefung ist abgeschaltet, nur fuer Tests verwenden." >&2
fi

acme_mail="$(get_kv VEO_ACME_EMAIL)"
if [[ -z "$acme_mail" || "$acme_mail" == *example.de ]]; then
  echo "HINWEIS: VEO_ACME_EMAIL ist nicht gesetzt oder Beispielwert. Fuer compose.prod.yaml nötig." >&2
fi

# Realm aus der Vorlage rendern (braucht VEO_PUBLIC_URL aus der .env)
"$(dirname "$0")/render-realm.sh"

echo "Fertig: $ENV_FILE ist konfiguriert (Rechte 600)."
