# LivestokOS Backend — Engineering Plan to Production

**Scope:** backend only. The frontend is supplied externally and consumes the REST/WebSocket API.

**Vision recap.** LivestokOS is not just server software — it is the IoT system that
connects the materials and life of the animals on the farm (chips, collars, tags,
gateways, robots) with **Livestock AI**: a farm-specific intelligence that
understands human language through OpenAI-/Anthropic-compatible LLM APIs and acts
as a **worker**, not a chatbot. It must be able to execute real farm-management
actions ("delete the cow necklace 302, because we sold it") across the same wide
range of operations a human farm manager performs — always scoped to the farm(s)
it serves.

---

## Gap analysis (July 2026 review)

| Vision pillar | Current state | Gap |
|---|---|---|
| IoT connecting devices & animals | HTTP LoRaWAN ingest → Broadway → digital-twin GenServers works | No LNS (ChirpStack/TTS) integration, no MQTT, no downlink (poll-only deterrents), Broadway path skips geofence enforcement |
| Livestock AI as an acting worker | OpenAI-compatible `LLMClient` (chat + embeddings), vet-consult RAG, proposal workers | **No tool-calling, no action execution** — the AI can talk about the farm, not act on it |
| Farm-specific intelligence | `FarmScope` tenancy plug, pgvector corpus tables | No per-farm memory/fact store, no entity resolution ("necklace 302" → device) |
| Chip integration | `devices` table, `hardware_type`, auto-upsert on unknown `dev_eui` | No codec layer, no RFID/NFC scan ingest, no device lifecycle (provision→bind→retire) |
| Production readiness | Real test suite (~36 files), health endpoint, runtime.exs | Mock NDVI provider, stub research fetcher, placeholder carbon factors, no Docker/release/K8s artifacts |

---

## Phase 0 — Harden the spine

1. **Unify ingest paths.** Extract one canonical post-persist step
   (`LivestokOs.Ingest.ReadingProcessed`) running geofence enforcement, zone
   tracking, and twin push for **both** the Broadway LoRaWAN path and the JWT
   HTTP telemetry path. Today only the HTTP path enforces geofences — a
   correctness bug for real collars.
2. **Resolve `GrazingPressureWorker`** (implemented but never supervised):
   delete in favour of `GrazingCoachServer`.
3. **Packaging.** `mix release` config, multi-stage `Dockerfile`,
   `docker-compose.yml` (Postgres + PostGIS + pgvector), K3s manifests under
   `deploy/k3s/` for on-farm SUSE K3s deployment.
4. **CI gate.** `mix precommit` green; seed-based smoke test of
   ingest → twin → alert loop.

## Phase 1 — Chip & device integration layer

1. **LoRaWAN network server (ChirpStack) integration** in `livestok_os_ingest`:
   MQTT client subscribing to uplink topics (`application/+/device/+/event/up`),
   feeding the same Broadway producer. HTTP webhook endpoint remains for
   The Things Stack.
2. **Payload codec behaviour** — `LivestokOs.Ingest.Codec` with per-vendor
   decoders (GPS/accelerometer collar, temperature/pH rumen bolus, generic
   Cayenne LPP), selected by device profile; raw payload archived for
   reprocessing.
3. **Downlink** — `LivestokOs.Infrastructure.Downlink` pushing
   deterrent/config commands through the ChirpStack REST API (class-A queueing).
   Lifecycle: `queued → sent → acked/expired`. Poll endpoints stay as fallback.
4. **Device lifecycle** — provision (dev_eui, keys, chip type/profile) →
   **bind** to animal → active → **unbind/retire** (sold, dead battery,
   reassignment) with a status-history table. This is the substrate for the
   AI's "delete necklace 302" action.
5. **RFID/NFC tag registry** — ISO 11784/11785 identifiers unified with
   `dev_eui` behind a `DeviceIdentity` resolver; `POST /api/scans` for fixed
   readers (parlor race, walk-through) and handheld/PWA NFC; scan events drive
   presence, milking association, and dosing gates.
6. **Fleet health** — battery + silent-device monitoring worker, gateway
   heartbeat alerts, idempotent ingest (dedupe on dev_eui + timestamp).

## Phase 2 — Livestock AI: the agentic worker

1. **Tool-calling in `LLMClient`** for both OpenAI function-calling and
   Anthropic tool-use wire formats.
2. **`LivestokOs.AI.Agent`** — per-conversation GenServer loop:
   NL → LLM + tool schemas → execute → feed results back → iterate → answer.
3. **Tool registry** — thin wrappers over the *same context functions the REST
   controllers use* (never raw SQL):
   - Read: herd/animal lookup, twin snapshot, telemetry summaries,
     paddock/NDVI state, alerts, reproduction, carbon ledger, device fleet.
   - Act: create/update/retire animals; **bind/unbind/retire devices**; rotate
     paddocks; create/resolve alerts; schedule breeding/dry-off; issue
     deterrent commands; enqueue NDVI jobs; record farm facts.
4. **Safety & authority model:**
   - Agent executes **as the authenticated user** — inherits JWT farm scope and
     role; it cannot see or touch another farm.
   - Tool tiers: `read` (auto), `write` (auto + audit), `destructive`
     (soft-delete/retire with undo window — never hard `DELETE`).
   - `agent_actions` audit table (conversation, user, tool, args, result).
5. **Farm memory** — `farm_facts` pgvector table (durable per-farm knowledge,
   agent-written and retrieved into every conversation); entity resolution
   layer fuzzy-matching names/tags/EUIs before acting, clarifying question on
   ambiguity; per-farm system prompt (farm profile, grazing mode, herd summary,
   active alerts).
6. **API** — REST conversation endpoints + Phoenix Channel for streaming agent
   responses and pushing advisories without polling.

## Phase 3 — Real intelligence inputs

1. Real **Sentinel Hub NDVI** provider (uses existing `SATELLITE_*` env vars;
   mock remains default when unconfigured) + **Open-Meteo** weather provider.
2. Implement `ResearchIngestionWorker.fetch_articles` against **OpenAlex**.
3. **IPCC Tier-2 methane factors** replacing placeholders (sourced constants).
4. **Feed robot HTTP adapter** implementing the existing behaviour against a
   configurable vendor API (`FEED_ROBOT_API_*`).
5. Learning loop: dismiss/resolve patterns → optimization proposals; confirmed
   agent actions → farm facts.

## Phase 4 — Production hardening

1. **Security** — per-gateway API tokens (not just EUI existence), agent
   endpoint rate limits, secret rotation guidance.
2. **Observability** — telemetry metrics for Broadway throughput, twin count,
   LLM latency/token cost per farm, downlink success; health endpoint already
   checks supervisors.
3. **Data** — retention/downsampling policy for `sensor_readings`; backup +
   PITR runbook.
4. **Scale-out** — clustering notes (`DNS_CLUSTER_QUERY`), twin processes
   partitioned per farm.
5. **Testing** — virtual-herd device simulator (mix task) for load and
   end-to-end agent tests ("delete necklace X" asserting DB state + audit).

## Sequencing rationale

Phase 1 and 2 overlap: device lifecycle (1.4) is a prerequisite for the
flagship agent action. The agent is the highest-value, highest-risk piece and
starts as soon as the ingest spine is trustworthy.

**The core architectural rule: the AI gets no special powers.** Every tool
routes through the same farm-scoped context functions as the REST API, so the
agent is exactly as capable — and exactly as constrained — as the human user
driving it.
