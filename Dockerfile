# tamp-beacon — single-image deploy: Postgres 17 bundled with the
# ASP.NET Core 10 receiver/dashboard. Adopters who prefer to point at an
# external Postgres set BEACON_DB_CONNECTION_STRING and the bundled
# instance never starts.
#
# Build context expects ./publish/${TARGETARCH}/ to contain the self-
# contained publish output for Tamp.Beacon, one subdirectory per arch.
# CI publishes linux-musl-x64 to ./publish/amd64/ and linux-musl-arm64 to
# ./publish/arm64/; buildx fans out per-platform builds and pulls the
# matching binary set in each.
#
# Process model: tini as PID 1, supervising:
#   * postgres (only when BEACON_DB_CONNECTION_STRING is not externally set)
#   * tamp-beacon dotnet host
# Both share the /var/lib/tamp-beacon PVC for state.

FROM postgres:17-alpine AS final

# Runtime deps for the self-contained .NET binary on Alpine.
# su-exec: the entrypoint starts as root only to own the state volume, then execs Tamp.Beacon as the
# postgres user (uid 70), so neither process runs as root.
RUN apk add --no-cache \
    tini \
    su-exec \
    icu-libs \
    libstdc++ \
    bash \
    coreutils

WORKDIR /app

# TARGETARCH is automatically set by docker buildx for each platform in
# the `--platform=linux/amd64,linux/arm64` build matrix (`amd64` or
# `arm64`). The publish/ subtree is laid out to match.
ARG TARGETARCH

# Self-contained .NET publish output (no shared framework required).
COPY publish/${TARGETARCH}/ /app/

# Bundled-Postgres entrypoint and per-process supervisors.
COPY scripts/entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh /app/Tamp.Beacon

# Single PVC mount point — pgdata + setup.token + vapid.key all live here.
RUN mkdir -p /var/lib/tamp-beacon \
    && chown -R postgres:postgres /var/lib/tamp-beacon
VOLUME ["/var/lib/tamp-beacon"]

# Bundled Postgres listens only on the Unix socket; the receiver binds 8080.
ENV PGDATA=/var/lib/tamp-beacon/postgres \
    BEACON_SOCKET_DIR=/var/lib/tamp-beacon \
    ASPNETCORE_URLS=http://+:8080

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=3s --start-period=20s \
    CMD ["/app/Tamp.Beacon", "--healthcheck"]

ENTRYPOINT ["/sbin/tini", "--", "/usr/local/bin/entrypoint.sh"]
