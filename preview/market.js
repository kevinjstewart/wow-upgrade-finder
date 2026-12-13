'use strict';

// Sample level-31 mage equipment and listings. Gains use Upgrade Finder's
// level-31 Mage weights for intellect, stamina, and spirit.
const listings = [
  ['Emberglass Focus', 'Off hand', 84.50, 'epic', '✧', 4, 3, 11],
  ['Mistweave Mantle', 'Shoulders', 42, 'rare', '❖', 8, 1, 7],
  ['Cinderbound Scepter', 'Main hand', 114, 'epic', '⚒', 5, 2, 7],
  ['Duskmoth Signet', 'Ring 1', 31.75, 'rare', '◈', 4, 3, 6],
  ['Silverleaf Vestments', 'Chest', 56.25, 'rare', '❖', 6, 3, 3],
  ['Whisperglass Pendant', 'Neck', 23, 'rare', '◇', 4, 2, 3],
  ['Lanternkeeper’s Loop', 'Ring 2', 18.50, 'rare', '◈', 2, 1, 4],
  ['Moonlit Thread Slippers', 'Feet', 12.75, 'rare', '♜', 2, 1, 3],
  ['Ashcourt Trousers', 'Legs', 6, 'rare', '❖', 2, 2, 2],
  ['Linen Cowl of Dawn', 'Head', 25, 'rare', '❖', 4, 1, 1],
  ['Brackenleaf Belt', 'Waist', 18.50, 'rare', '✧', 2, 3, 1],
  ['Emberwoven Wraps', 'Wrists', 10, 'rare', '♜', 2, 2, 1],
  ['Gleamthread Cloak', 'Back', 21.75, 'rare', '❖', 1, 2, 1],
  ['Moonstone Gloves', 'Hands', 4, 'rare', '◈', 1, 1, 1],
  ['Quarry Token', 'Trinket 1', 13.75, 'rare', '✥', 1, 0, 1],
  ['Engraved Bone Ring', 'Ring 1', 5.25, 'rare', '◈', 0, 1, 1],
  ['Snowbloom Pendant', 'Neck', 17, 'rare', '◇', 0, 0, 1],
  ['Archivist’s Cord', 'Waist', 0.50, 'rare', '✧', 1, 0, 0],
].map(([name, slot, gold, quality, icon, intellect, stamina, spirit]) => ({
  name, slot, gold, quality, icon, gain: intellect * 1.0108 + stamina * .76 + spirit * 1.4955,
}));

