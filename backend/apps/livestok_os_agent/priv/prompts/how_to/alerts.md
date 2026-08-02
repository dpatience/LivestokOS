# Alerts — view, resolve, dismiss

## View alerts

- **Home** shows the top unresolved alert.
- **Alerts** tab (bell icon) shows the full inbox with severity badges.

## Resolve vs dismiss

- **Resolve** — marks handled in the backend (`is_resolved: true`). Use when the issue is fixed.
- **Dismiss** — hides from your local view only; use for noise you have seen.

## Ask Livestock AI about alerts

- "What alerts are open?" — I list them with `list_alerts`.
- "Resolve the geofence alert on cow 302" — I can call `resolve_alert` after finding the right record.

## Common alert types

- Geofence — animal left a paddock boundary
- Heat stress, calving, grazing recommendations
- Device offline or low battery

From any alert card you can tap **Ask Livestock AI** for a focused chat on that alert.
