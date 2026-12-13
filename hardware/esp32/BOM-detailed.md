# PlaneChat MagSafe ESP32 Case — Product / Parts Lists (BOM)

> ESP32 section of the consolidated hardware lists:
> [`../BOM.md`](../BOM.md#esp32) · [hardware index](../README.md#esp32)

Three versions. Prices are approximate Australian dollars for single-unit
hobby quantities (AliExpress / eBay / Jaycar-style suppliers, Dec 2026);
they vary a lot. **Required** = the version will not work without it.

Common to all versions: native PlaneChat apps need none of this. This
hardware is only the optional ESP32 relay for web/Bluefy users, and one
relay serves everyone nearby.

ESP32 power draw (relay firmware, BLE advertising + a few connections):
roughly 60–120 mA average at 5 V (0.3–0.6 W), with short transmit peaks
of 300–500 mA. Every power option below is sized for those peaks.

---

## 1. Base version — USB powered

Print `shell.stl` + `lid.stl`. Case 76 × 98 × ~20.5 mm.

| # | Part | Qty | Spec | Approx. | Required | Where used |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | ESP32 DevKit board | 1 | ~55 × 28 mm, USB-C preferred, PCB antenna at one end | A$8–15 | Yes | The relay itself; slides onto case rails |
| 2 | MagSafe accessory ring | 1 | 56 mm OD / ~46 mm ID / ~1.2 mm thick, self-adhesive or plain | A$2–5 | Yes | Glued into phone-face pocket; attaches case to phone |
| 3 | Alignment magnet | 1 | ~14 × 5 × 1.5 mm bar/oval neodymium | A$1–2 | No | Slot below ring; stops case rotating on phone |
| 4 | USB-C cable | 1 | USB-C to USB-C or USB-A, data-capable for flashing | A$3–8 | Yes | Power + flashing firmware |
| 5 | USB power source | 1 | 5 V, ≥1 A (phone charger, power bank, laptop) | A$0–15 | Yes | Powers ESP32 through case USB-C cutout |
| 6 | Filament (PETG) | ~50 g | 1.75 mm PETG preferred, PLA for prototypes | A$2–4 | Yes | Printed shell + lid |
| 7 | Superglue or epoxy | 1 | Small tube | A$2–5 | Yes | Bonds MagSafe ring into pocket glue channels |
| 8 | External 2.4 GHz antenna + U.FL pigtail | 1 | Only for boards with U.FL/IPEX connector | A$3–6 | No | Routes through lid antenna channel; improves range |

**Total: A$26.17** MagSafe USB parts-consumed, shipping excluded (13 Dec 2026 final prices in [`ALIEXPRESS.md`](ALIEXPRESS.md); +A$19 charger if not owned).

---

## 2. MagSafe-powered version — powered by a MagSafe/Qi charger

Print `shell_magsafe_power.stl` + `lid_magsafe_power.stl` (deeper cavity,
receiver-coil pocket centred on the ring, wiring channel, regulator bay,
extra heat vents). Case 76 × 98 × ~24.5 mm.

**How it works:** the case snaps magnetically onto a MagSafe charger puck
(or sits on a Qi pad) and a Qi receiver coil inside the case harvests
that power for the ESP32. Important limits:

- It is powered **by the charger, not by the phone**. iPhones do not
  reverse-wireless-charge accessories, so this version does not run
  while stuck to the back of a phone — it runs on the puck/pad.
- It does **not charge the phone**. There is no pass-through charging.
- Generic Qi receiver modules deliver **5 V at up to ~1 A (5 W)** even
  on a 15 W MagSafe puck, because the module negotiates as a basic Qi
  receiver. That is still ~8× what the ESP32 relay needs.
- Alignment matters: coil centre must sit over the puck centre — the
  case pocket is centred on the MagSafe ring centre for exactly this.
- Heat: coil + regulator losses warm the case. Keep vents clear, use
  PETG (not PLA), and stop if it gets hot to the touch. Keep metal
  objects out of the coil area (foreign-object heating).

| # | Part | Qty | Spec | Approx. | Required | Where used |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | ESP32 DevKit board | 1 | ~55 × 28 mm, USB-C preferred | A$8–15 | Yes | Relay; powered via VIN/5 V pin in this version |
| 2 | Qi wireless receiver module | 1 | 5 V / 1 A output, coil ≤48 mm diameter, with ferrite backing, pre-wired output leads | A$4–9 | Yes | Coil sits in case coil pocket, ferrite side facing ESP32; converts puck field to 5 V |
| 3 | MagSafe accessory ring | 1 | 56 mm OD / ~46 mm ID / ~1.2 mm | A$2–5 | Yes | Phone-face pocket; aligns case (and coil) on MagSafe puck |
| 4 | Alignment magnet | 1 | ~14 × 5 × 1.5 mm | A$1–2 | No | Alignment slot; helps coil centring |
| 5 | MagSafe charger puck or Qi pad | 1 | Apple MagSafe (15 W) or any Qi pad ≥5 W, with its USB-C power supply ≥20 W for full MagSafe speed | A$15–65 | Yes | The actual power source |
| 6 | Hookup wire | ~20 cm | 26–28 AWG silicone, red/black | A$1 | Yes | Receiver 5 V output → ESP32 VIN + GND, through wiring channel |
| 7 | 470 µF electrolytic capacitor | 1 | ≥10 V, low-ESR preferred | A$0.50 | Recommended | Across 5 V/GND at ESP32; rides through ESP32 transmit peaks if receiver sags |
| 8 | Schottky diode (e.g. SS14) | 1 | 1 A | A$0.50 | Recommended | In series with receiver output if you also plug USB in, so the two 5 V sources cannot fight. Simpler: never connect both at once |
| 9 | Filament (PETG) | ~60 g | PETG required here for heat tolerance | A$2–4 | Yes | Printed shell + lid |
| 10 | Superglue or epoxy | 1 | Small tube | A$2–5 | Yes | Ring + coil retention (keep glue off coil windings) |
| 11 | Kapton tape | 1 roll | 10–20 mm | A$2–4 | Recommended | Insulates coil/regulator joints inside case |
| 12 | USB-C cable | 1 | Data-capable | A$3–8 | Yes (setup) | Flashing firmware before assembly |

Regulator note: most 5 V Qi receiver modules already include rectification
and 5 V regulation, so no separate regulator is needed — wire output
straight to VIN. If your module outputs raw/unregulated voltage instead,
add a buck regulator (e.g. MP1584 mini, set to 5.0 V, A$2–4) in the
regulator bay between receiver and ESP32. Never feed >5.5 V into VIN or
>3.6 V into the 3V3 pin.

**Total: A$42.04** plus the MagSafe puck/Qi pad if you don't
already own one (+A$67 puck +A$19 adapter = A$128.04).

### Assembly (differences from base)

1. Flash firmware over USB first; test the relay before sealing the case.
2. Glue the MagSafe ring into the phone-face pocket as per base version.
3. Seat the receiver coil in the internal coil pocket, ferrite backing
   facing the ESP32, centred on the ring centre.
4. Route receiver leads through the wiring channel to the regulator bay.
5. Solder red → ESP32 VIN, black → GND, capacitor across 5 V/GND
   (mind polarity). Insulate joints with Kapton tape.
6. Snap lid on, place case on MagSafe puck, confirm the relay advertises
   as **PlaneChat Relay** and the case is only mildly warm after 10 min.

---

## 3. Battery-powered version

Print `shell_battery.stl` + `lid_battery.stl` (thicker cavity, battery
bay, charger bay, switch slot, wiring channel). Case 76 × 98 × ~27.5 mm.

**Runtime estimate:** a 2,000 mAh LiPo stores ~7.4 Wh. At ~0.4 W average
relay draw and ~85% converter efficiency, expect roughly **12–16 hours**
per charge; a 1,000 mAh cell roughly 6–8 hours. Heavy use (many
connections) shortens this; idle advertising lengthens it.

**Safety (read before building):**

- Use a **protected** LiPo cell or a charger board with protection —
  never charge a bare cell without over-charge/over-discharge protection.
- Never puncture, bend, crush, or solder directly to a LiPo pouch.
  Use its pre-wired leads/JST connector.
- Charge only with the specified USB input, on a non-flammable surface,
  and stop using the cell if it swells, gets hot, or is damaged.
- Keep the cell away from the ESP32 antenna end and from sharp printed
  edges; pad it with foam tape so it cannot move or chafe.
- Follow airline rules for lithium batteries in cabin baggage; a DIY
  battery device may attract questions at security — be ready to explain
  and switch it off.

| # | Part | Qty | Spec | Approx. | Required | Where used |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | ESP32 DevKit board | 1 | ~55 × 28 mm, USB-C preferred | A$8–15 | Yes | Relay; powered via VIN/5 V pin |
| 2 | LiPo battery | 1 | 3.7 V, 1,000–2,000 mAh, max ~30 × 62 × 8 mm to fit bay (e.g. 503450 ≈1,000 mAh, 103450 ≈1,800–2,000 mAh), protected, JST-PH lead | A$8–18 | Yes | Battery bay, foam-padded |
| 3 | Charger + boost board | 1 | IP5306 module (USB-C in, 5 V/2 A boost out, battery gauge LEDs) **or** TP4056 USB-C charger/protection board + MT3608 boost set to 5.0 V | A$3–7 | Yes | Charger bay; charges cell and supplies regulated 5 V to ESP32 VIN. TP4056 alone outputs battery voltage — do not wire it straight to VIN/3V3 without the boost stage |
| 4 | Power switch | 1 | SPDT slide switch, panel-mount, ≥1 A (e.g. SS-12D00 style) | A$0.50–2 | Yes | Switch slot in right wall; between boost output and ESP32 VIN |
| 5 | MagSafe accessory ring | 1 | 56 mm OD / ~46 mm ID / ~1.2 mm | A$2–5 | Yes | Phone-face pocket |
| 6 | Alignment magnet | 1 | ~14 × 5 × 1.5 mm | A$1–2 | No | Alignment slot |
| 7 | JST-PH 2.0 pigtail | 1 | 2-pin, matching battery lead | A$0.50–1 | Recommended | Disconnectable battery connection to charger board |
| 8 | Hookup wire | ~20 cm | 26–28 AWG silicone, red/black | A$1 | Yes | Battery → charger → switch → ESP32 wiring channel |
| 9 | Foam tape | ~10 cm | 1–2 mm adhesive foam | A$1–2 | Yes | Pads battery in bay, stops movement/chafing |
| 10 | Fuel-gauge module (e.g. MAX17048) | 1 | I2C, 3.7 V LiPo | A$5–9 | No | Optional accurate % readout; IP5306 LEDs are usually enough |
| 11 | Filament (PETG) | ~65 g | PETG preferred | A$2–4 | Yes | Printed shell + lid |
| 12 | Superglue or epoxy | 1 | Small tube | A$2–5 | Yes | Ring retention |
| 13 | Kapton tape | 1 roll | 10–20 mm | A$2–4 | Recommended | Insulates joints; covers cell terminals |
| 14 | USB-C cable + 5 V supply | 1 | ≥1 A for charging | A$3–10 | Yes | Charges battery through charger board (align its USB-C with case cutout or charge with lid off) |

Wiring order: **LiPo → charger/boost board → switch → ESP32 VIN/GND**.
Never connect USB power to the ESP32 and the boost output at the same
time unless your board explicitly supports load-sharing.

**Total: A$40.09** MagSafe battery parts-consumed, shipping excluded.

### Assembly (differences from base)

1. Flash firmware over USB first; test the relay before assembly.
2. Glue the MagSafe ring in as per base version.
3. Foam-pad the battery bay, seat the cell, route its lead through the
   wiring channel. No sharp edges against the pouch.
4. Mount charger/boost board in the charger bay, switch in the wall slot.
5. Wire LiPo → charger → switch → VIN/GND. Check polarity twice before
   first switch-on; check 5.0 V at VIN with a multimeter if you have one.
6. Snap lid on, charge fully, confirm **PlaneChat Relay** advertises and
   nothing gets warm while charging or running.

---

## Which version?

| | Base USB | MagSafe-powered | Battery |
| --- | --- | --- | --- |
| Power source | USB cable | MagSafe puck / Qi pad | Internal LiPo |
| Runs stuck to phone | Yes (cable attached) | **No** — runs on puck | Yes, cable-free |
| Runtime | Unlimited | Unlimited on puck | ~6–16 h per charge |
| Thickness | ~20.5 mm | ~24.5 mm | ~27.5 mm |
| Extra cost vs base | — | +A$10–20 (+puck) | +A$15–30 |
| Difficulty | Easy | Medium (soldering, heat) | Medium (soldering, battery safety) |

All three are untested physical prototypes: board fit, magnet strength,
coil alignment, heat, and runtime need bench testing before relying on
them, especially on a flight.
