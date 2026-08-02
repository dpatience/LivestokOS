# Grazing coach and pasture rotation

## What it is

In **grazing mode**, LivestokOS monitors paddock **NDVI** (pasture greenness/biomass) and **rest days**. The **Grazing coach** on Home suggests when to move animals to a recovered paddock.

## Where to see it

- **Home** — top grazing suggestion card (if grazing mode)
- **Grazing** screen (`/grazing`) — full list of suggestions
- **Paddocks** — each row shows NDVI colour, head count, rest days

## Acting on a suggestion

1. Read the suggestion on Home (paddock name + reason).
2. Tap **Open paddock** → Paddocks screen.
3. Use **Assign animals** on the target paddock to move the herd (see assign_cows_to_paddocks.md).
4. Or ask Livestock AI: "Rotate herd from [current] to [suggested paddock]" — I can use `rotate_herd` when paddocks are clear.

## Dismiss

Tap **Dismiss** on Home if you are not moving today — suggestion hides locally.

## NDVI colours (Paddocks list)

- Greener / higher NDVI — more biomass available
- Lower NDVI — paddock may need rest

Combined with **rest days** since last rotation.

## Zero-grazing farms

Grazing coach is hidden — your operation does not use paddock rotation in the same way.
