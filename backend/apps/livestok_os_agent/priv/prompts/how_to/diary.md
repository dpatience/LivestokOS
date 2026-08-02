# Field diary — what it is and how to use it

## Purpose in LivestokOS

The **Diary** (`/diary`, Home quick link) is where farmers log **field observations** that sensors and automatic alerts do not capture:

- Treatments and handling
- Feed or mineral changes
- Health observations (limping, discharge, appetite)
- Reproduction notes (AI date, bull in paddock)
- Fence / water / infrastructure fixes
- General farm notes

These notes become part of the farm record when **synced to the server**. They appear in:

- **Consult** — vet-style case history timeline for that cow
- **Livestock AI** — via `list_diary_entries` and `log_diary_entry` tools

## What the farmer fills in

| Field | Required | Notes |
|-------|----------|-------|
| **Animal** | No | Pick from herd list, or leave blank for farm-wide notes |
| **Category** | Yes | Handling · Health · Feed · Repro · Fence · Note |
| **Note** | Yes | Free text — what happened, what you did, what to follow up |

Example notes:

- "Cow 302 limping on left hind — check hoof tomorrow"
- "Moved mineral block to North Field trough"
- "Gave dewormer to whole group in Paddock B"

## Offline and sync

1. **Online** — saving posts immediately to `POST /api/diary_entries`.
2. **Offline** — entry stays in the browser outbox (`localStorage`, per farm) with **Pending sync**.
3. Tap **Sync now** when back online, or entries auto-sync on next save when connected.

Entries are keyed by `client_id` so duplicate syncs are safe.

## Where to open diary

- **Home → Diary**
- **Herd → animal → Log diary entry** (opens `/diary?cowId=…` with animal pre-selected)
- Ask **Livestock AI**: "Log that we treated cow 302 for mastitis today" — uses `log_diary_entry`

## Diary vs other features

| Feature | Diary | Feed events (zero-grazing API) |
|---------|-------|--------------------------------|
| Who uses | All farmers in the field | Structured TMR / robot feed records |
| Format | Free text + category | kg, feed type, timestamps |
| Consult | Yes — in case history | Yes — feed_event source |

| Feature | Diary | Livestock AI memory |
|---------|-------|---------------------|
| Content | Timestamped field notes | Durable farm facts ("trough leaks") |
| Per cow | Optional | Usually farm-wide |

## Categories explained

| Category | Use for |
|----------|---------|
| **Handling** | Moving, sorting, weighing, hoof trim |
| **Health** | Symptoms, treatments, vet visits |
| **Feed** | Supplement, mineral, pasture change |
| **Repro** | Breeding, calving watch, bull exposure |
| **Fence** | Broken wire, gate, water point |
| **Note** | Anything else |

## What Livestock AI should say

- Direct farmers to **Diary** for logging meds/observations Consult needs.
- Use `list_diary_entries` when asked "what did we log for cow X?"
- Use `log_diary_entry` when farmer asks AI to record something.
- Do not claim diary syncs if farmer is offline — explain pending sync.
