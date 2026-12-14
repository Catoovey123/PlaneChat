# [ESP32] PlaneChat ESP32 — Products

Labels: `[ESP32]` `[Relay]` `[MagSafe]` `[Plain]` `[MacBook]` `[USB-C]` `[Battery]`

Direct product links for the merged battery + USB-C design in
[`BOM.md`](BOM.md) (one basket per case; no separate USB-only or
battery-only build). Prices checked 13 Dec 2026, AUD, **shipping
excluded**. AliExpress prices converted at US$1 = A$1.53 plus 10% GST
collected at checkout; AU prices inc GST as listed. "Consumed" prices
are the pro-rata cost of the amount used from a pack/spool/tube — the
basket totals in [`BOM.md`](BOM.md) use consumed prices, so buying
every pack from scratch costs roughly A$20–25 more. Verify variant,
seller and checkout total before paying; `$1.09`-style new-shopper
teaser prices are never the real price. Rows marked **no direct link
found** had no direct product page in search results or the previous
research — search the exact product title given in Notes instead of
using a category or tracker page.

| Part | Cheapest legit product (direct link) | Price | Notes |
| --- | --- | --- | --- |
| ESP32 DevKit board, USB-C | [ESP32 DevKitC-32D (AliExpress)](https://pl.aliexpress.com/item/1005007963451549.html) | A$10.77 | Price researched 13 Dec 2026 for the Stone's Store DevKitC-32 CP2102 listing (US$6.40, Choice, 98.0% positive, 4,092+ sold); the direct item link is a DevKitC-32D listing found verbatim in search results, so confirm the Type-C 38-pin variant and price at checkout. Measure the board against the case rails (38-pin is longer than 30-pin). Buy a spare. |
| USB-C data cable | **No direct link found** | A$7.54 | UGREEN PD100W USB-C to USB-C (US$4.48), Ugreen Official Store on AliExpress only (counterfeits exist); select 0.5–1 m. Must be data-capable for flashing, not charge-only. Search the exact title on AliExpress. |
| LiPo battery, 3.7 V ~1,100 mAh, protected, JST-PH | [Core Electronics Polymer Lithium Ion Battery 1000mAh](https://core-electronics.com.au/polymer-lithium-ion-battery-1000mah-38458.html) | A$8.65 | Buy in AU, not AliExpress (capacity/protection unverifiable, loose-cell air freight restricted; road transport only). Check dimensions against the case bay and JST polarity with a multimeter before connecting. Backorder at last check. |
| TP4056 charger + protection board, USB-C | [USB-C Li-ion charging module (AliExpress)](https://pl.aliexpress.com/item/1005009438702687.html) | A$0.56 | Price researched 13 Dec 2026 (US$0.33, 4.8 stars, 10K+ sold class listing); the direct item link is a USB-C charging module found verbatim in search results — only buy if the listing confirms the **Type-C + protection (2-in-1)** variant (DW01 + 8205, separate B+/B- and OUT+/OUT- pads). 1 A charge is ~1C for a 1,100 mAh cell. Never wire a TP4056 straight to VIN. |
| MT3608 boost module | [MT3608 boost converter, USB-C (AliExpress)](https://pl.aliexpress.com/item/1005011548818999.html) | A$1.40 | Price researched 13 Dec 2026 (US$0.83, 4.5 stars, 761 sold class listing); direct item link found verbatim in search results — confirm variant/price at checkout. Set output to **5.0 V** with a multimeter before connecting the ESP32. |
| Power switch, SS-12D00 SPDT slide | **No direct link found** | A$0.10 consumed (A$2.00 20-pack) | Search AliExpress for "20pcs SS12D00G3 slide switch". Check the current rating against the relay peak (some listings rate only 6 V/200 mA; prefer a higher-rated variant). |
| MagSafe ring, 56 mm OD / ~46 mm ID (MagSafe case only) | **No direct link found** | A$3.53 | Baseus magnetic sticker metal plate ring (US$2.10). This is a **steel plate, not a magnet array** — it is attracted to the phone's magnets, hold is weaker, and at ~0.4–0.55 mm thick it sits loose in the 1.2 mm pocket, so glue/shim and test the hold. No verified true-magnet-array 56/46 x 1.2 mm retail listing was found. Search the exact title on AliExpress. |
| Alignment magnet, ~14 x 5 x 1.5 mm (MagSafe case, optional but in basket) | **No direct link found** | A$1.68 allowance | No verified exact-size retail listing found; buy a small neodymium bar pack (15 x 5 x 1.5 or 15 x 5 x 2 mm) and adjust the slot. Test polarity against the phone before gluing. |
| PETG filament, 1.75 mm | [SUNLU PETG filament 1 kg (official store)](http://store.sunlu.com/products/over-6kg-bundle-sale-petg-3d-printer-filament-1-75mm-1kg-roll?_pos=2&_sid=012fcd771&_ss=r) | A$0.85 consumed (~65 g at A$13.00/kg) | Select "Ship to Australia" and a single 1 kg spool; bulk pricing on that page was US$10.49/kg. Consumed price uses the researched AU eSUN PETG price of A$13.00/kg. Dry PETG before printing. |
| Superglue/epoxy (MagSafe case only) | **No direct link found** | A$2.00 consumed (A$9.95 pack) | Loctite Super Glue All Plastics 2 g + activator, AU retail. A$0 if you already own a small CA/epoxy tube. |
| JST-PH 2.0 pigtail, 2-pin | **No direct link found** | A$1.01 | Search AliExpress for "JST PH 2.0 pigtail 2 pin". Check polarity against the battery before connecting. |
| Hookup wire, 26–28 AWG silicone | **No direct link found** | A$0.50 consumed | Small red/black silicone wire set; combine with the AliExpress basket. |
| Foam tape, 1–2 mm | **No direct link found** | A$0.50 consumed | Double-sided foam sheet/tape, Bunnings/Jaycar class; pads the cell in its bay. |
| Kapton (polyimide) tape, 10–20 mm | **No direct link found** | A$1.00 consumed | Insulates joints and cell terminals; add to an AU maker order to avoid separate shipping. |
| Screws M2 (MacBook shell cover, optional but in basket) | **No direct link found** | A$0.50 consumed | Small M2 assortment pack. The snap lip works without screws. |
| USB-C wall charger, 20 W (optional, not in basket) | [USP 20W USB-C PD wall charger (AMT Electronics, AU plug)](https://www.amtelectronics.net.au/product/usp-20w-usb-c-pd-fast-wall-charger-white/) | A$19.00 | SAA certified. A$0 if you own a charger/power bank/laptop port. Never buy no-name AliExpress mains chargers. |
| Fuel gauge MAX17048 (optional, not in basket) | [Adafruit MAX17048 LiPoly fuel gauge (Core Electronics)](https://core-electronics.com.au/adafruit-max17048-lipoly-liion-fuel-gauge-and-battery-monitor-stemma-jst-ph-qt-qwiic.html) | A$11.70 | Accurate battery % readout over I2C. |
| External 2.4 GHz antenna + U.FL pigtail (optional, not in basket) | **No direct link found** | A$1.96 | Only for boards with a U.FL/IPEX connector (most DevKits are PCB-antenna only). Check RP-SMA vs SMA connector gender. |

Basket totals (parts-consumed, shipping excluded): MagSafe case
**A$40.09**, plain case **A$32.88**, MacBook Pro 2020 shell
**A$33.38** — see [`BOM.md`](BOM.md) for the per-case parts list.
All hardware is untested physical prototypes.
