#!/bin/sh
set -eu

# GorevAkis — Kurum Ici Yedekten Geri Yukleme ve Dogrulama Betigi (IOG-12, < 60 dk)
# Kullanim: docker compose -f infra/docker-compose.yml exec -T db sh /scripts/restore.sh /backups/<dosya>.sql.gz [hedef_db]

if [ "$#" -lt 1 ]; then
  echo "Kullanim: sh /scripts/restore.sh <yedek_dosyasi.sql.gz> [hedef_veritabani]" >&2
  exit 1
fi

BACKUP_FILE="$1"
DB_USER="${POSTGRES_USER:-gorevakis_admin}"
TARGET_DB="${2:-${POSTGRES_DB:-gorevakis}}"

case "${TARGET_DB}" in
  ""|*[!A-Za-z0-9_]*|[0-9]*)
    echo "[RESTORE] Hata: Gecersiz hedef veritabani adi: ${TARGET_DB}" >&2
    exit 1
    ;;
esac

if [ ! -f "${BACKUP_FILE}" ]; then
  echo "[RESTORE] Hata: Yedek dosyasi bulunamadi: ${BACKUP_FILE}" >&2
  exit 1
fi

START_TS="$(date +%s)"
echo "[RESTORE] Basladi: kaynak=${BACKUP_FILE}, hedef_db=${TARGET_DB}"

gzip -t "${BACKUP_FILE}"

psql -v ON_ERROR_STOP=1 -U "${DB_USER}" -d postgres -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '${TARGET_DB}' AND pid <> pg_backend_pid();" >/dev/null
psql -v ON_ERROR_STOP=1 -U "${DB_USER}" -d postgres -c "DROP DATABASE IF EXISTS \"${TARGET_DB}\";"
psql -v ON_ERROR_STOP=1 -U "${DB_USER}" -d postgres -c "CREATE DATABASE \"${TARGET_DB}\";"

gunzip -c "${BACKUP_FILE}" | psql -v ON_ERROR_STOP=1 -U "${DB_USER}" -d "${TARGET_DB}" >/dev/null

END_TS="$(date +%s)"
ELAPSED=$((END_TS - START_TS))

echo "[RESTORE] Dogrulama (9 varlik ve satir sayilari):"
psql -v ON_ERROR_STOP=1 -U "${DB_USER}" -d "${TARGET_DB}" -c "
SELECT tablename,
       (xpath('/row/cnt/text()', query_to_xml(format('SELECT count(*) AS cnt FROM %I.%I', schemaname, tablename), false, true, '')))[1]::text::int AS row_count
FROM pg_tables
WHERE schemaname = 'public'
ORDER BY tablename;
"

echo "[RESTORE] Tamamlandi: hedef_db=${TARGET_DB}, sure=${ELAPSED} sn (Hedef IOG-12: < 3600 sn)"
