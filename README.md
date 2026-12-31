# Upgrade Finder

Find the best leveling gear upgrades on the Auction House—and plan the strongest combo for your budget—right inside the Auction House for WoW Forever (interface 16001).

## Getting started

Install **Upgrade Finder** via [WowUp](https://wowup.io), or copy the `UpgradeFinder` folder into `_forever_/Interface/AddOns/`. Visit any auctioneer, click the **Upgrade Finder** button above the top-right edge of the Auction House window (or type `/upgradefinder`), and click **Scan market**. It works out of the box with Blizzard’s default UI and stays clear of the Auction House bottom tab bar (including Auctionator’s tabs). With **ElvUI** (and **WindTools**), the finder follows ElvUI’s Auction House skin setting and matches its style.

## How it works

- **Live scan progress:** One progress bar moves through three steps: scanning the Auction House, checking for upgrades, and finishing up. The list stays still while you browse: it fills in once when the first full comparison is ready, and updates once more when everything has loaded. When finished, the status line shows how many were found, how long it took, and when a fresh scan is ready. Orange text alerts you if prices are outdated, and the footer notes any auctions the game didn’t load. Click the footer or the **Fresh scan** timer for a plain explanation. Blizzard limits full scans to about one every 15 minutes; clicking **Scan market** sooner reuses the last download.
- **Browse & compare:** Hover any item to see what it replaces, its upgrade score, percentage gain, and cost per point of score. **Left-click** to jump straight to Blizzard’s **Buy** tab pre-filled with that item’s name, **Shift-click** to link it in chat, **Ctrl-click** to preview it in the Dressing Room, or **Right-click** to hide it for this visit (with a one-click **Restore** button). When you switch back from **Buy** during the same visit, your scroll position and selected item stay right where you left them—and any gear you equip updates the list automatically.
- **Buying:** Click an item, then buy it out on the **Buy** tab. Once the server confirms, Upgrade Finder comes back on its own, takes the price off your budget, and names the next item in your plan. The item counts as worn until you equip it, even across visits and `/reload`. **Bought** lists what you haven't equipped yet; click it to remove something you resold or won't use. Plain bids and failed purchases change nothing.
- **Weapon setup:** **Weapons** limits results to one-hand + shield, one-handed, two-handed, or any weapon. **Auto** uses one-hand + shield for Protection and any weapon for everyone else, and each profile remembers its own choice. Worn weapons that don't fit your choice count as an empty slot.
- **Filter & search:** Narrow the list by slot category (**Weapons**, **Armor**, **Jewelry & Trinkets**) or individual gear slot, or type in the search box to filter by item name.
- **Character profiles & goals:** **Profile** automatically matches your class, level (1–60), active talent tree, and key scaling talents (with cap-aware marginal weights). Click **Profile** to choose a spec manually, return to **Auto (from talents)**, or switch your **Goal** between **Auto (by level)**, **Solo & Questing**, and **Dungeon & Raid (boss caps)**.
- **Balanced stats toggle:** Check **Balanced stats** to trade pure glass-cannon throughput for smoother leveling with class-specific niceties (Intellect, in-combat Spirit regen, Stamina, MP5, and wand DPS for Mages; Spirit/HP5 health regen and Mail/Plate Armor for Warriors; Stamina/Spirit Life Tap sustain for Warlocks; Spirit Tap and wanding for Priests; shift-heal Spirit/Int for Feral Druids; mana/armor sustain for Paladins, Shamans, and Hunters; Stamina/Parry/Spirit recovery for Rogues). Hover the checkbox to see the exact focus for your active class and spec (and a reminder if it is still enabled alongside Dungeon & Raid caps).
- **Mage & Warlock school specialization:** Mages (**Arcane**, **Fire**, **Frost**, plus hybrid splits like **Arcane/Fire**) and Warlocks (**Shadow** for Affliction/Demonology, **Fire** for Destruction) weight school-specific spell damage and per-spec secondary stats based on their talent investment, while keeping universal spell power at full value. Ties, unspent talents, and pre-20 Arcane dips keep all class schools active.
- **Sorting:** Toggle between **Top gain** (largest upgrade score first) and **Best value** (most upgrade score per gold spent), or click any column heading (**Item**, **Replaces**, **Score**, **Upgrade**, **Buyout**, **Cost/pt**) to sort ascending or descending. The **Upgrade** percentage compares the item’s gain against the gear it replaces (empty or zero-score slots show `—`). **Cost/pt** is the buyout divided by the upgrade score, so lower is better.
- **Budget planner:** Enter any amount of gold and silver under **Budget** to find the combination of upgrades that gives the highest total score without going over budget. Ties go to the cheaper plan, and hiding an item with right-click immediately replans around it. Spending the whole budget keeps the plan open. Click **Clear** (or set both amounts to `0`) to browse individual upgrades again.
- **Smart slot rules:** Rings and trinkets compare against both slots, two-handed weapons must beat both equipped hands combined, worn enchants are stripped so comparisons stay base-to-base, active set-bonus breaks/activations and On-Use stat trinkets are accounted for, and unique-equipped limits and dual-wield/offhand eligibility are respected automatically. See [Profiles.lua](UpgradeFinder/Profiles.lua) and [Leveling.lua](UpgradeFinder/Leveling.lua) for the per-level stat weights.

## Market data & Auctionator

**Auctionator is optional.** If you use Auctionator, Upgrade Finder can reuse a recent Auctionator full scan or join one already in progress when you click **Scan market**.

If you don’t have a saved scan—or your saved scan is outdated and from an earlier day—Upgrade Finder can display **Auctionator estimates** from realm history up to 7 days old (as long as they cover at least half as many items as your saved scan). Estimates never overwrite your saved scan or trigger a cooldown; click **Scan market** anytime for exact live listings and two-copy ring/trinket pricing.

While a scan runs, you can browse the first full set of upgrades and a **Draft plan**, and both update once more when the scan finishes. You can use the other Auction House tabs while it finishes (a chat message tells you when it’s done), play a round of **Flappy Gryphon** in the finder (click or press Space to flap, grab coins and earn medals), or click **Cancel scan** to discard in-progress results and restore your previous saved prices.

If some auction listings fail to load from the server, Upgrade Finder retries automatically with backoff. Once retries stall with 5% or fewer auctions missing, the scan finishes and saves, noting how many auctions couldn’t load. Items whose details never load are skipped the same way, and later comparisons in the same session try them once without waiting. If more than 5% remain missing when the 15-minute snapshot expires, your previous saved prices are kept intact. Always double-check live buyouts on the **Buy** tab before purchasing.

## Troubleshooting

Type `/upgradefinder log` anywhere (even away from the Auction House) to open the diagnostic log, then press **Ctrl+A** and **Ctrl+C** to copy it for bug reports. The log keeps key events from your last five sessions (up to 2,000 entries total, with routine progress capped at 300 lines) and is saved per character in `SavedVariables/UpgradeFinder.lua` on `/reload` or logout.

## Browser preview, tests, and packaging

Open [preview/index.html](preview/index.html) in a browser to try the controls on sample listings. All preview assets are local. The game uses native frame textures, fonts, item icons, and tooltips.

From this directory, run `lua5.1 tests/run.lua` for simulated market and ranking checks, `lua5.1 tests/planner.lua` for budget optimization checks, `lua5.1 tests/bench.lua` to time comparisons on a synthetic market, and `luac5.1 -p UpgradeFinder/*.lua` for the client Lua syntax check.

Run `./scripts/package.sh` (or `./scripts/package.sh v0.4.2`) to build a WowUp Hub release archive in `dist/`. Pushing a `v*` tag triggers [.github/workflows/release.yml](.github/workflows/release.yml) to run the test suite and publish the packaged `.zip` to GitHub Releases. Screenshots placed in [.previews/](.previews/) on the tagged commit are picked up by the WowUp Hub.

## License

Upgrade Finder is licensed under the [MIT License](LICENSE).
