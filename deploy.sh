#!/usr/bin/env bash
# Publica la landing en HostGator (https://harqmascons.com).
#
#   ./deploy.sh             arma dist/ y lo sube
#   ./deploy.sh --dry-run   arma dist/ y muestra qué subiría, sin subir nada
#   ./deploy.sh --build-only  solo arma dist/ (sin conectarse al servidor)
#
# GitHub Pages sigue siendo la vista previa (con noindex). Este script arma la
# versión de producción: sin noindex y con las URLs apuntando al dominio real.
set -euo pipefail

DOMAIN="harqmascons.com"
REMOTE_HOST="hostgator-harq"     # alias en ~/.ssh/config
REMOTE_DIR="public_html/"       # SFTP entra en /home4/harqmasc
PREVIEW_URL="https://ivanmontenegror.github.io/h-arquitectura-landing/"

cd "$(dirname "$0")"
rm -rf dist && mkdir dist

# Solo lo que forma parte del sitio (nada de git, server local ni este script).
rsync -a \
  --exclude '.git' --exclude '.gitignore' --exclude '.nojekyll' \
  --exclude '.DS_Store' --exclude 'dist' \
  --exclude 'serve.mjs' --exclude 'deploy.sh' \
  ./ dist/

# Producción: sacar noindex (y su comentario) y apuntar las URLs al dominio.
sed -i '' \
  -e '/Preview para el cliente: quitar noindex/d' \
  -e '/<meta name="robots" content="noindex/d' \
  -e "s#${PREVIEW_URL}#https://${DOMAIN}/#g" \
  dist/index.html

if grep -q 'noindex\|github.io' dist/index.html; then
  echo "ERROR: dist/index.html todavía tiene noindex o URLs de github.io" >&2
  exit 1
fi

[[ "${1:-}" == "--build-only" ]] && { echo "dist/ listo, no se subió nada"; exit 0; }

# HostGator no da terminal en esta cuenta (solo SFTP), así que se sube con sftp.
# Solo se agregan/reemplazan archivos: nunca se borra nada en public_html
# (ahí viven cosas de cPanel como cgi-bin y .well-known).
# Los videos pesan ~50MB: cada .mp4 se sube solo si en el servidor no está
# o cambió de tamaño. El resto de los archivos se sube siempre (son livianos).
REMOTE_LS=$(printf 'ls -l %sassets\n' "$REMOTE_DIR" \
  | sftp -q -b - "$REMOTE_HOST" < /dev/null 2>/dev/null || true)
remote_size() {
  awk -v f="$(basename "$1")" '$NF ~ ("/" f "$") || $NF == f {print $5}' <<<"$REMOTE_LS" | tail -1
}

BATCH=$(mktemp)
trap 'rm -f "$BATCH"' EXIT
{
  echo "lcd dist"
  echo "cd ${REMOTE_DIR}"
  echo "-mkdir assets"
  echo "-mkdir assets/fonts"
  while read -r f; do
    if [[ "$f" == *.mp4 && "$(remote_size "$f")" == "$(stat -f%z "dist/$f")" ]]; then
      echo "# sin cambios: $f"
      continue
    fi
    echo "put \"$f\" \"$f\""
  done < <(find dist -type f | sed 's#^dist/##' | sort)
} > "$BATCH"

if [[ "${1:-}" == "--dry-run" ]]; then
  echo "Se subiría a ${REMOTE_HOST}:${REMOTE_DIR}"
  grep '^put' "$BATCH" | awk '{print "  " $2}' | tr -d '"'
  grep '^# sin cambios' "$BATCH" | sed 's/^# /  (/; s/$/)/' || true
  exit 0
fi

sftp -b "$BATCH" "$REMOTE_HOST" < /dev/null
echo "Publicado en https://${DOMAIN}/"
