FROM mcr.microsoft.com/devcontainers/python:3.12-bookworm@sha256:810cf704128b9d4fa64dc14576335655340871e7a2c046bb08f7952549cb92c5

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl git libglu1-mesa unzip util-linux xz-utils zip \
    && rm -rf /var/lib/apt/lists/*

USER vscode
ENV FLUTTER_ROOT=/home/vscode/flutter
ENV PATH="${FLUTTER_ROOT}/bin:${PATH}" FLUTTER_SUPPRESS_ANALYTICS=true

# La etiqueta estable se comprueba contra la revisión de .metadata antes de usar el SDK.
RUN git clone --depth 1 --branch 3.47.7 --single-branch https://github.com/flutter/flutter.git "$FLUTTER_ROOT" \
    && test "$(git -C "$FLUTTER_ROOT" rev-parse HEAD)" = "abaf9c523780a608bd46686fd5e53740a07077f8" \
    && flutter config --no-analytics --enable-web \
    && flutter precache --web
