#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

case "${1:-}" in
  ""|--background) ;;
  *) echo "Uso: bash tool/run.sh [--background]" >&2; exit 2 ;;
esac

python3 -c 'import sys; sys.exit("Se requiere Python 3.10 o posterior") if sys.version_info < (3, 10) else None'
if [[ -x "$HOME/.cache/camello/flutter-3.47.7/bin/flutter" ]]; then
  export PATH="$HOME/.cache/camello/flutter-3.47.7/bin:$PATH"
elif ! command -v flutter >/dev/null && [[ -x "$HOME/flutter/bin/flutter" ]]; then
  export PATH="$HOME/flutter/bin:$PATH"
fi
flutter pub get --enforce-lockfile
flutter build web --no-web-resources-cdn --csp --no-wasm-dry-run --no-pub

# La tarea de VS Code puede recompilar la web mientras el servidor sigue activo.
umask 077
state="$HOME/.cache/camello"
mkdir -p "$state"
if command -v flock >/dev/null; then
  exec 9>>"$state/server.lock"
  if ! flock -n 9; then
    echo "Web recompilada. Actualiza la página de Camello en el puerto 8090."
    exit 0
  fi
fi

# El servidor solo necesita Python y acceso a las fuentes públicas.
server=(python3 -m backend.start)
if [[ "${1:-}" != --background ]]; then
  exec "${server[@]}"
fi

nohup "${server[@]}" </dev/null >"$state/server.log" 2>&1 &
pid=$!
for _ in {1..30}; do
  if ! kill -0 "$pid" 2>/dev/null; then
    cat "$state/server.log" >&2
    exit 1
  fi
  if curl --noproxy '*' --silent --fail --head --max-time 2 http://127.0.0.1:8090/ >/dev/null; then
    echo "Camello disponible en http://127.0.0.1:8090/ (Puertos → 8090 → Abrir en navegador)."
    exit 0
  fi
  sleep 1
done
echo "El servidor no respondió. Revisa $state/server.log" >&2
exit 1
