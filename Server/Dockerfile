# harmonyd, the Harmony server, as a container image.
#
# The build context is the monorepo root (or a checkout laid out like it):
# Server depends on ../Core and on ../../../swift-packages by path.
#
#   docker build -f apps/harmony-swift/Server/Dockerfile -t harmony-server .
#
# Run it with the settings harmonyd reads from its environment (see
# Sources/HarmonyServer/ServerConfiguration.swift): TLS chain and key for
# QUIC, the Clerk key, the owner, the provider logins. Sync is QUIC on UDP
# 4433; the HTTP API listens on TCP 3000.

FROM swift:6.4.2-noble AS build
WORKDIR /src
COPY swift-packages swift-packages
COPY apps/harmony-swift/Core apps/harmony-swift/Core
COPY apps/harmony-swift/Server apps/harmony-swift/Server
COPY apps/harmony-functions apps/harmony-functions
WORKDIR /src/apps/harmony-swift/Server
RUN --mount=type=cache,target=/src/apps/harmony-swift/Server/.build \
    swift build -c release --product harmonyd \
    && bin="$(swift build -c release --show-bin-path)" \
    && mkdir -p /out \
    && cp "$bin/harmonyd" /out/ \
    && find "$bin" -maxdepth 1 \( -name '*.resources' -o -name '*.bundle' \) -exec cp -R {} /out/ \;

FROM swift:6.4.2-noble-slim
RUN useradd --system --create-home --home-dir /var/lib/harmony harmony
COPY --from=build /out /opt/harmony
USER harmony
WORKDIR /var/lib/harmony
ENV HARMONY_HTTP_HOST=0.0.0.0 \
    HARMONY_DATA_DIRECTORY=/var/lib/harmony/data \
    HARMONY_FILES_DIRECTORY=/var/lib/harmony/data/files
VOLUME /var/lib/harmony
EXPOSE 4433/udp 3000/tcp
ENTRYPOINT ["/opt/harmony/harmonyd"]
