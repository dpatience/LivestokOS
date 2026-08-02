# How to pair a device and assign it to a cow

## What you are registering

You are not pairing over Bluetooth like consumer gadgets. In LivestokOS you **register the chip's identity** so when it sends LoRa (or scan) signals, the server knows which farm and (after assign) which cow it belongs to.

The critical field is **`serial`** — the unique id the backend matches to uplinks. For most smart collars this is the **LoRa DevEUI** (hex on the label). NFC/QR may show the same id or a different UID — **use the id that matches what the gateway sends** (see how_devices_work.md).

## In the app (recommended)

1. Open **Devices** (Home quick link).
2. Tap **Pair device**.
3. Enter the serial:
   - **Scan NFC** — Android Chrome; fills serial from chip UID (confirm it matches DevEUI if you also use LoRa).
   - **Enter QR / barcode** — paste printed serial.
   - **Manual** — type DevEUI or supplier serial (e.g. `A840411D4186E0D0` or `NT-0042`).
4. Pick **hardware type** (see device_types.md):
   - GPS collar / necktag — map + behavior
   - Ear tag — identity / scans
   - Rumen bolus — temperature & pH, no GPS
   - LoRa gateway — **inventory only**; real radio gateway is set up by admin
5. Optionally **bind to an animal** now.
6. Tap **Register & assign to animal** or **Register device**.

## If the chip already transmitted before you paired

LoRa uplinks may **auto-create** an unassigned device (`serial` = DevEUI). You will see it on **Devices** as "unassigned" — tap **Assign**, pick the cow. You do not need to pair again if the serial already exists.

## Assign later

1. **Devices** → unassigned row → **Assign** → choose animal.

## Reassign, unbind, retire

- **Reassign** — link icon → new animal
- **Unbind** — unlink icon; device stays on farm
- **Retire** — when sold/lost/dead battery; chip uplinks then rejected

## Optional: ISO RFID tag

If the animal also has a passive ISO ear tag read in the parlor, support can set **`iso_tag`** on the device record. Farmers normally only enter **serial** in the app.

## What Livestock AI can do

- "Assign DevEUI A840… to cow Zuri" — `bind_device` after lookup
- "How do I pair a collar?" — `search_product_help`
- I cannot scan NFC on your phone; you enter serial in the app or tell me the serial + cow name after registration

## Common mistakes

| Mistake | Fix |
|---------|-----|
| Paired NFC UID but uplinks use DevEUI | Re-pair with DevEUI or ask support to align ids |
| Device online but no map position | Assign to cow; confirm GPS collar + gateway coverage |
| Picked "gateway" but chips don't upload | Admin must provision `lora_gateways`, not just Devices list |
