# Collar housing v1 — mechanical

Prototype enclosure for the Heltec + Neo-6M + ADXL345 + 1000 mAh Li-Po collar.

## Intent

Hold the electronics on a cow neck long enough for:

1. Bench GPS/accel firmware tests (USB still accessible)  
2. Walk tests with host/HTTP ingest (no LoRaWAN required)  
3. Later: sealed field unit + solar panel on the lid  

## Files to put here

| Path | Contents |
|------|----------|
| `cad/` | Editable source (`.FCStd`, `.scad`, `.f3d`, …) |
| `stl/` | Printable meshes — `bay_v0.stl`, `lid_v0.stl`, `strap_clip_v0.stl` |
| `drawings/` | Assembly diagram, dimmed views |
| `photos/` | Fit-check photos of printed parts with boards |

## Envelope (starting dimensions)

Rough outer envelope for v0 (adjust after first print):

| Dimension | Target |
|-----------|--------|
| Inner bay L×W×H | ≥ 65 × 30 × 25 mm (Heltec V3 + battery stack) |
| Wall thickness | 2.0–2.4 mm PETG |
| Strap slot width | 25–40 mm (match purchased strap) |
| GPS window | Ø ≥ 25 mm skyward, thin plastic or open under radome |
| Mass (printed + boards + battery) | Target &lt; 250 g for prototype |

## Print notes (v0)

- Material: **PETG** (outdoor) or PLA for fit-check only  
- Layer: 0.2 mm  
- Infill: 30–40% gyroid  
- Orientation: split plane horizontal; gasket face up  
- No supports inside bay if possible  

## Assembly order

1. Seat Heltec in bay (antenna toward clearance cutout)  
2. Neo-6M on lid underside, antenna skyward  
3. ADXL345 on main board or short I2C leads (fixed orientation — note axis map for classifier)  
4. Battery in pocket with foam pad  
5. Lid + strap through channels  
6. Temporary tape seal for rain test  

## Open decisions

- [ ] Clamshell screws vs snap clips  
- [ ] Solar panel mounted on lid vs separate  
- [ ] Electrode placement for HV pulse (defer until welfare design)  
- [ ] Color / visibility for herd spotting  

When you add the first STL, drop it in `stl/` and note slicer settings + measured mass here.