const equipped = {
  'Main hand': ['Traveling Merchant’s Dirk', 43], 'Off hand': ['Faded Pilgrim’s Charm', 21],
  Shoulders: ['Spunwool Mantle', 31], 'Ring 1': ['Old Garnet Band', 15], 'Ring 2': ['Iron Road Ring', 14],
  Chest: ['Crossroads Vest', 55], Neck: ['Patched Silver Locket', 16], Feet: ['Dustroad Boots', 20],
  Legs: ['Warden’s Leggings', 40], Back: ['Old Wayfarer’s Cloak', 19], Wrists: ['Worn Wristguards', 21],
  'Trinket 1': ['Empty slot', 0], Head: ['Woolen Hood', 30], Waist: ['Simple Cord', 16], Hands: ['Linen Gloves', 20],
};
const change = row => {
  const baseline = equipped[row.slot][1];
  return baseline > 0 ? `+${(row.gain / baseline * 100).toFixed(1)}%` : '—';
};
const get = id => document.getElementById(id);
const state = { byValue: false, budget: 0, scanTimer: 0, snapshot: Date.now() - 108_000 };
const tabs = [...document.querySelectorAll('[data-view]')];
const money = new Intl.NumberFormat('en', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const price = gold => `${money.format(gold)} <span class="coin" title="gold" aria-label="gold"></span>`;

function renderStatus() {
  const progress = get('progress');
  progress.hidden = !state.scanTimer;
  const age = Math.floor((Date.now() - state.snapshot) / 1000);
  const left = Math.max(0, 900 - age);
  let tone = 'success';
  let stage = `${listings.length} upgrades found` + (state.duration ? ` in ${state.duration}s` : ' · Sample prices');
  let detail = left ? `Next scan in ${Math.floor(left / 60)}m ${String(left % 60).padStart(2, '0')}s` : '';
  if (state.scanTimer) {
    const seconds = (Date.now() - state.started) / 1000;
    stage = 'Waiting for auction prices…';
    tone = 'wait';
    detail = seconds.toFixed(1) + 's';
    if (seconds < 1) {
      progress.removeAttribute('value');
    } else {
      tone = 'work';
      const reading = seconds < 3;
      stage = reading ? 'Scanning auctions' : 'Evaluating Mage gear';
      progress.max = listings.length;
      progress.value = Math.floor((seconds - (reading ? 1 : 3)) / 2 * listings.length);
      detail = `${progress.value} / ${progress.max}　${Math.floor(progress.position * 100)}%　${detail}`;
    }
  } else if (state.cancelled || !left) {
    tone = 'warning';
    stage = state.cancelled ? 'Scan cancelled. Previous results preserved.' : 'Prices are stale';
  }
  get('status').dataset.tone = tone;
  if (get('stage').textContent !== stage) get('stage').textContent = stage;
  get('detail').textContent = detail;
}

function hideTooltip() { get('tooltip').hidden = true; }

function showTooltip(row, anchor) {
  const tooltip = get('tooltip');
  tooltip.innerHTML = `
    <div class="tip"><strong class="${row.quality}">${row.name}</strong>${row.slot}<p class="gain">+${row.gain.toFixed(1)} EP · ${change(row)}</p><p>Buyout ${price(row.gold)}</p></div>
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

function renderRows() {
  hideTooltip();
  const plan = state.budget > 0 ? shoppingPlan(state.budget) : null;
  get('plan-summary').hidden = !plan;
  if (plan) {
    const spent = plan.cost / 10000;
    get('plan-summary').innerHTML = `Shopping plan · Buyout ${price(spent)} · +${plan.gain.toFixed(2)} EP · ${price((state.budget - plan.cost) / 10000)} left`;
  }
  const filtered = [...(plan ? plan.rows : listings)]
    .sort((a, b) => {
      const metric = row => state.byValue ? row.gain / row.gold : row.gain;
      return metric(b) - metric(a) || a.gold - b.gold || a.name.localeCompare(b.name);
    });
  get('results').scrollTop = 0;
  get('rows').replaceChildren();
  for (const row of filtered) {
    const tr = get('rows').insertRow();
    tr.innerHTML = `<td><button class="item ${row.quality}" type="button" aria-describedby="tooltip"><span class="item-icon" aria-hidden="true">${row.icon}</span>${row.name}</button></td>
      <td>${row.slot}</td><td class="gain">+${row.gain.toFixed(1)}</td><td class="gain">${change(row)}</td><td>${price(row.gold)}</td>`;
    const item = tr.querySelector('button');
    item.addEventListener('focus', () => showTooltip(row, item));
    item.addEventListener('blur', hideTooltip);
    tr.addEventListener('mouseenter', () => showTooltip(row, item));
    tr.addEventListener('mouseleave', hideTooltip);
    tr.addEventListener('click', () => {
      get('rows').querySelector('.selected')?.classList.remove('selected');
      tr.classList.add('selected');
      setView('Buy', row);
    });
  }
  if (!filtered.length) get('rows').innerHTML = '<tr><td class="empty" colspan="5">No upgrades fit your shopping budget.</td></tr>';
  const unit = plan ? 'planned' : filtered.length === 1 ? 'upgrade' : 'upgrades';
  get('count').textContent = `${filtered.length} ${unit} · ${listings.length} auctions read`;
  get('sort').textContent = state.byValue ? 'Value' : 'Gain';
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
get('sort').addEventListener('click', () => {
  state.byValue = !state.byValue;
  renderRows();
});
const goldInput = get('budget-gold');
const silverInput = get('budget-silver');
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
