# Compile the server (the web app is prebuilt in ./web, see tool/build_ha_addon.sh).
# Fixed Dart version (like the app's Flutter), pinned by digest: a moved tag
# changes nothing. Dependabot bumps both monthly.
FROM dart:3.14.0@sha256:c78970229c8944bd6076caf4e5977ef569ba66750d301a2149f63b41a6725cec AS build
# Time zones: Supervisor sets TZ, the history's day change should be local.
RUN apt-get update && apt-get install -y --no-install-recommends tzdata && rm -rf /var/lib/apt/lists/*
# KNX packages (knx, knx_io) come from pub.dev, pinned by pubspec.lock.
WORKDIR /src/server
COPY server/pubspec.yaml server/pubspec.lock ./
RUN dart pub get --enforce-lockfile
COPY server/ ./
RUN dart compile exe bin/server.dart -o /server

FROM scratch
# Version for the MQTT device in Home Assistant (workflow addon.yml).
ARG BUILD_VERSION=dev
COPY --from=build /runtime/ /
COPY --from=build /usr/share/zoneinfo /usr/share/zoneinfo
COPY --from=build /server /app/server
COPY web/ /app/web/
COPY card/ /app/card/
ENV PORT=8765 WEB_DIR=/app/web DATA_DIR=/data/app ADDON_VERSION=$BUILD_VERSION
# Docker marks the container "unhealthy" when the server runs but no longer
# answers (docker ps, and the watchdog of Home Assistant's Supervisor restarts it
# if the user enabled it). No shell and no curl in this image: the server asks
# itself ("server healthcheck", exit code 0 or 1).
# Start period 30 minutes: the server tidies up its history before it opens the port, which
# takes minutes on a large day; failures before the first answer do not count.
HEALTHCHECK --interval=60s --timeout=10s --start-period=1800s --retries=3 CMD ["/app/server", "healthcheck"]
CMD ["/app/server"]
