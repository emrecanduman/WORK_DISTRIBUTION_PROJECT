#!/usr/bin/env bash
# Run from any directory with a Python virtual environment active.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
pg=$(python -c 'import postgresql_binaries as p; print(p.bin())')
tmp=$(mktemp -d)
export PGHOST=127.0.0.1 PGPORT=55439 PGUSER=gorevakis_admin PGDATABASE=gorevakis
export PGPASSWORD=$(openssl rand -hex 24)
app_password=$(openssl rand -hex 24)
export DATABASE_URL=postgresql://gorevakis_app:$app_password@127.0.0.1:55439/gorevakis
export JWT_SECRET=$(openssl rand -hex 32) NOTES_ENC_KEY=$(openssl rand -hex 20) SMTP_HOST=127.0.0.1
export PYTHONPATH="$PWD/backend" LOGIN_MAX_ATTEMPTS=5 LOGIN_LOCKOUT_MINUTES=15 GA_TEMP_DB=yes
python - <<'PY'
import socket
for port in [55439,18000]:
    with socket.socket() as s:
        s.bind(('127.0.0.1',port))
PY
cleanup(){
    if [[ -n "${api:-}" ]]; then
        kill "$api" 2>/dev/null || true
        wait "$api" || true
    fi
    "$pg/pg_ctl" -D "$tmp/data" -m fast stop >/dev/null || true
    rm -rf -- "$tmp"
}
trap cleanup EXIT
printf '%s\n' "$PGPASSWORD" >"$tmp/password"
"$pg/initdb" -U gorevakis_admin --auth-host=scram-sha-256 --auth-local=reject --pwfile="$tmp/password" -E UTF8 --locale=C -D "$tmp/data" >/dev/null
"$pg/pg_ctl" -D "$tmp/data" -l "$tmp/db.log" -o "-h 127.0.0.1 -c unix_socket_directories='' -p 55439" start
"$pg/createdb" gorevakis
export PGOPTIONS='-c client_min_messages=warning'
for f in db/migrations/00[1-6]_*.sql; do "$pg/psql" -X -v ON_ERROR_STOP=1 -f "$f" >/dev/null; done
"$pg/psql" -X -v ON_ERROR_STOP=1 -c "ALTER ROLE gorevakis_app LOGIN PASSWORD '$app_password'" -c "SELECT set_config('app.enc_key','$NOTES_ENC_KEY',false) IS NOT NULL" -f db/seed/demo_seed.sql >/dev/null
PGPASSWORD="$app_password" python -m uvicorn app.main:app --host 127.0.0.1 --port 18000 --no-access-log >"$tmp/api.log" 2>&1 &
api=$!
for i in {1..50}; do
    kill -0 "$api"
    if curl --noproxy '*' -sf http://127.0.0.1:18000/api/v1/health; then break; fi
    sleep .2
done
echo
kill -0 "$api"
curl --noproxy '*' -fsS http://127.0.0.1:18000/api/v1/health >/dev/null
python -m pytest -v -s -rs --tb=short tests/teslim/isolated_scenarios.py
