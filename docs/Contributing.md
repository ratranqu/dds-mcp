# Contributing

Thanks for your interest in dds-mcp. The bar for changes:

## Required for every PR

- New code is covered by unit tests (Swift Testing) sufficient that
  CI's coverage ratchet doesn't fail. Coverage cannot drop below
  `coverage-floor.txt`.
- `swift build` and `swift test` pass locally.
- `swift-format lint --recursive --strict Sources Tests Benchmarks`
  is clean.
- Public symbols carry doc comments. The module-level overview
  belongs in `Sources/DDSMCP<Module>/Documentation.docc/<Module>.md`.
- A short, descriptive commit message; one logical change per
  commit.

## What CI runs

- Lint (swift-format)
- Build with strict concurrency
- Unit tests
- Integration tests against a real Postgres (`DDS_MCP_INTEGRATION=1`)
- Coverage ratchet
- Benchmark build

## Branch protection

The GitHub admin should configure the `main` branch with:

- Required PR review.
- Required status checks: `lint`, `build-and-test`, `benchmark`.
- Linear history.
- No force-pushes.

## Local dev tips

- `swift test --filter DDSMCPCoreTests` runs a single module's tests.
- `DDS_MCP_INTEGRATION=1 swift test --filter DDSMCPIntegrationTests`
  runs the integration tests (needs Docker on `PATH`).
- `docker compose up -d postgres` gives you a Postgres without
  building the dds-mcp container; pair it with
  `swift run dds-mcp serve --config examples/config.example.yaml`.

## Releases

Tagging `v*.*.*` on `main` builds and pushes a multi-arch image to
GHCR with the matching tag, plus a build-provenance attestation and
SBOM.
