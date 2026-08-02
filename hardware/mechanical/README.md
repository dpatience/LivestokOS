# Mechanical design

Physical parts that hold electronics on the animal and on the farm. Firmware proves
bytes; mechanical proves the collar can survive a neck, sun, and rain.

## Folder layout

```
mechanical/
├── README.md                 ← you are here
├── collar-v1/
│   ├── README.md             Design intent + BOM fit
│   ├── cad/                  Source CAD (FreeCAD / Fusion / OpenSCAD)
│   ├── stl/                  Export meshes for 3D print
│   ├── drawings/             PDF/PNG assembly views (optional)
│   └── photos/               Prototype photos (optional)
└── gateway/                  (later) outdoor gateway enclosure
```

## What belongs in `collar-v1/`

| Artifact | Purpose |
|----------|---------|
| **Electronics bay** (clam shell) | Holds Heltec + GPS + battery + charge board |
| **Lid / gasket groove** | Weather seal path (IP54 target) |
| **Strap channels / clips** | Mount to nylon/rubber collar strap |
| **Antenna clearances** | LoRa stick + GPS patch skyward window (even if LoRa unused today) |
| **Cable strain relief** | Solar / electrode / charge port |
| **Breakaway / safety notes** | Snag release so animal cannot hang |
| **Print settings** | Layer height, material (PETG/ASA), infill, orientation |
| **Mass budget** | Target weight with battery — affects neck comfort + accel baseline |

## What does **not** belong here

- Firmware (→ `hardware/firmware/`)
- Circuit schematics / PCB (→ future `hardware/electronics/` if you split)
- Backend docs

## Design constraints (from software + BOM)

1. **Neo-6M antenna faces sky** — keep ceramic patch unobstructed; no solid metal over GPS  
2. **Heltec LoRa antenna** — leave clearance even if radio unused for months  
3. **Battery pocket** — 1000 mAh flat Li-Po; access for swap without destroying shell  
4. **Buzzer opening** — acoustic path so piezo is audible  
5. **HV electrodes** (later) — isolated from MCU bay; never share wet cavity with battery  
6. **Service USB / UART** — temporary print opening for bench programming  
7. **Material** — PETG or ASA outdoors; PLA only for indoor fit-check  

## Suggested first deliverables (no CAD skills gate)

1. Cardboard / foam mockup sized to Heltec + Neo-6M + battery  
2. OpenSCAD or FreeCAD simple two-part box with strap slots  
3. Export `stl/electronics_bay_v0.stl` + `stl/lid_v0.stl`  
4. Print PETG, dry-fit boards, note interference in `collar-v1/README.md`  

## Success criteria for mechanical v0

- [ ] All BOM electronics fit without crushing antennas  
- [ ] Collar strap can be worn by a person for walk test  
- [ ] USB serial still reachable for firmware bench tests  
- [ ] Survives a rain spray test without shorting (conformal coat + gasket)  
- [ ] Total mass documented  

CAD files are binary — commit STLs and source if the team uses git LFS, or keep large Fusion archives outside the repo and store exports here.
