# Deploying with Docker

The repo ships a multi-stage `Dockerfile` and a `docker-compose.yml`
for local development.

## Build the image

```sh
docker build -t dds-mcp:dev .
```

The build stage uses `swift:6.3.1-noble`; the runtime stage is
`ubuntu:24.04` with the Swift runtime libraries it needs and a
non-root user. The binary is built `--static-swift-stdlib` so the
runtime image is small and free of toolchain-specific Swift libs.

## Run with docker-compose

```sh
docker compose up --build
```

This starts:

- A `postgres:16-alpine` instance with the test schema preloaded
  (mounting `Tests/DDSMCPIntegrationTests/Schema.sql` as an
  `entrypoint-initdb.d` script).
- The `dds-mcp` server, bound to `:8080` and configured via
  `examples/config.example.yaml`.

Adjust the env vars in `docker-compose.yml` to point at your IdP and
OTel collector.

## Ports

The server listens on `:8080` by default. The compose file maps the
host's `8080` to the container's `8080`. Override either via standard
docker mechanisms.

## Image tags

`Release` CI publishes the image to GHCR with three tags per build:

- `sha-<commit-sha>` — pin this in production overlays
- `<branch>` — for tracking branches
- `latest` — only on the default branch

`linux/amd64` and `linux/arm64` are both built.
