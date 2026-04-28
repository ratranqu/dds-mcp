# Benchmarks

Benchmarks live in `Benchmarks/DDSMCPBenchmarks/` and are driven by
[`package-benchmark`](https://github.com/ordo-one/package-benchmark).

## Run locally

```sh
swift package --disable-sandbox benchmark
```

## CI

CI builds the benchmarks (`swift build -c release --target DDSMCPBenchmarks`)
on every PR. Once a stable baseline is committed, the workflow will
fail on >10% wall-clock regression vs main; baselines are produced
with:

```sh
swift package --disable-sandbox benchmark baseline update main
```

## What's measured

The initial set covers pure-logic paths that a single request goes
through many times:

- `StatementClassifier.readOnly` / `.mutating` — the lex + first-keyword
  classifier on a representative read-only query and a representative
  mutating one.
- `ParameterBinding.build` — placeholder scan and `PostgresBindings`
  construction for a multi-parameter saved query.
- `ACL.isAllowed` — rule traversal and matcher evaluation.

Adding more benchmarks (HTTP round-trip, end-to-end Postgres query)
requires either a real Postgres in the CI runner or a mocked transport.
The integration suite already exercises a real Postgres; the benchmark
lane will reuse that pattern.
