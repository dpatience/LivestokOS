# Satellite NDVI for paddocks

## What it is

LivestokOS stores **NDVI** (Normalized Difference Vegetation Index) per **paddock** — each paddock is a geofence with `enforcement_scope: keep_in`. NDVI estimates pasture biomass from Sentinel-2 satellite imagery (mean NDVI over the paddock polygon).

Farmers see NDVI on **`/paddocks`**: map colours, list scores, and the grazing coach uses NDVI + rest days.

## Who gets it

- Enabled for farms in **grazing** or **mixed** mode (`:satellite_ndvi` feature).
- **Zero-grazing-only** farms do not fetch paddock NDVI (no pasture blocks).

## How data is fetched

1. **Daily cron** (03:30 UTC): `LivestokOs.Satellite.Scheduler` enqueues one `NdviJob` per active paddock on pasture/mixed farms.
2. **New paddock**: creating a geofence paddock triggers an immediate background NDVI fetch.
3. **Manual refresh**: `POST /api/paddocks/refresh_ndvi` (farm app: **Refresh NDVI** on Paddocks page).

Jobs run on the `:satellite` Oban queue (via `livestok_os_ingest`).

## Provider

- **Production**: set `SENTINEL_HUB_CLIENT_ID` and `SENTINEL_HUB_CLIENT_SECRET` (or legacy `SATELLITE_CLIENT_ID` / `SATELLITE_CLIENT_SECRET` in `backend/.env`) → Copernicus Sentinel Hub Statistical API.
- **Fallback**: when credentials are set, `FallbackProvider` tries real Sentinel first; **`MockProvider` is still used** if the API is down, misconfigured, or returns no cloud-free window.
- **Development / no credentials**: `MockProvider` only.

Check connectivity without removing mock:

- `GET /api/satellite/probe` — returns `sentinel.reachable`, `ndvi_provider`, and `mock_available: true`.
- Restart `mix phx.server` after changing `.env`.

Readings are stored in `ndvi_readings` with `farm_id` and `paddock_id`. Readings older than **6 days** are marked `is_stale`.

## API for tools

- **`GET /api/paddocks/overview`** — each paddock includes `ndvi: null` or `{ score, captured_at, is_stale, health }`. Scoped to the authenticated user's farm.
- **`POST /api/paddocks/refresh_ndvi`** — fetch now for all paddocks on the farm.

When advising on rotation, prefer overview NDVI over guessing. If `ndvi` is null, suggest the farmer tap **Refresh NDVI** or wait for the nightly satellite pass.

## Health labels

| health   | Meaning              |
|----------|----------------------|
| healthy  | NDVI ≥ 0.6           |
| moderate | 0.4–0.6              |
| sparse   | 0.2–0.4              |
| bare     | < 0.2                |
| stale    | reading > 6 days old |
