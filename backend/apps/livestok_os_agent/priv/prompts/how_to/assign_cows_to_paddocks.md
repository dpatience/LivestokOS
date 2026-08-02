# How to assign cows to a paddock

## In the app

1. Open **Paddocks** (bottom navigation).
2. Find the paddock in the list (or tap it on the map).
3. Tap the **people icon** (Assign animals) on that paddock row.
4. A full-screen list opens with all herd animals.
5. Use **Search** for large herds (300+).
6. Use **Select entire herd**, **Select shown**, or tick individuals.
7. Cows already in another paddock show "moves from …" — selecting them reassigns them.
8. Tap **Save** — animals are removed from their old paddock and gradually appear in the new one on the map.

## Notes

- Assignment is the source of truth: a cow counts only in its assigned paddock even if old GPS data still shows elsewhere.
- The backend animates movement over ~1 minute so the map looks natural.
- Enable **Live cow locations** on the paddock screen to refresh GPS every 15 seconds.

## What Livestock AI can do

- "Move all cows in Paddock A to Paddock B" — I can call `rotate_herd` after checking paddock names and occupancy.
- "Which cows are in Upper Terrace?" — I use `get_paddock_overview`.
- I cannot draw new paddock boundaries from chat — use **Draw paddock** on the Paddocks screen.
