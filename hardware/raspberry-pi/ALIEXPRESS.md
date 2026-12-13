# PlaneChat Pi hardware research / BOM — AliExpress legitimacy check

Labels: `[Raspberry Pi] [AliExpress] [BOM]`


## Legit picks update — re-checked 13 Dec 2026 (evening EST)

Fresh search again returned category/aggregator pages, not clean direct
AliExpress item pages with seller+rating. **No item URL is invented**;
URLs copied verbatim from search results.

| Part | Verdict | Evidence (verbatim URL) |
|---|---|---|
| Pi Zero 2 W/WH board | ❌ **Buy in AU** — AliExpress US$22.30–32.50+ mixed genuine/kit/clone, overpriced. Pi Australia Zero 2 W A$32.75 (WH header version preferred), Core Electronics A$28.50. | https://piaustralia.com.au/products/raspberry-pi-zero-2-w?collection=weather-station |
| microSD 64GB A2 | ❌ Buy AU retailer — AliExpress cards notorious false capacity (forum report: 64GB card verified as 32GB, ~5 MB/s). | https://forums.raspberrypi.com/viewtopic.php?t=358803 |
| Heatsink / case+fan kit | ✅ Low risk AliExpress accessory — aluminium heatsink kit US$2.49, 304 sold; eParthub case+heatsink+dual fan US$3.20–27.50. Passive heatsink enough for relay; fan adds noise/power. | https://www.accio.com/plp/raspberry-pi-zero-2-w-aliexpress-price |
| GPIO header 2×20 | ✅ Low risk (~US$0.34–0.36) but skip by buying Zero 2 **WH** pre-soldered; AU Core Electronics A$1.50. | https://core-electronics.com.au/male-pin-header-2-54mm-2x20.html |
| Cables (micro-USB power/OTG, USB-C Pi4/5) | ✅ UGREEN/Baseus branded from official store only — UGREEN PD100W 4.9★, 50,000+ sold, ~US$4.95–5.92 real price. Zero needs micro-USB (power) + micro-USB OTG (data), mini-HDMI for debug. | https://www.aliexpress.com/w/wholesale-usb-c-to-usb-c.html |
| MagSafe ring | ⚠️ Cheap rings are steel plates, not magnet arrays (US$1.59, 5,000+ sold). Buy Baseus/Nillkin/ESR magnet-array, test hold/heat. | https://www.aliexpress.com/w/wholesale-macafe.html |
| UPS HAT / LiPo | ❌ Buy branded in AU (Waveshare UPS HAT (C) Core Electronics A$39.65, road-only battery shipping). No-name LiPo: no. Check airline rules. | https://core-electronics.com.au/waveshare-ups-hat-for-pi-zero.html |
| PSU | ⚠️ Official Pi PSU from AU reseller; clone "official" 27W at US$4 not credible. Zero = micro-USB 5V/2.5A; Pi 4 = USB-C 5.1V/3A; Pi 5 = 27W 5.1V/5A, AU plug. | https://www.raspberrypi.com/products/27w-power-supply/ |


Date of search: 13 Dec 2026 (EST, as given in task context)
Method: web search only. URLs below are copied verbatim from search results. No individual AliExpress item URL is invented. Where search only returned a wholesale/category page or an aggregator (Accio), that is stated — seller/rating/price are only given where the snippet actually showed them. Prices on AliExpress/Accio snippets are shown as `$` with no currency stated in the snippet; treat as USD unless marked AUD. Promo/new-shopper prices (e.g. $1.09 cables) are not the normal price.

## Headline warning — boards on AliExpress

AliExpress Raspberry Pi boards are often overpriced vs official resellers, and listings mix genuine boards, kits, Orange Pi / other SBC clones, and bare accessories under a "Raspberry Pi" title. One buying guide found in search says AliExpress is "the riskiest mainstream option" for Pi boards, pricing is "often at or above MSRP", shipping 2–6 weeks, no Foundation warranty through unauthorised channels, and SD cards there are "notorious for showing false capacities", while accessories/sensors can be good value: https://pcbsync.com/buy-from-amazon-ebay-or-aliexpress-raspberry-pi-buying-tips/

