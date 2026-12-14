# [ESP32] PlaneChat ESP32 — Products

Labels: `[ESP32]` `[Relay]` `[MagSafe]` `[Plain]` `[MacBook]` `[USB-C]` `[Battery]`

Direct product links for the merged battery + USB-C design in
[`BOM.md`](BOM.md) (one basket per case; no separate USB-only or
battery-only build). Prices checked 13 Dec 2026, AUD, **shipping
excluded**. AliExpress prices converted at US$1 = A$1.53 plus 10% GST
collected at checkout; AU prices inc GST as listed. "Consumed" prices
are the pro-rata cost of the amount used from a pack — the
basket totals in [`BOM.md`](BOM.md) use consumed prices, so buying
every pack from scratch costs roughly A$20–25 more. Verify variant,
seller and checkout total before paying; `$1.09`-style new-shopper
teaser prices are never the real price. Rows marked **no direct link
found** had no direct product page in search results or the previous
research — search the exact product title given in Notes instead of
using a category or tracker page.

| Part | Cheapest legit product (direct link) | Price | Notes |
| --- | --- | --- | --- |
| ESP32-S3 DevKitC-1 board, dual USB-C, 44-pin | [AliExpress item 1005013033169318](https://www.aliexpress.com/item/1005013033169318.html) | A$10.77 allowance (exact price unverified) | Caspar-selected item. Select the **ESP32-S3 DevKitC-1 N8R2** or **N16R8** variant. Cases sized for ESP32-S3 DevKitC-1 N8R2/N16R8, 44-pin (22/side), 57.15 × 27.94 mm, pin rows 53.34 mm, 25.40 mm between rows, dual USB-C side by side at short end, soldered headers protruding below PCB into pin channels (9.5 mm clearance under PCB). Dual USB-C holes centred ±6.7 mm from board centre (UART + native USB/OTG). Measure USB centre spacing and header protrusion on arrival before printing; clones vary. |
| LiPo battery, 3.7 V ~1,100 mAh, protected, JST-PH | [Core Electronics Polymer Lithium Ion Battery 1000mAh](https://core-electronics.com.au/polymer-lithium-ion-battery-1000mah-38458.html) | A$8.65 | Buy in AU, not AliExpress (capacity/protection unverifiable, loose-cell air freight restricted; road transport only). Check dimensions against the case bay and JST polarity with a multimeter before connecting. Backorder at last check. |
| TP4056 charger + protection board, USB-C | [USB-C Li-ion charging module (AliExpress)](https://pl.aliexpress.com/item/1005009438702687.html) | A$0.56 | Price researched 13 Dec 2026 (US$0.33, 4.8 stars, 10K+ sold class listing); the direct item link is a USB-C charging module found verbatim in search results — only buy if the listing confirms the **Type-C + protection (2-in-1)** variant (DW01 + 8205, separate B+/B- and OUT+/OUT- pads). 1 A charge is ~1C for a 1,100 mAh cell. Never wire a TP4056 straight to VIN. |
| MT3608 boost module | [MT3608 boost converter, USB-C (AliExpress)](https://pl.aliexpress.com/item/1005011548818999.html) | A$1.40 | Price researched 13 Dec 2026 (US$0.83, 4.5 stars, 761 sold class listing); direct item link found verbatim in search results — confirm variant/price at checkout. Set output to **5.0 V** with a multimeter before connecting the ESP32. |
| Power switch, SS-12D00 SPDT slide | [20Pcs SS12D00 3Pin 1P2T mini slide switch (AliExpress)](https://www.aliexpress.us/item/3256805447103314.html?pdp_npi=6%40dis%21USD%211.71%211.61%21%21%211.71%211.61%21%402141149b17939808258981862e1030%2112000033823089887%21affd%21%21%21%211%210%21&aff_fcid=b198611107b54534ade07a796e2ae731-1795806984896-02522&aff_fsk&aff_platform=api-new-product-query&sk&aff_trace_key=b198611107b54534ade07a796e2ae731-1795806984896-02522&terminal_id=7ee2432c65f64079a986c85b6c7de613&afSmartRedirect=y&gatewayAdapt=glo2usa4itemAdapt&_randl_shipto=US) | A$0.10 consumed (A$2.00 20-pack) | Select handle length to suit the slot. Check the current rating against the relay peak (some listings rate only 6 V/200 mA; prefer a higher-rated variant). |
| MagSafe ring, 56 mm OD / ~46 mm ID (MagSafe case only) | [ESR MagSafe sticker ring, 2 pack (Amazon)](https://www.amazon.com/dp/B09BYRZFDR/ref=as_li_ss_tl) | A$3.53 allowance (cheaper Baseus-class ring; ESR 2-pack ~US$7.99-8.99) | Baseus magnetic sticker metal plate ring (US$2.10) is the priced allowance; ESR is the verified direct-link branded option. This is a **steel plate, not a magnet array** — it is attracted to the phone's magnets, hold is weaker, and at ~0.4–0.55 mm thick it sits loose in the 1.2 mm pocket, so glue/shim and test the hold. No verified true-magnet-array 56/46 x 1.2 mm retail listing was found.  |
| Screws M2 (MacBook shell cover, optional but in basket) | [M2-M6 metric screw assortment 250pcs (Amazon)](https://www.amazon.com/dp/B0914XRNL4/ref=hul_bs_m_esc_mc_one_cent_cat_nav) | A$0.50 consumed | Small M2 assortment pack. The snap lip works without screws. |
| USB-C wall charger, 20 W (optional, not in basket) | [USP 20W USB-C PD wall charger (AMT Electronics, AU plug)](https://www.amtelectronics.net.au/product/usp-20w-usb-c-pd-fast-wall-charger-white/) | A$19.00 | SAA certified. A$0 if you own a charger/power bank/laptop port. Never buy no-name AliExpress mains chargers. |
| External 2.4 GHz antenna + U.FL connector (optional, not in basket) | [2.4GHz mini flexible WiFi antenna with uFL connector 100mm (Little Bird Electronics)](https://littlebirdelectronics.com.au/products/2-4ghz-mini-flexible-wifi-antenna-with-ufl-connector-100mm) | A$5.45 listed (was A$1.96 allowance; out of stock at last check, not in basket) | Only for boards with a U.FL/IPEX connector (most DevKits are PCB-antenna only). Check RP-SMA vs SMA connector gender. |

Basket totals (parts-consumed, shipping excluded): MagSafe case
**A$25.01**, plain case **A$21.48**, MacBook Pro 2020 shell
**A$21.98** — see [`BOM.md`](BOM.md) for the per-case parts list.
All hardware is untested physical prototypes.

## Plane-allowed notes (checked 13 Dec 2026)

**Verdict: every remaining part/build is cabin-allowed, with the battery
conditions below. Nothing remaining needs to be removed for flying.**
Rules change and the operating airline + screening officer have the final
say — re-check before each trip.

- **LiPo battery: 3.7 V x 1.0 Ah = 3.7 Wh** (1,100 mAh version: 3.7 x 1.1 =
  **4.07 Wh**). Far under the 100 Wh no-approval limit (TSA/FAA, CASA,
  Qantas). **Carry-on only if spare/loose — never in checked baggage.**
  Installed in the relay: carry in cabin, switched **off**, switch protected
  from accidental activation. Protect loose terminals from short circuit
  (original pack / separate pouch / insulated terminals). Damaged, swollen
  or unlabelled cells: do not fly with them.
- **Do not charge it on board** and do not use it as a power bank in flight
  (Qantas/CASA power-bank rule; max 2 power banks per person, each <=100 Wh,
  carry-on within reach, never checked).
- **ESP32 / TP4056 / MT3608 / switch / screws / antenna:** plain electronics
  and fasteners, cabin-allowed. Keep the relay **off / Bluetooth off for
  takeoff and landing** and whenever crew direct; use Bluetooth in flight
  only if the airline allows it (flight mode rules win over PlaneChat).
- **MagSafe ring:** the listed ring is steel plate, not a magnet — no magnet
  issue.
- **Tools:** none in the basket. If carrying a screwdriver, TSA allows hand
  tools <=7 in (17.8 cm) assembled in carry-on; longer/power tools checked
  only. Soldering irons, cutters and blades: checked baggage or leave home.
- Sources: TSA lithium batteries https://www.tsa.gov/travel/security-screening/whatcanibring/items/lithium-batteries-100-watt-hours-or-less-device ;
  FAA https://www.faa.gov/hazmat/packsafe/airline-passengers-and-batteries ;
  CASA https://www.casa.gov.au/packright/search-items?page=3 ;
  Qantas https://www.qantas.com/en-vu/baggage/dangerous-goods/spare-batteries-and-powerbanks ;
  TSA screwdrivers https://www.tsa.gov/travel/security-screening/whatcanibring/items/screwdrivers-shorter-7-inches

## Product images

Representative same-module images where the exact AliExpress listing photo
could not be verified; exact-product images are labelled as such. No image
was fabricated.

<!-- product image removed: previous image was DevKitC-32, not S3 DevKitC-1; no verified S3 image URL -->

![LiPo 3.7V 1000mAh (exact Core Electronics product)](https://core-electronics.com.au/media/catalog/product/c/e/ce04377.jpg)

![TP4056 USB-C charger module with protection](https://ae-pic-a1.aliexpress-media.com/kf/S51ed5da8caed4eaf853ecb30e40e8d7fU.jpg)

![MT3608 USB-C boost converter](https://cdn.dsmcdn.com/mnresize/620/920/ty1630/prod/QC/20250201/08/e0cafede-72e0-36fa-a37c-ded7536f093f/1_org_zoom.jpg)

![2.4GHz mini flexible WiFi antenna uFL 100mm (exact Little Bird product)](https://d3j9qx8couj5an.cloudfront.net/4a604q25sxis16a4epnl1myteltk)

Switch, MagSafe ring, screws and wall charger: no verified
image URL from the product page/search, so none is shown rather than guessing.
