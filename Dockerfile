# syntax=docker/dockerfile:1.7
#
# Multi-stage build for dds-mcp.
#
# Stage 1 — build the binary against the official Swift toolchain image.
# Stage 2 — copy the binary and its runtime dependencies into a tiny
#           distroless-style runtime image. The result is a non-root
#           static-ish image suitable for direct Kubernetes deployment.

ARG SWIFT_VERSION=6.3.1

# ---- Build stage ------------------------------------------------------------
FROM swift:${SWIFT_VERSION}-noble AS build

WORKDIR /src

# Install build-time dependencies needed by transitive C deps (notably
# libjemalloc for swift-benchmark; not strictly required for the runtime
# binary, but keeping it here lets `swift build` succeed in CI environments
# that share the build stage).
RUN apt-get update -qq \
    && apt-get install -y --no-install-recommends \
        libjemalloc-dev pkg-config \
    && rm -rf /var/lib/apt/lists/*

# Pre-fetch dependencies for better layer caching.
COPY Package.swift Package.resolved ./
RUN swift package resolve

# Copy the rest of the source tree.
COPY . .

# Build the executable in release mode with static stdlib for slimmer images.
RUN swift build -c release \
        --product dds-mcp \
        --static-swift-stdlib \
        -Xswiftc -g \
    && cp $(swift build -c release --show-bin-path)/dds-mcp /usr/local/bin/dds-mcp

# ---- Runtime stage ----------------------------------------------------------
FROM ubuntu:24.04 AS runtime

# Bring in the trimmed runtime libraries Swift needs even with a static
# stdlib (libstdc++, libcurl, libxml2, ICU, …).
RUN apt-get update -qq \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        libcurl4 \
        libxml2 \
        libsqlite3-0 \
        libedit2 \
        libstdc++6 \
        libgcc-s1 \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --system --gid 1000 dds \
    && useradd  --system --uid 1000 --gid dds --shell /sbin/nologin dds

COPY --from=build /usr/local/bin/dds-mcp /usr/local/bin/dds-mcp

USER dds:dds
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/dds-mcp", "serve"]
CMD ["--config", "/etc/dds-mcp/config.yaml"]
