#!/usr/bin/env bash
# Download a run's apple-portal-screenshots artifact and decrypt it into DIR.
# Usage: scripts/decrypt-portal-shots.sh <run-id> <dir>
# The private key stays outside the repo: ~/.config/anyrouter-app/apple-portal.key
set -euo pipefail
run="${1:?usage: decrypt-portal-shots.sh <run-id> <dir>}"
out="${2:?usage: decrypt-portal-shots.sh <run-id> <dir>}"
key="${APPLE_PORTAL_KEY:-$HOME/.config/anyrouter-app/apple-portal.key}"
[ -r "$key" ] || { echo "missing private key $key" >&2; exit 1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
gh run download "$run" -R AnyRouterHQ/AnyRouterApp -n apple-portal-screenshots -D "$tmp"
mkdir -p "$out"
age -d -i "$key" "$tmp/shots.tar.age" | tar -C "$out" -xf -
ls "$out"
