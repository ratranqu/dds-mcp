# Deploying with Kustomize

The `deploy/kustomize/` tree contains a base plus dev/prod overlays:

```
deploy/kustomize/
├── base/
│   ├── kustomization.yaml
│   ├── namespace.yaml
│   ├── serviceaccount.yaml
│   ├── configmap.yaml         # the YAML config (envvar-driven)
│   ├── secret.example.yaml    # NOT real values — replace with your own
│   ├── service.yaml
│   ├── deployment.yaml
│   ├── poddisruptionbudget.yaml
│   ├── hpa.yaml
│   └── networkpolicy.yaml
└── overlays/
    ├── dev/
    └── prod/
```

## Render and apply

```sh
# preview
kubectl kustomize deploy/kustomize/overlays/dev | less

# apply
kubectl apply -k deploy/kustomize/overlays/dev
kubectl apply -k deploy/kustomize/overlays/prod
```

The base `Deployment` references `ghcr.io/<owner>/<repo>:latest`. In
real overlays you'll want to pin to a `sha-...` tag, e.g.:

```yaml
images:
  - name: ghcr.io/ratranqu/dds-mcp
    newTag: sha-abc1234
```

## Secrets

`secret.example.yaml` is **only an example**. Don't commit real
credentials. Replace with one of:

- A `Secret` you create out-of-band: `kubectl create secret generic dds-mcp-secrets --from-literal=trades-db-url=...`.
- An [External Secrets Operator](https://external-secrets.io/) `ExternalSecret`.
- A [Sealed Secret](https://sealed-secrets.netlify.app/).

The base config expects the file `/run/secrets/trades-db-url` to exist,
because the `ConfigMap` references it via `${file:/run/secrets/trades-db-url}`.

## Environment variables

The deployment expects an optional `ConfigMap` named `dds-mcp-env`
carrying:

- `OTEL_EXPORTER_OTLP_ENDPOINT`
- `DDS_MCP_PUBLIC_URL`
- `OAUTH_ISSUER_URL`
- `OAUTH_AUDIENCE`

Add it via your overlay:

```yaml
configMapGenerator:
  - name: dds-mcp-env
    literals:
      - OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-collector.observability:4317
      - DDS_MCP_PUBLIC_URL=https://mcp.prod.example.com
      - OAUTH_ISSUER_URL=https://idp.example.com/realms/dds
      - OAUTH_AUDIENCE=dds-mcp
```

## Probes

- `/healthz` — liveness; returns 200 unconditionally.
- `/readyz` — readiness; returns 200 only when every datasource passes
  `health()` (a `SELECT 1` round-trip). Failed readiness keeps the pod
  out of the `Service` until Postgres comes back.

## NetworkPolicy

The base `NetworkPolicy` is a default-deny ingress with a placeholder
allow-rule from a namespace labelled `kubernetes.io/metadata.name=ingress`.
**Edit this** to point at your gateway / mesh / ingress namespace.
