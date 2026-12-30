'use strict';

// Sample level-31 mage equipment and listings (Intellect, Stamina, Spirit, Spell Power).
const baseListings = [
  ['Emberglass Focus', 'Off hand', 84.50, 'epic', '✧', 4, 3, 11, 6],
  ['Mistweave Mantle', 'Shoulders', 42, 'rare', '❖', 8, 1, 7, 4],
  ['Cinderbound Scepter', 'Main hand', 114, 'epic', '⚒', 5, 2, 7, 14],
  ['Duskmoth Signet', 'Ring 1', 31.75, 'rare', '◈', 4, 3, 6, 4],
  ['Silverleaf Vestments', 'Chest', 56.25, 'rare', '❖', 6, 3, 3, 8],
  ['Frostwrath Mantle', 'Shoulders', 36, 'rare', '❖', 0, 0, 0, 18],
  ['Whisperglass Pendant', 'Neck', 23, 'rare', '◇', 4, 2, 3, 3],
  ['Lanternkeeper’s Loop', 'Ring 2', 18.50, 'rare', '◈', 2, 1, 4, 2],
  ['Moonlit Thread Slippers', 'Feet', 12.75, 'rare', '♜', 2, 1, 3, 2],
  ['Ashcourt Trousers', 'Legs', 6, 'rare', '❖', 2, 2, 2, 2],
  ['Linen Cowl of Dawn', 'Head', 25, 'rare', '❖', 4, 1, 1, 5],
  ['Brackenleaf Belt', 'Waist', 18.50, 'rare', '✧', 2, 3, 1, 2],
  ['Emberwoven Wraps', 'Wrists', 10, 'rare', '♜', 2, 2, 1, 1],
  ['Gleamthread Cloak', 'Back', 21.75, 'rare', '❖', 1, 2, 1, 2],
  ['Moonstone Gloves', 'Hands', 4, 'rare', '◈', 1, 1, 1, 1],
  ['Quarry Token', 'Trinket 1', 13.75, 'rare', '✥', 1, 0, 1, 4],
  ['Engraved Bone Ring', 'Ring 1', 5.25, 'rare', '◈', 0, 1, 1, 2],
  ['Snowbloom Pendant', 'Neck', 17, 'rare', '◇', 0, 0, 1, 5],
  ['Archivist’s Cord', 'Waist', 0.50, 'rare', '✧', 1, 0, 0, 2],
];

const weights = {
  standard: { int: 0.73, stam: 0.59, spi: 0.66, sp: 0.96 },
  balanced: { int: 1.04, stam: 0.99, spi: 1.09, sp: 0.77 },
};

const listings = baseListings.map(([name, slot, gold, quality, icon, intellect, stamina, spirit, sp]) => ({
  name, slot, gold, quality, icon, intellect, stamina, spirit, sp, gain: 0,
}));

function scoreListings(balanced) {
  const w = balanced ? weights.balanced : weights.standard;
  for (const row of listings) {
    row.gain = row.intellect * w.int + row.stamina * w.stam + row.spirit * w.spi + row.sp * w.sp;
  }
}

const equipped = {
  'Main hand': ['Traveling Merchant’s Dirk', 43], 'Off hand': ['Faded Pilgrim’s Charm', 21],
  Shoulders: ['Spunwool Mantle', 31], 'Ring 1': ['Old Garnet Band', 15], 'Ring 2': ['Iron Road Ring', 14],
  Chest: ['Crossroads Vest', 55], Neck: ['Patched Silver Locket', 16], Feet: ['Dustroad Boots', 20],
  Legs: ['Warden’s Leggings', 40], Back: ['Old Wayfarer’s Cloak', 19], Wrists: ['Worn Wristguards', 21],
  'Trinket 1': ['Empty slot', 0], Head: ['Woolen Hood', 30], Waist: ['Simple Cord', 16], Hands: ['Linen Gloves', 20],
};

const slotGroups = {
  weapons: new Set(['Main hand', 'Off hand', 'Ranged']),
  armor: new Set(['Head', 'Shoulders', 'Back', 'Chest', 'Wrists', 'Hands', 'Waist', 'Legs', 'Feet']),
  jewelry: new Set(['Neck', 'Ring 1', 'Ring 2', 'Trinket 1', 'Trinket 2']),
  rings: new Set(['Ring 1', 'Ring 2']),
  trinkets: new Set(['Trinket 1', 'Trinket 2']),
};

