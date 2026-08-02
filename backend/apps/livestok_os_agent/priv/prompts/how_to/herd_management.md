# Herd — animals, tags, diary

## View herd

**Herd** tab lists all active animals. Search and filter by status or paddock.

## Add an animal

1. **Herd** → **Add animal** (or + button).
2. Enter tag, name, breed, age.
3. Save — animal appears in herd and can receive device assignment.

Livestock AI: "Register a Friesian heifer tag 450 named Hope" — I use `register_animal`.

## Animal detail page

Tap an animal to see:

- Status, device, paddock, last seen
- Live digital twin (behavior, battery) when telemetry exists
- **Ask Livestock AI about this cow**
- **Log diary entry** / **Open consult**

## Mark departed / sold

Use Livestock AI: "Mark cow 302 as departed — sold" — I call `mark_animal_departed` (soft delete, recoverable).

## Diary

Field notes from **Diary** (`/diary`) or cow page → **Log diary entry**. Syncs to the farm server; feeds Consult case history and Livestock AI. Works offline with pending sync.
