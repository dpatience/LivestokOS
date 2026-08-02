# Reproduction & dairy — full workflow in LivestokOS

## Purpose

The **Reproduction** screen (`/reproduction`, Home quick link) tracks the dairy/reproduction **pipeline** for female animals:

```
Breeding (AI/natural) → Confirm pregnancy → Gestation + dry-off → Calving → Lactation records
```

This is **operational tracking**, not veterinary diagnosis. Data integrates with:

- **Alerts** — `CALVING_IMMINENT`, `CALVING_OVERDUE`, `DRY_OFF_DUE`, `ESTRUS_PROXY`, `CALVING_COMPLETE`
- **Consult** — breeding, gestation, calving, lactation in case history timeline
- **Livestock AI** — read via `list_reproduction_status`; write via reproduction action tools

Works in **all farm modes** (grazing and zero-grazing).

## Farmer workflow in the app

### 1. Log breeding

**Reproduction → Log breeding**

- Pick cow, date, method (**AI** or **natural**)
- Optional sire / semen reference
- Creates a **pending** breeding record

### 2. Confirm pregnancy

After vet/palpation/scan:

- **Overview → Confirm pregnant** on pending record, or **Breeding** tab
- Backend: marks breeding `confirmed_pregnant`, creates **gestation** (expected calving = insemination + 283 days), creates **dry-off schedule** (60 days before calving)

### 3. Track gestation

**Gestations** tab shows:

- Expected calving date
- Days remaining (or overdue in red)
- Linked dry-off date

Backend may raise **calving imminent** alerts within 7 days of due date.

### 4. Record calving

**Record calving** when the cow gives birth:

- Dam cow, date/time, difficulty (easy / assisted / veterinary)
- Optional calf weight and notes
- Closes active gestation, creates **CALVING_COMPLETE** alert

### 5. Log milking

**Log milking** for manual yield entry (until parlor robot integration):

- Cow, date, liters
- Appears in lactation history and Consult timeline

## Tabs explained

| Tab | Shows |
|-----|--------|
| **Overview** | Pending pregnancy checks, due ≤30d, gestations, dry-off |
| **Breeding** | All breeding records with confirm action |
| **Gestations** | Active pregnancies + dry-off dates |
| **Milking** | Recent lactation yields |
| **Calving** | Calving event history |

## Livestock AI tools

**Read:** `list_reproduction_status` — active gestations + dry-off schedules

**Write:**
- `log_breeding` — record AI/natural service
- `confirm_pregnancy` — by breeding id or cow identifier (latest pending)
- `record_calving` — dam cow + difficulty
- `log_milking` — yield in liters

Example: "Log AI for cow 302 today using bull Friesian-12" → `log_breeding`

## Backend constants (for accurate AI answers)

- Gestation length: **283 days** from insemination date (Bos taurus default)
- Dry period: **60 days** before expected calving
- Estrus proxy: collar activity heuristic — **not** confirmed heat detection; alerts as `ESTRUS_PROXY`

## Related features

- **Diary** — informal repro notes (e.g. "saw bull in paddock") — use Reproduction for structured records
- **Consult** — "How has 302's breeding history been?" uses case history including repro events
- **Alerts** — resolve calving/dry-off alerts in **Alerts** tab or ask Livestock AI
