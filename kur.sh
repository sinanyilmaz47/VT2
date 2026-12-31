#!/usr/bin/env bash
# Tek komutla kurulum (Linux/macOS):   SA_PASSWORD='sa-parolası' ./kur.sh
# Veritabanını silip baştan kurmak:    SA_PASSWORD='...' ./kur.sh --sifirla
set -e
cd "$(dirname "$0")"
command -v node >/dev/null || { echo "Node.js 18+ gerekli (https://nodejs.org)"; exit 1; }
[ -d node_modules ] || npm install --no-audit --no-fund
node scripts/kur.js "$@"
