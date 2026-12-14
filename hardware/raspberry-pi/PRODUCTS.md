# [Raspberry Pi] PlaneChat Raspberry Pi — Products

Labels: `[Raspberry Pi]` `[Relay]` `[Pi Zero]` `[Pi 4/5]` `[MagSafe]` `[Plain]` `[PC]`

Direct product links for the merged battery + USB design in
[`BOM.md`](BOM.md) (one basket per case; the Pi Zero build includes
the UPS HAT battery and the official USB power supply). Prices
checked 13 Dec 2026, AUD, **shipping excluded**. AliExpress prices
converted at US$1 = A$1.53 plus 10% GST collected at checkout; AU
prices inc GST as listed. "Consumed" prices are the pro-rata cost of
the amount used from a pack — the basket totals in
[`BOM.md`](BOM.md) use consumed prices. Buy the Pi, microSD and UPS
in AU from an official reseller: AliExpress boards are
overpriced/clone-mixed and AliExpress microSD cards have documented
false capacities. Verify variant, seller and checkout total before
paying. Rows marked **no direct link found** had no direct product
page in search results or the previous research — search the exact
product title given in Notes instead of using a category or tracker
page.

| Part | Cheapest legit product (direct link) | Price | Notes |
| --- | --- | --- | --- |
| Raspberry Pi Zero 2 WH | [Raspberry Pi Zero 2 WH with soldered headers (Little Bird Electronics)](https://littlebirdelectronics.com.au/products/raspberry-pi-zero-2-wh-with-soldered-headers-2) | A$34.85 | Official AU reseller, header pre-soldered (needed for the UPS HAT pogo pins), in stock at last check. Not AliExpress. |
| microSD card, 64 GB A2 | [SanDisk Extreme GO 64GB microSD UHS-I (Harvey Norman)](https://www.harveynorman.com.au/sandisk-extreme-go-64gb-microsd-uhs-i-memory-card.html) | A$55.00 | U3/V30/A2 explicit. AU retailer only — not AliExpress (false-capacity counterfeits). Pickup may be free. A spare imaged card is +A$55. |
| UPS HAT with battery, Pi Zero (battery for the merged design) | [Waveshare UPS HAT for Pi Zero (Core Electronics)](https://core-electronics.com.au/waveshare-ups-hat-for-pi-zero.html) | A$39.65 | 1,000 mAh class, I2C battery monitoring, graceful shutdown on power loss. Confirm the battery is included before paying. Road transport only; check airline rules before flying with it. Fit inside the printed Zero cases is untested (see [`BOM.md`](BOM.md)). |
| Power supply, Pi Zero (official micro-USB 5.1 V/2.5 A, AU plug) | [Official Raspberry Pi 12.5W Micro USB Power Supply (Core Electronics)](https://core-electronics.com.au/official-raspberry-pi-12-5w-micro-usb-power-supply.html) | A$13.79 | Cable attached, so no separate power cable is needed. Weak supplies cause phantom faults. Follow the UPS HAT instructions for charging. |
| Heatsink, Pi Zero | [Aluminium Heatsink Case for Raspberry Pi Zero / Zero 2 W (Core Electronics)](https://core-electronics.com.au/aluminium-heatsink-case-for-raspberry-pi-zero-zero-w-zero-2-w.html) | A$4.19 allowance for a plain heatsink kit; linked AU heatsink-case is A$17.10 and is a case, not a plain heatsink | Passive is enough; skip fan kits. The linked case (65 x 30 x 14 mm, conductive metal) may not fit inside the printed case/UPS stack — check height/fit before buying it instead of a plain heatsink. Basket keeps the A$4.19 plain-heatsink allowance. |
| MagSafe ring, 56 mm (Zero MagSafe case only) | [ESR MagSafe sticker ring, 2 pack (Amazon)](https://www.amazon.com/dp/B09BYRZFDR/ref=as_li_ss_tl) | A$3.53 allowance (cheaper Baseus-class ring; ESR 2-pack ~US$7.99-8.99) | Baseus magnetic sticker metal plate ring (US$2.10) is the priced allowance; ESR is the verified direct-link branded option. This is a **steel plate, not a magnet array** — glue/shim in the ring pocket and test hold and heat. No verified true-magnet-array retail listing was found.  |
| Screws M2.5 (Zero/PC board) + M3 (PC lid) | [M2-M6 metric screw assortment 250pcs (Amazon)](https://www.amazon.com/dp/B0914XRNL4/ref=hul_bs_m_esc_mc_one_cent_cat_nav) | A$0.50 consumed | Small assortment pack, self-tapping into printed bosses. |
| Raspberry Pi 4 Model B 4 GB (PC case) | [Raspberry Pi 4 Model B 4GB (Core Electronics)](https://core-electronics.com.au/raspberry-pi-4-model-b-4gb.html) | A$162.20 | Official AU reseller, in stock at last check. Not AliExpress. |
| Raspberry Pi 5 4 GB (PC case variant) | [Raspberry Pi 5 Model B 4GB (Core Electronics)](https://core-electronics.com.au/raspberry-pi-5-model-b-4gb.html) | A$178.42 | Official AU reseller, in stock at last check. Cheaper RAM: Pi 5 2 GB A$125.52 (relay likely fine, but the BOM spec is 4 GB). |
| Power supply, Pi 4 (official USB-C 5.1 V/3 A, AU plug) | [Raspberry Pi 4 Power Supply (Official) USB-C 5.1V 15.3W White (Core Electronics)](https://core-electronics.com.au/raspberry-pi-4-official-power-supply-usb-c-5v-15w-white.html) | A$11.90 | Cable attached, so no separate USB-C cable is needed. |
| Power supply, Pi 5 (official USB-C 27 W 5.1 V/5 A, AU plug) | [Raspberry Pi 5 White Power Supply (Official) USB-C PD 5.1V 27W (Core Electronics)](https://core-electronics.com.au/raspberry-pi-5-power-supply-usb-c-pd-27w-white.html.md) | A$21.07 | Cable attached. Clone "official" 27 W supplies at ~US$4 on AliExpress are not credible. |
| Heatsink, Pi 4 (PC case) | [Large Heatsink for Raspberry Pi 4 (Core Electronics)](https://core-electronics.com.au/large-heatsink-for-raspberry-pi-4.html) | A$2.30 | 40 x 30 x 5 mm. Check case cavity height. |
| Active Cooler, Pi 5 (PC case variant) | [Raspberry Pi 5 Active Cooler (Core Electronics)](https://core-electronics.com.au/raspberry-pi-5-active-cooler.html) | A$8.80 | Pi 5 only — does not fit Zero/Pi 4. |

Basket totals (parts-consumed, shipping excluded): Pi Zero MagSafe
**A$151.51**, Pi Zero plain **A$147.98**, Pi PC (Pi 4 4 GB)
**A$231.90**, Pi PC variant (Pi 5 4 GB) **A$263.79** — see
[`BOM.md`](BOM.md) for the per-case parts list. All hardware is
untested physical prototypes.

## Plane-allowed notes (checked 13 Dec 2026)

**Verdict: every remaining part/build is cabin-allowed, with the battery
conditions below. Nothing remaining needs to be removed for flying.**
Rules change and the operating airline + screening officer have the final
say — re-check before each trip.

- **UPS HAT battery (~1,000 mAh class): 3.7 V x 1.0 Ah = ~3.7 Wh** — verify the printed Wh/mAh on your exact HAT/cell before flying. Far under the 100 Wh no-approval limit (TSA/FAA, CASA,
  Qantas). **Carry-on only if spare/loose — never in checked baggage.**
  Installed in the relay: carry in cabin, switched **off**, switch protected
  from accidental activation. Protect loose terminals from short circuit
  (original pack / separate pouch / insulated terminals). Damaged, swollen
  or unlabelled cells: do not fly with them.
- **Do not charge it on board** and do not use it as a power bank in flight
  (Qantas/CASA power-bank rule; max 2 power banks per person, each <=100 Wh,
  carry-on within reach, never checked).
- **Pi Zero / Pi 4 / Pi 5, microSD, heatsink, screws, official power supplies:** plain electronics
  and fasteners, cabin-allowed. Keep the relay **off / Bluetooth off for
  takeoff and landing** and whenever crew direct; use Bluetooth in flight
  only if the airline allows it (flight mode rules win over PlaneChat).
- **MagSafe ring:** the listed ring is steel plate, not a magnet — no magnet
  issue. Small hobby magnets, if fitted, are cabin-allowed; keep them fitted/shielded in the case, away from cards/drives.
  Only large/industrial magnetised material over the FAA/IATA field limit
  (0.00525 gauss at 15 ft / 7 ft) is regulated — this build is nowhere near.
- **Tools:** none in the basket. If carrying a screwdriver, TSA allows hand
  tools <=7 in (17.8 cm) assembled in carry-on; longer/power tools checked
  only. Soldering irons, cutters and blades: checked baggage or leave home.
- Sources: TSA lithium batteries https://www.tsa.gov/travel/security-screening/whatcanibring/items/lithium-batteries-100-watt-hours-or-less-device ;
  FAA https://www.faa.gov/hazmat/packsafe/airline-passengers-and-batteries ;
  CASA https://www.casa.gov.au/packright/search-items?page=3 ;
  Qantas https://www.qantas.com/en-vu/baggage/dangerous-goods/spare-batteries-and-powerbanks ;
  TSA screwdrivers https://www.tsa.gov/travel/security-screening/whatcanibring/items/screwdrivers-shorter-7-inches

- **Pi PC battery/UPS bay:** only fly with a UPS battery whose printed rating is <=100 Wh (calculate Wh = V x Ah if only mAh is printed); spare/loose UPS batteries are carry-on only, never checked. Mains-only Pi PC build has no battery restriction.

## Product images

![Raspberry Pi Zero 2 W](https://core-electronics.com.au/media/catalog/product/r/a/raspberry-pi-zero-2-w.png)

![Waveshare UPS HAT for Pi Zero](https://botland.store/img/art/inne/19717_4.jpg)

![SanDisk Extreme 64GB microSD](https://www.samys.com/images/product/main/S-051488x1000.jpg)

![Raspberry Pi 4 Model B](https://th-test-11.slatic.net/p/e94ab7fb2a459cb2745c91a39913cac0.jpg)

Other parts: no verified product-page image URL was returned, so none is
shown rather than guessing or using unrelated guide images.