For Australia, official/approved resellers found in search are cheaper or comparable and legitimate:
- Pi Australia (described in snippet as "Official Raspberry Pi approved reseller in Australia"): Pi Zero 2 W $32.75 AUD in stock, Zero 2 WH $34.85 AUD in stock — https://piaustralia.com.au/collections/raspberry-pi-zero and https://piaustralia.com.au/products/raspberry-pi-zero-2-w
- Core Electronics: Pi Zero 2 W $28.50 AUD inc GST, backorder/lead time in snippet — https://core-electronics.com.au/raspberry-pi-zero-2-w-wireless.html
- Pi Australia Pi 4: 4GB $163.00 AUD in stock in snippet — https://piaustralia.com.au/collections/raspberry-pi-4

Recommendation for PlaneChat relay: buy the Pi itself (Zero 2 WH preferred — header pre-soldered, lowest power/size) from Pi Australia/Core Electronics; use AliExpress only for low-risk accessories (heatsink, header, MagSafe ring, cables) from branded/high-volume sellers, and avoid AliExpress microSD and no-name PSU/LiPo where possible.

## BOM table

| Part | Search evidence (seller / rating / price if shown) | URL (verbatim from search) | Legitimacy / notes |
|---|---|---|---|
| Raspberry Pi Zero 2 W / WH | Accio aggregator snippets: $20.80–24.63 (TRUEMAX ELECTRONICS CO., LIMITED, min 2), $22.30–32.50, $21.75–23.58, also $49.80–65 for some listings — wide spread = kit/clone/overprice risk. No single verified AliExpress seller+rating in snippet. | https://www.accio.com/plp/raspberry-pi-zero-2-w-aliexpress-price | ⚠️ Do not buy board here first choice. Compare $32.75 AUD / WH $34.85 AUD at Pi Australia above. If AliExpress: check it is not Orange Pi Zero 2W, check WH = header soldered, RP3A0/BCM2710A1, 512MB. |
| Raspberry Pi 4 Model B 4GB | AliExpress wholesale snippet: kit $125.49, board listing $256.09 (1 sold), $92.69, $397.39 — absurd spread. Accio: $53.50–291.80 (Shenzhen Geermax Tech Co., Limited, min 3), $54.80 (Shenzhen New Fly Technology, review 4.8 in Accio table). | https://www.aliexpress.com/w/wholesale-pi-4.html | ⚠️ Overpriced/mixed listings. Pi Australia snippet $163.00 AUD for 4GB is the legitimate benchmark: https://piaustralia.com.au/collections/raspberry-pi-4 . Pi 4 needs USB-C 5V/3A PSU, runs hotter than Zero. |
| Raspberry Pi 5 4GB | Accio: $59.80, MOQ 5, Shenzhen Yunfeiyue Electronics Co., Ltd., ★5.0, 10 sold; $25–187 Shenzhen Beswho, ★4.8; $97.90–168.50 Shenzhen Geermax, review 4.8. AliExpress article snippet embeds item https://www.aliexpress.com/item/1005009078619881.html titled "Raspberry Pi 5 Official Original Model Option Pi5 2GB / 4GB / 8GB / 16GB RAM" — no price/seller/rating in snippet, so unverified. | https://www.accio.com/wow/product-raspberry-aliexpress.html and https://www.aliexpress.com/s/wiki-ssr/article/pi5-4gb | ⚠️ Same board risk; MOQ>1 on the $59.80 listing. Pi 5 needs 5.1V/5A (27W) USB-C PD for full USB current and active cooling under load — heavier/hotter for a plane relay than Zero 2 W. Only choose if PlaneChat needs Pi 5 performance. |
| microSD 32–64GB, A1/A2, U3/V30 | AliExpress wholesale snippet: Samsung EVO Plus listing $23.95, 4.9, 313 sold (capacity variant unclear in snippet); SanDisk High Endurance $23.25, 4.9. Forum report: SanDisk Ultra A1 64GB from AliExpress $3.70, verification code showed 32GB, write ~5 MB/s — likely counterfeit/mislabelled. | https://www.aliexpress.com/w/wholesale-v30-speed-rating.html and https://forums.raspberrypi.com/viewtopic.php?t=358803 | ❌ Highest counterfeit risk in BOM. Buy SanDisk/Samsung/Kingston from AU retailer/official store; if AliExpress, only branded official store, then test full capacity + speed (f3/H2testw) before trusting. 64GB A2 is plenty; endurance/high-endurance preferred for logging. |
| USB-C PSU — Pi 5: 27W 5.1V/5A PD; Pi 4: 5.1V/3A; Zero 2 W: micro-USB 5V/2.5A (not USB-C) | Accio: official-style 27W listings $14.48, $4–12 range, BOXPUT 27W 5.1V/5A AU plug option named; Shenzhen Merryking 4.9 review in Accio table (MOQ 100, $2.99–3.59 wholesale). Official spec: 5.1V/5.0A, AU/NZ Type I option. | https://www.accio.com/plp/raspberry-pi-5-power-supply and https://www.raspberrypi.com/products/27w-power-supply/ | ⚠️ Clone "official" PSUs common; a $4 27W PSU is not credible as genuine. Buy official Pi PSU from AU reseller. Important: Zero 2 W is micro-USB powered, so a USB-C PSU only helps Pi 4/5 or charging a UPS HAT with Type-C input. Check AU plug, not US/EU + adapter. |
| Heatsink / fan | Accio: Zero 2W aluminium heatsink kit $2.49, review 4.8, MOQ 1; eParthub Zero 2 W case+heatsink+dual fan $3.20–27.50, review 4.8, MOQ 3; Official Pi 5 Active Cooler $7 in Accio table, review 4.9, MOQ 2. Official Pi 5 cooler is Pi 5-only, 5V via 4-pin fan header. | https://www.accio.com/plp/raspberry-pi-zero-2-w-cooling and https://www.raspberrypi.com/products/active-cooler/ | ✅ Low risk on AliExpress (passive metal). For Zero relay: small stick-on heatsink/case is enough, fan adds noise/power/failure. For Pi 5: official Active Cooler. Don't fit Pi 5 cooler to Zero/Pi 4. |
| GPIO header 2×20, 2.54mm | Accio: "#66022 2 x 20-Pin Male GPIO Header for Raspberry Pi Zero" $0.34–0.36, Shenzhen Chipskey Technology Co., Ltd., review 4.6, MOQ 1. Core Electronics AU: $1.50 AUD. | https://www.accio.com/plp/rpi-headers and https://core-electronics.com.au/male-pin-header-2-54mm-2x20.html | ✅ Low risk, but soldering a $0.35 header to a Zero is the fiddly bit — buying Zero 2 WH (pre-soldered) avoids it entirely. Hammer/press-fit headers exist (Pimoroni) per search snippet; no AliExpress price verified. |
| LiPo / UPS HAT for Pi Zero | No verified AliExpress item/seller/price in search results. Legitimate reference found: Waveshare UPS HAT (C), 803040 Li-po 1000mAh 3.7V included, 5V out, I2C (INA219), 65×30mm, pogo pins — needs soldered header; Core Electronics $39.65 AUD inc GST, backorder, road transport only (battery shipping restriction). Seengreat Pi Zero UPS HAT (A) similar spec, Type-C 5V input, ~1.8A out when full. | https://core-electronics.com.au/waveshare-ups-hat-for-pi-zero.html and https://seengreat.com/product/322/uninterruptible-power-supply-with-battery-monitoring-5v-1-8a-output-fo?srsltid=AfmBOoqfPmNOxh_i__xK4TennxpmwY-UE2HdgFFt98Z-kxUFp7lJoqq4 | ⚠️ Buy Waveshare/Seengreat branded, confirm battery included vs board-only, and expect LiPo shipping restrictions to AU / on a plane. 1000mAh is a graceful-shutdown / short-outage UPS, not all-flight power. Check airline rules before flying with LiPo. Do not buy no-name LiPo cells. |
| MagSafe ring (stick-on) | AliExpress article on Baseus magnetic sticker ring (no price/seller in snippet); AliDeals review of a universal ring: $3.31 USD, 4.7/5, 93.4% positive on AliExpress per that site. Accio wholesale rings $0.30–0.42 at MOQ 10–100 (Nillkin/Aiqi named). | https://www.aliexpress.com/s/wiki-ssr/article/magsafe-stickers-white and https://alideals.hamiz.net/review/universal-magnet-sticker-magnetic-adapter-ring-sui-review-1005010079925987-en | ✅ Low risk, but distinguish: passive metal plate (attracts MagSafe charger, adds no magnetism itself) vs N52 magnet-array ring (actually snaps). For mounting a Pi case to a MagSafe mount, you want the magnet-array type and to test hold strength + heat; alignment is critical. Branded Baseus/Nillkin/ESR preferred. |
| Cables — USB-C to USB-C (Pi 4/5 power/data), micro-USB + OTG + mini-HDMI (Zero) | AliExpress wholesale: UGREEN PD100W USB-C $1.09 promo, 4.9, 50,000+ sold; Baseus 100W USB-C $1.09 promo, 4.9, 100K+ sold — promo/new-shopper prices, normal price higher per other snippets ($4–9 range). Core Electronics micro-USB OTG host cable $4.80 AUD in stock. | https://www.aliexpress.com/w/wholesale-usb-c-to-usb-c.html and https://core-electronics.com.au/micro-usb-otg-host-cable-for-raspberry-pi-zero.html | ✅ Branded UGREEN/Baseus cables are the legitimate AliExpress buy; verify seller is the brand's official store (snippet didn't name seller). For Zero: need micro-USB power cable, micro-USB OTG adapter for USB peripherals, mini-HDMI only for setup/debug. Short, thick, data-capable cables; charge-only cables cause phantom faults. |

