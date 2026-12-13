# Upgrade Finder

A standalone Auction House shopping tab for WoW Forever, interface 16001.

## In game

Install **Upgrade Finder** through [WowUp](https://wowup.io), or copy the `UpgradeFinder` directory to `_forever_/Interface/AddOns/` and load the addon. Visit an auctioneer, open **Upgrade Finder**, and click **Scan market**. The tab also opens with `/upgradefinder` at the Auction House. It works with the default UI and uses the shared Auction House tab library when another addon provides it.

The status line shows elapsed time while waiting for prices, then counts and percentages for each scan and comparison pass. The bar moves while the total is unknown. When the scan finishes, the line shows the upgrade count, elapsed time, and countdown to the next fresh scan. Orange text flags unavailable data or stale prices.

The tab fills the Auction House window. Scroll the results with the mouse wheel or drag the scrollbar. Column headings stay visible and the bottom-right footer shows the result count and scan details. Each row compares a listed variant against your equipped gear. Hover to see the item, the equipment it would displace, and the gain per gold. Click to open Blizzard’s Buy search by item name and check the available variants and current buyouts. Return to Upgrade Finder during the same auctioneer visit to resume at the same scroll position with the last item highlighted. Gear changes and new scans refresh comparisons even while you browse Buy.

- **Profile** selects a Forever leveling model for your character’s class, level, and active talent tree across levels 1–59. Spending or switching talents updates comparisons and shopping plans using existing prices. Click **Profile** to cycle and manually override when multiple profiles are available; switching talent loadouts restores automatic tracking. The tab shows when your class and level have no leveling profile.
- **Mages** and **Warlocks** automatically specialize school damage from their dominant talent tree (**Arcane**, **Fire**, or **Frost** for Mages; **Shadow** for Affliction/Demonology or **Fire** for Destruction Warlocks). Only matching school damage earns EP, while universal spell power keeps its full weight. Ties, unspent talents, or unavailable trait data keep all class schools active.
- **Gain** orders upgrades by equivalency points (EP) gained. The percentage is the gain divided by the equipped EP displaced. Empty and zero-score slots have no percentage baseline. **Value** orders them by improvement per gold.
- Enter gold and silver under **Shopping budget** to get the combination of purchases with the highest total EP gain your budget covers. Prices are added in copper. When two plans gain the same EP, the cheaper plan wins. Gain and Value change the display order. Clear both fields or set both amounts to zero to browse individual upgrades again.
- The [leveling profiles](UpgradeFinder/Profiles.lua) and [gear scorer](UpgradeFinder/Leveling.lua) compute smooth per-level weights across levels 1–59, separating physical and spell secondary ratings, main-hand and off-hand weapon DPS and speed, and school-specific vs. universal spell power across all classes.
- Ring and trinket comparisons consider both slots. A two-handed weapon must beat the combined score of the items it displaces. Unique-equipped limits and offhand eligibility constrain the replacement slot.

## Market data

**Auctionator is optional.** Opening the tab reuses a recent Auctionator full scan when its listings are still available. If Auctionator is already scanning, **Scan market** can join that request.

When there is no saved scan, or it is both stale and from a previous day, the tab can show **Auctionator estimates** from realm history newer than the saved scan’s day, up to a week old. These are last-seen prices, with one copy per item variant. The footer shows which days they come from. If they cover fewer than half as many items as the saved scan, for example early in the day before Auctionator has scanned, the tab keeps the saved prices instead and marks them stale. Known random suffixes use their own prices. Estimates never overwrite a saved scan or start a cooldown. Use **Scan market** for exact listings and second-copy prices. The integration reads Auctionator’s Forever database format (tested against the layout in version 359). If unavailable, the standalone scanner still works.

The scanner reads through the count returned by Forever’s auction snapshot API in batches and retains the cheapest buyout by full item link. For gear that can occupy two slots it also retains the second-cheapest listing, so a plan can buy two copies at the observed prices. Older saved scans can supply one copy per item link until a fresh scan records more listings. It checks the actual variant, level, and player eligibility before ranking. Listings with the same item ID, name, target slot and gain share a row at the lowest observed price. The scan considers every gear quality and every required level your character can equip.

Upgrades appear as the addon resolves listings and compares gear. As more prices arrive, the upgrades and plan already shown stay visible until a complete recheck replaces them. A **Provisional plan** uses the offers it can score so far and updates automatically. The footer shows the auction count and how many listings or gear comparisons are still pending.

The addon requests missing item data and rechecks pending listings and comparisons when the client reports updates. Timed retries back off to once every 30 seconds. Once rechecks stop recovering listings, client notifications no longer bring them forward. Item scores are remembered for the session, per character level and profile, so rechecks never wait again for item data that was already read. You can browse Buy while it works. If you leave the auctioneer, reopening Upgrade Finder resumes an unfinished scan when the same snapshot is still available. **Cancel scan** discards provisional results and restores saved prices.

Some listings never load. After the full backoff, if two rechecks in a row each recover under 1% of the waiting listings and no more than 5% of the snapshot’s auctions are missing, the scan finishes and is saved. The status line and footer report the unavailable auctions, and reopening the Auction House does not rescan them. Otherwise recovery runs through the snapshot’s 15-minute window. If more than 5% is still unavailable at expiry, the addon reports the gap and keeps the previous saved prices. Use **Scan market** for a fresh snapshot. Confirm current availability in the Buy tab before purchasing.

A slow snapshot stays pending until it arrives, you cancel, or you leave the auctioneer. With an active leveling profile, new prices replace the per-character saved prices after all relevant listings resolve or the scan settles as above, and all comparisons resolve. During the 15-minute snapshot window, Scan can recheck saved prices against current gear. Older prices are marked stale and remain visible while refreshing.

## Troubleshooting

Run `/upgradefinder log` anywhere to open the diagnostic history. Press Ctrl+A, then Ctrl+C to copy it. The log identifies each UI session and links scans to their gear comparisons and shopping plans. It records the addon and client versions, snapshot waits and retries, incomplete row counts, cancellations, outcomes, and Lua stack traces for failures.

Key events are kept for the last five sessions per character: scans and why they started, which prices were compared and how old they were, why Auctionator estimates were used or skipped, saves, large changes to the upgrade list, and errors. Routine progress lines are marked with `·` and only the newest 300 are kept, so a long scan cannot push older history out. Each scan that retries listings ends with a one-line recovery summary. The log holds at most 2,000 entries. WoW writes them to the character’s `SavedVariables/UpgradeFinder.lua` on `/reload` or logout.

## Browser preview, tests, and packaging

Open [preview/index.html](preview/index.html) in a browser to try the controls on sample listings. All preview assets are local. The game uses native frame textures, fonts, item icons, and tooltips.

From this directory, run `lua5.1 tests/run.lua` for simulated market and ranking checks, `lua5.1 tests/planner.lua` for budget optimization checks, and `luac5.1 -p UpgradeFinder/*.lua` for the client Lua syntax check.

Run `./scripts/package.sh` (or `./scripts/package.sh v0.4.2`) to build a WowUp Hub release archive in `dist/`. Pushing a `v*` tag triggers [.github/workflows/release.yml](.github/workflows/release.yml) to run the test suite and publish the packaged `.zip` to GitHub Releases. Screenshots placed in [.previews/](.previews/) on the tagged commit are picked up by the WowUp Hub.

## License

Upgrade Finder is licensed under the [MIT License](LICENSE).
