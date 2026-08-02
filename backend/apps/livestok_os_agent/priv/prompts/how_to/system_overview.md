# LivestokOS system overview — for farmers and Livestock AI

LivestokOS is a **farm operations app** for grazing and zero-grazing dairies. It connects **animals**, **IoT devices**, **paddocks**, and **alerts** in one place, with **Livestock AI** as a worker that can read data and take actions on your farm.

## Farm modes

Set at registration / setup:

| Mode | Meaning |
|------|---------|
| **Grazing** | Animals on paddocks; NDVI pasture health, grazing coach, rotation |
| **Zero-grazing** | TMR / housed systems; paddock features de-emphasized |

Home shows **Grazing coach** suggestions only in grazing mode.

## Main navigation

| Screen | Path | Purpose |
|--------|------|---------|
| Home | `/` | Top alert, grazing suggestion, quick links |
| Alerts | `/alerts` | Full inbox — resolve or dismiss |
| Livestock AI | `/ai` | Chat worker — read + act on farm |
| Herd | `/herd` | Animal list, add cow, animal detail |
| Paddocks | `/paddocks` | Map, draw/edit paddocks, assign animals, NDVI |

## Home quick links

| Link | Path | Purpose |
|------|------|---------|
| Herd | `/herd` | Cows & ear tags |
| Paddocks | `/paddocks` | Rotation & fences |
| Devices | `/devices` | Pair chips, assign to cows |
| Reproduction | `/reproduction` | Gestation, dry-off (dairy) |
| Diary | `/diary` | Field notes — syncs to farm; feeds Consult & Livestock AI |
| Consult | `/consult` | Vet-style record briefing (read-only) |

## Key concepts

**Animal (`cow`)**
- Identified by visual **ear-tag number** (`tag_id`) and name
- Has status: active, sold, deceased, transferred
- Soft-departed animals kept for history

**Device (`device`)**
- IoT chip identified by **`serial`** (usually LoRa DevEUI)
- Bound to at most one cow per farm
- Sends telemetry via LoRa gateway or scans

**Paddock**
- Named grazing area with map boundary (GeoJSON)
- Animals have **assigned paddock** (source of truth for counts/map)
- NDVI indicates pasture biomass; rest days tracked

**Alert**
- Geofence, heat, calving, device offline, etc.
- Resolve in app or via Livestock AI (`resolve_alert`)

**Digital twin**
- Live process per cow when telemetry flows: behavior, battery, position
- Powers map dots and health signals

**Grazing coach**
- Suggests paddock moves from NDVI + rest days (grazing mode)

## Livestock AI vs Consult

| | Livestock AI | Consult |
|---|-------------|---------|
| Scope | Whole farm | One animal |
| Changes data | Yes (tools) | No |
| Best for | "Move herd", "pair collar", "what alerts?" | "Health history for Zuri" |

## Authentication

- Farmers log in at `/login` — JWT scoped to **one farm**
- All API data is farm-scoped — you never see another farm's animals

## Offline behavior

- App shows offline badge when no network
- Diary entries stored locally until sync
- Device chips may **buffer readings** and upload when gateway coverage returns

## Rules for Livestock AI answers

1. **Always prefer LivestokOS-specific docs** — call `search_product_help` before generic advice.
2. **Name real screens and paths** (Devices, Paddocks, Livestock AI tab).
3. **Offer to execute** when a tool exists (bind, rotate, resolve, register).
4. **Do not invent features** — if unsure, say what the app supports per docs.
5. **Distinguish** device registry vs LoRa gateway provisioning vs Consult vs Diary.