const slotOrder = ['Head', 'Neck', 'Shoulders', 'Back', 'Chest', 'Wrists', 'Hands', 'Waist', 'Legs', 'Feet', 'Ring 1', 'Ring 2', 'Trinket 1', 'Trinket 2', 'Main hand', 'Off hand', 'Ranged'];

const percentOf = row => {
  const baseline = equipped[row.slot][1];
  return baseline > 0 ? (row.gain / baseline) * 100 : null;
};
const change = row => {
  const pct = percentOf(row);
  return pct !== null ? `+${pct.toFixed(1)}%` : '—';
};

const get = id => document.getElementById(id);
const state = {
  sortKey: 'gain',
  sortAsc: false,
  budget: 0,
  slotFilter: 'all',
  search: '',
  balanced: false,
  hidden: new Set(),
  scanTimer: 0,
  snapshot: Date.now() - 108_000,
  toastTimer: 0,
};
scoreListings(state.balanced);
const tabs = [...document.querySelectorAll('[data-view]')];
const sortHeaders = [...document.querySelectorAll('.sort-header')];
const money = new Intl.NumberFormat('en', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const price = gold => `${money.format(gold)} <span class="coin" title="gold" aria-label="gold"></span>`;

function showToast(text) {
  const el = get('toast');
  el.textContent = text;
  clearTimeout(state.toastTimer);
  state.toastTimer = window.setTimeout(() => { el.textContent = ''; }, 3000);
}

function renderStatus() {
  const progress = get('progress');
  progress.hidden = !state.scanTimer;
  const age = Math.floor((Date.now() - state.snapshot) / 1000);
  const left = Math.max(0, 900 - age);
  let tone = 'success';
  const activeCount = listings.length - state.hidden.size;
  let stage = `Found ${activeCount} upgrade${activeCount === 1 ? '' : 's'}` + (state.duration ? ` in ${state.duration}s` : ' · Sample prices') + (state.balanced ? '  •  Balanced stats' : '');
  let detail = left ? `Fresh scan in ${Math.floor(left / 60)}m ${String(left % 60).padStart(2, '0')}s` : '';
  if (state.scanTimer) {
    const seconds = (Date.now() - state.started) / 1000;
    stage = 'Scanning the Auction House…';
    tone = 'work';
    detail = Math.floor(seconds) + 's';
    if (seconds < 1) {
      progress.removeAttribute('value');
    } else {
      if (seconds >= 3) stage = 'Checking for upgrades…';
      if (seconds >= 4.5) stage = 'Finishing up — loading the last item details…';
      progress.max = 100;
      progress.value = Math.min(99, Math.floor((seconds - 1) / 4 * 100));
      detail = `${progress.value}%  •  ${detail}`;
    }
  } else if (state.cancelled || !left) {
    tone = 'warning';
    stage = state.cancelled ? 'Scan cancelled — still showing your previous results.' : 'Prices may be outdated';
  }
  get('status').dataset.tone = tone;
  if (get('stage').textContent !== stage) get('stage').textContent = stage;
  get('detail').textContent = detail;
}

function hideTooltip() { get('tooltip').hidden = true; }

function showTooltip(row, anchor) {
  const tooltip = get('tooltip');
  tooltip.innerHTML = `
    <div class="tip">
      <strong class="${row.quality}">${row.name}</strong>${row.slot}
      <p class="gain">+${row.gain.toFixed(1)} score · ${change(row)}${state.balanced ? ' · Balanced stats' : ''}</p>
      <p>Buyout ${price(row.gold)}</p>
      <p class="tip-hint">Left-click: Buy tab<br>Shift/Ctrl-click: Link / Preview<br>Right-click: Hide item</p>
    </div>
    <div class="tip"><strong>Currently equipped</strong>${equipped[row.slot][0]}<p>${row.slot}</p></div>`;
  tooltip.hidden = false;
  const bounds = anchor.getBoundingClientRect();
  tooltip.style.left = `${Math.max(6, Math.min(bounds.left, innerWidth - tooltip.offsetWidth - 6))}px`;
  tooltip.style.top = `${bounds.bottom + tooltip.offsetHeight + 6 < innerHeight ? bounds.bottom + 4 : Math.max(6, bounds.top - tooltip.offsetHeight - 4)}px`;
}

// Each sample listing has one legal replacement slot. Keep the best purchase
// combination at each cost, and discard a cost when a cheaper plan gains as much.
function shoppingPlan(limit) {
  const groups = new Map();
  for (const row of listings) {
    if (state.hidden.has(row.name)) continue;
    if (!groups.has(row.slot)) groups.set(row.slot, []);
    groups.get(row.slot).push(row);
  }
  let alternatives = [{ cost: 0, gain: 0, rows: [] }];
  for (const offers of groups.values()) {
    const byCost = new Map(alternatives.map(plan => [plan.cost, plan]));
    for (const plan of alternatives) {
      for (const row of offers) {
        const cost = plan.cost + Math.round(row.gold * 10000);
        const gain = plan.gain + row.gain;
        if (cost <= limit && (!byCost.has(cost) || gain > byCost.get(cost).gain)) {
          byCost.set(cost, { cost, gain, rows: [...plan.rows, row] });
        }
      }
    }
    alternatives = [];
    for (const plan of [...byCost.values()].sort((a, b) => a.cost - b.cost)) {
      if (!alternatives.length || plan.gain > alternatives[alternatives.length - 1].gain) {
        alternatives.push(plan);
      }
    }
  }
  return alternatives[alternatives.length - 1];
}

function matchesFilters(row) {
  if (state.hidden.has(row.name)) return false;
  if (state.slotFilter !== 'all') {
    const group = slotGroups[state.slotFilter];
    if (group ? !group.has(row.slot) : row.slot !== state.slotFilter) return false;
  }
  if (state.search && !row.name.toLowerCase().includes(state.search)) return false;
  return true;
}

function compareRows(a, b) {
  const dir = state.sortAsc ? 1 : -1;
  if (state.sortKey === 'name') {
    const cmp = a.name.localeCompare(b.name);
    if (cmp !== 0) return cmp * dir;
  } else if (state.sortKey === 'slot') {
    const cmp = slotOrder.indexOf(a.slot) - slotOrder.indexOf(b.slot);
    if (cmp !== 0) return cmp * dir;
  } else if (state.sortKey === 'percent') {
    const pa = percentOf(a);
    const pb = percentOf(b);
    if ((pa === null) !== (pb === null)) return pa === null ? 1 : -1;
    if (pa !== null && pa !== pb) return (pa - pb) * dir;
  } else if (state.sortKey === 'price') {
    if (a.gold !== b.gold) return (a.gold - b.gold) * dir;
  } else {
    const metric = row => state.sortKey === 'value' ? row.gain / row.gold : row.gain;
    const diff = metric(a) - metric(b);
    if (diff !== 0) return diff * dir;
  }
  return b.gain - a.gain || a.gold - b.gold || a.name.localeCompare(b.name);
}

function showEmptyCard(emblem, title, body, actionLabel, actionFn) {
  get('empty-emblem').textContent = emblem;
  get('empty-title').textContent = title;
  get('empty-body').textContent = body;
  const btn = get('empty-action');
  if (actionLabel && actionFn) {
    btn.textContent = actionLabel;
    btn.onclick = actionFn;
    btn.hidden = false;
  } else {
    btn.hidden = true;
  }
  get('empty-card').hidden = false;
}

function clearBudget() {
  goldInput.value = '';
  silverInput.value = '';
  state.budget = 0;
  renderRows();
}

function resetFilters() {
  state.slotFilter = 'all';
  state.search = '';
  state.hidden.clear();
  get('slot-filter').value = 'all';
  get('item-search').value = '';
  renderRows();
  renderStatus();
}

function renderRows() {
  hideTooltip();
  get('budget-clear').hidden = state.budget <= 0;
  get('search-clear').hidden = state.search === '';
  const restoreBtn = get('restore-hidden');
  restoreBtn.hidden = state.hidden.size === 0;
  if (state.hidden.size > 0) restoreBtn.textContent = `Hidden (${state.hidden.size}) · Restore`;

  for (const btn of sortHeaders) {
    const active = btn.dataset.sort === state.sortKey;
    btn.classList.toggle('active', active);
    btn.querySelector('.sort-arrow').textContent = active ? (state.sortAsc !== (state.sortKey === 'value') ? '▲' : '▼') : '';
  }

  const plan = state.budget > 0 ? shoppingPlan(state.budget) : null;
  get('plan-summary').hidden = !plan;
  if (plan) {
    const spent = plan.cost / 10000;
    get('plan-summary').innerHTML = `Best plan · Total ${price(spent)} · +${plan.gain.toFixed(1)} score · ${price((state.budget - plan.cost) / 10000)} left`;
  }
  const source = plan ? plan.rows : listings;
  const filtered = source.filter(matchesFilters).sort(compareRows);
  get('results').scrollTop = 0;
  get('rows').replaceChildren();
  get('empty-card').hidden = true;

  for (const row of filtered) {
    const tr = get('rows').insertRow();
    tr.innerHTML = `<td><button class="item ${row.quality}" type="button" aria-describedby="tooltip"><span class="item-icon" aria-hidden="true">${row.icon}</span>${row.name}</button></td>
      <td>${row.slot}</td><td class="gain">+${row.gain.toFixed(1)}</td><td class="gain">${change(row)}</td><td>${price(row.gold)}</td><td>${price(row.gold / row.gain)}</td>`;
    const item = tr.querySelector('button');
    item.addEventListener('focus', () => showTooltip(row, item));
    item.addEventListener('blur', hideTooltip);
    tr.addEventListener('mouseenter', () => showTooltip(row, item));
    tr.addEventListener('mouseleave', hideTooltip);
    tr.addEventListener('contextmenu', event => {
      event.preventDefault();
      state.hidden.add(row.name);
      showToast(`Hid ${row.name}`);
      renderRows();
      renderStatus();
    });
    tr.addEventListener('click', event => {
      if (event.shiftKey) {
        showToast(`Linked [${row.name}] in chat`);
        return;
      }
      if (event.ctrlKey || event.metaKey) {
        showToast(`Previewing ${row.name} in Dressing Room`);
        return;
      }
      get('rows').querySelector('.selected')?.classList.remove('selected');
      tr.classList.add('selected');
      setView('Buy', row);
    });
  }

  if (!filtered.length) {
    if (plan && plan.rows.length === 0) {
      showEmptyCard('⚖', 'No upgrades fit your budget', 'Try raising your budget, or clear it to browse all individual upgrades.', 'Clear budget', clearBudget);
    } else {
      showEmptyCard('⌕', 'No matching upgrades', 'None of the available upgrades match your current slot filter, search, or hidden items.', 'Reset filters', resetFilters);
    }
  }

  const unit = filtered.length === 1 ? 'planned item' : 'planned items';
  const count = plan ? `${filtered.length} ${unit} · ` : filtered.length === listings.length ? '' : `Showing ${filtered.length} of ${listings.length} · `;
  get('count').textContent = `${count}${listings.length} auctions scanned`;
  get('sort').textContent = state.sortKey === 'value' ? 'Best value' : 'Top gain';
  get('sort').setAttribute('aria-label', `Toggle sorting, currently ${get('sort').textContent}`);
}

function setView(view, listing) {
  hideTooltip();
  for (const tab of tabs) {
    if (tab.dataset.view === view) tab.setAttribute('aria-current', 'page');
    else tab.removeAttribute('aria-current');
  }
  get('finder').hidden = view !== 'Upgrade Finder';
  get('native').hidden = view === 'Upgrade Finder';
  get('house-title').textContent = view === 'Upgrade Finder' ? view : 'Auction House';
  if (get('native').hidden) return;
  get('native-title').textContent = view;
  const body = get('native-body');
  if (view === 'Buy') {
    body.innerHTML = `<label>Search <input type="search" id="search" aria-label="Search auctions"></label><p class="status">Sample auction search</p><div class="results"><table><thead><tr><th>Item</th><th>Slot</th><th></th><th>Buyout</th></tr></thead><tbody id="search-results"></tbody></table></div>`;
    const search = get('search');
    search.value = listing?.name ?? '';
    function renderSearch() {
      const query = search.value.trim().toLowerCase();
      const matches = query ? listings.filter(item => item.name.toLowerCase().includes(query)) : [];
      get('search-results').innerHTML = matches.map(item => `<tr><td class="${item.quality}">${item.name}</td><td>${item.slot}</td><td></td><td>${price(item.gold)}</td></tr>`).join('') || `<tr><td class="empty" colspan="4">${query ? 'No matching auctions.' : 'Enter an item name to search.'}</td></tr>`;
    }
    search.addEventListener('input', renderSearch);
    renderSearch();
    if (listing) search.focus();
  } else {
    body.textContent = view === 'Sell' ? 'Listing items is unavailable in this preview.' : 'You have no sample auctions.';
  }
}

for (const tab of tabs) tab.addEventListener('click', () => setView(tab.dataset.view));
get('profile').addEventListener('change', () => {
  showToast(`Switched profile to ${get('profile').selectedOptions[0].textContent}`);
  renderStatus();
});
get('sort').addEventListener('click', () => {
  state.sortKey = state.sortKey === 'value' ? 'gain' : 'value';
  state.sortAsc = false;
  renderRows();
});
for (const btn of sortHeaders) {
  btn.addEventListener('click', () => {
    const key = btn.dataset.sort;
    if (state.sortKey === key) {
      state.sortAsc = !state.sortAsc;
    } else {
      state.sortKey = key;
      state.sortAsc = key === 'price' || key === 'name' || key === 'slot';
    }
    renderRows();
  });
}
get('slot-filter').addEventListener('change', event => {
  state.slotFilter = event.target.value;
  renderRows();
});
get('item-search').addEventListener('input', event => {
  state.search = event.target.value.trim().toLowerCase();
  renderRows();
});
get('search-clear').addEventListener('click', () => {
  get('item-search').value = '';
  state.search = '';
  renderRows();
});
get('balanced-mode').addEventListener('change', event => {
  state.balanced = event.target.checked;
  get('balanced-label').classList.toggle('is-active', state.balanced);
  scoreListings(state.balanced);
  showToast(state.balanced ? 'Balanced stats on — favoring sustain & survival' : 'Standard throughput weights restored');
  renderRows();
  renderStatus();
});
get('restore-hidden').addEventListener('click', () => {
  state.hidden.clear();
  showToast('Restored hidden items');
  renderRows();
  renderStatus();
});
const goldInput = get('budget-gold');
const silverInput = get('budget-silver');
get('budget-clear').addEventListener('click', clearBudget);
for (const input of [goldInput, silverInput]) {
  input.addEventListener('beforeinput', event => {
    if (event.data && /[^0-9]/.test(event.data)) event.preventDefault();
  });
  input.addEventListener('input', () => {
    const amount = Math.min(Number(input.max), Math.max(0, Math.trunc(input.valueAsNumber || 0)));
    if (input.value !== '' && (!/^\d+$/.test(input.value) || amount !== input.valueAsNumber)) input.value = amount;
    state.budget = (goldInput.valueAsNumber || 0) * 10000 + (silverInput.valueAsNumber || 0) * 100;
    renderRows();
  });
}
get('scan').addEventListener('click', () => {
  if (state.scanTimer) {
    clearInterval(state.scanTimer);
    state.cancelled = true;
    state.scanTimer = 0;
  } else {
    state.cancelled = false;
    state.started = Date.now();
    state.scanTimer = window.setInterval(() => {
      if (Date.now() - state.started < 5000) return renderStatus();
      clearInterval(state.scanTimer);
      state.duration = ((Date.now() - state.started) / 1000).toFixed(1);
      state.scanTimer = 0;
      state.snapshot = Date.now();
      get('scan').textContent = 'Scan market';
      renderRows();
      renderStatus();
    }, 100);
  }
  get('scan').textContent = state.scanTimer ? 'Cancel scan' : 'Scan market';
  renderStatus();
});
get('results').addEventListener('scroll', hideTooltip, { passive: true });
window.addEventListener('resize', hideTooltip);
window.addEventListener('scroll', hideTooltip, { passive: true });
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && !get('tooltip').hidden) hideTooltip();
});
renderRows();
renderStatus();
window.setInterval(renderStatus, 1000);