## Suggested PlaneChat BOM (minimal, legitimate)

1. Pi Zero 2 WH from Pi Australia ($34.85 AUD snippet) — or Pi 5 4GB only if performance requires it, accepting 27W PSU + active cooler.
2. 64GB A2 microSD from AU retailer (not AliExpress), plus a spare imaged card.
3. Official PSU matching board (Zero: micro-USB 5V/2.5A; Pi 4: USB-C 5.1V/3A; Pi 5: USB-C 27W 5.1V/5A), AU plug.
4. Zero: passive heatsink/case from AliExpress or AU; Pi 5: official Active Cooler.
5. GPIO header only if bare Zero 2 W (skip if WH).
6. Waveshare UPS HAT (C) if graceful shutdown needed — AU source, road-only battery shipping, check flight rules.
7. MagSafe magnet-array ring (Baseus/Nillkin/ESR) if case-mounting is in design; test hold/heat.
8. Branded short cables: UGREEN/Baseus USB-C (Pi 4/5) or micro-USB + OTG (Zero), mini-HDMI for debug.

## Gaps / unverified

- Search did not return clean individual AliExpress item pages with seller+rating for most parts — mostly wholesale category pages and Accio aggregator snippets. No seller/rating was invented to fill this.
- The one embedded AliExpress item URL (Pi 5, above) had no price/seller/rating in the snippet; verify live before any purchase.
- All prices/stock are search-snippet snapshots (some crawled days–weeks ago) and must be rechecked live, in AUD, including shipping/GST, before buying.
- No repo files were edited.
