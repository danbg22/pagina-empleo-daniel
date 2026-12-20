#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Entorno de desarrollo Linux para Codex Cloud. El SDK queda fuera del repo.
version=3.47.7
revision=abaf9c523780a608bd46686fd5e53740a07077f8
sdk="$HOME/.cache/camello/flutter-$version"

python3 -c 'import sys; sys.exit("Se requiere Python 3.10 o posterior") if sys.version_info < (3, 10) else None'
mkdir -p "$(dirname "$sdk")"
if [[ ! -d "$sdk" ]]; then
  git clone --depth 1 --single-branch --branch "$version" https://github.com/flutter/flutter.git "$sdk"
fi
if [[ "$(git -C "$sdk" rev-parse HEAD)" != "$revision" ]]; then
  echo "La revisión de Flutter de $sdk no coincide con .metadata." >&2
  exit 1
fi

export PATH="$sdk/bin:$PATH" FLUTTER_SUPPRESS_ANALYTICS=true
flutter config --no-analytics --enable-web
flutter precache --web
flutter pub get --enforce-lockfile
python3 -m unittest discover -s backend/tests
flutter test --no-pub
flutter build web --no-web-resources-cdn --csp --no-wasm-dry-run --no-pub
