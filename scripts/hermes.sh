#!/bin/sh
# Install Hermes Agent (https://hermesagent.com/docs/getting-started/installation)
# and set up the webapp and dashboard with a temporary hermes:hermes login,
# plus the API server with a temporary key, then restart the gateway.
# Not part of `make all`. Loopback only; binds nothing new.
set -eu

. "$(dirname "$0")/_shared/common.sh"

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
curl -fsSL https://hermesagent.com/install.sh -o "$tmp"
bash "$tmp" --non-interactive --skip-browser --no-gateway-service

export PATH="$HOME/.local/bin:$PATH"

hermes config set webapp.enabled true
hermes config set webapp.host 0.0.0.0
hermes config set webapp.port 9120
hermes config set dashboard.basic_auth.username hermes
hermes config set dashboard.basic_auth.password temp

if hermes config get plugins.disabled 2>/dev/null | grep -qw basic; then
    hermes plugins enable basic
fi

# API server. Temporary key, same idea as the hermes:hermes login.
env_file="${HOME}/.hermes/.env"
mkdir -p "${HOME}/.hermes"
touch "$env_file"
set_env "$env_file" API_SERVER_ENABLED true
set_env "$env_file" API_SERVER_KEY change-me

hermes gateway restart
