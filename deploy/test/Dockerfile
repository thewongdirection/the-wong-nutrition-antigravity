# Builds a self-contained test image of The Wong Nutrition: the Flutter web
# app plus the Node server that serves it. Meant for a throwaway test service
# on Cloud Run (see docs/TEST_GUIDE.md). It holds no keys beyond the Firebase
# client config that the app already ships with.

FROM debian:bookworm-slim AS web
ARG FLUTTER_VERSION=3.50.4
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils \
 && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch "${FLUTTER_VERSION}" https://github.com/flutter/flutter.git /opt/flutter
ENV PATH="/opt/flutter/bin:${PATH}"
RUN git config --global --add safe.directory /opt/flutter \
 && flutter config --no-analytics \
 && flutter precache --web
WORKDIR /src
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get
COPY analysis_options.yaml ./
COPY lib ./lib
COPY web ./web
RUN flutter build web --release

FROM node:22-slim
ENV NODE_ENV=production
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY server.js firebase-applet-config.json ./
COPY --from=web /src/build/web ./build/web
USER node
CMD ["node", "server.js"]
