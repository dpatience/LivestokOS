# Deploying LivestokOS

## Docker Compose (single host)

```bash
cd backend
export SECRET_KEY_BASE=$(mix phx.gen.secret)
export GUARDIAN_SECRET_KEY=$(mix phx.gen.secret)
export QR_SECRET=$(openssl rand -hex 32)
docker compose up --build -d
```

The backend runs migrations automatically on boot (`bin/server` → `bin/migrate`).
API listens on `:4000`; health check at `GET /api/health`.

## K3s (on-farm edge server)

1. Build both images on the node and import them into K3s:

```bash
docker build -f db.Dockerfile -t livestok-os/db:16 .
docker build -t livestok-os/backend:latest .
docker save livestok-os/db:16 | sudo k3s ctr images import -
docker save livestok-os/backend:latest | sudo k3s ctr images import -
```

2. Apply manifests:

```bash
kubectl apply -f deploy/k3s/namespace.yaml
cp deploy/k3s/secrets.example.yaml deploy/k3s/secrets.yaml  # edit values
kubectl apply -f deploy/k3s/secrets.yaml
kubectl apply -f deploy/k3s/postgres.yaml
kubectl apply -f deploy/k3s/backend.yaml
```

3. Expose to the internet with a Cloudflare Tunnel (`cloudflared`) pointing at
   `http://livestok-backend.livestok-os.svc:80` rather than opening router ports.

## Release commands

```bash
bin/livestok_os start                                     # start node
bin/migrate                                               # run migrations
bin/livestok_os eval "LivestokOs.Release.seed"            # demo seeds
bin/livestok_os remote                                    # attached IEx
```
