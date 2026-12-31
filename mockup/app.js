// A browser copy of the iPhone app. Wording, screens and rules match the Swift
// code in ../Sources, so finished changes can be carried over.

const $ = (selector, root = document) => root.querySelector(selector);
const esc = (text) => String(text).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const num = (value) => value.toLocaleString('en-US');
const time = (seconds) => `${Math.floor(seconds / 60)}:${String(Math.round(seconds) % 60).padStart(2, '0')}`;
const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;
const wait = (ms) => new Promise((done) => setTimeout(done, reduceMotion ? 0 : ms));

const icons = {
  house: '<path d="M3 11l9-8 9 8M5 9.5V20h5v-6h4v6h5V9.5"/>',
  stack: '<rect x="4" y="9" width="16" height="11" rx="2"/><path d="M6 6h12M8 3h8"/>',
  grid: '<rect x="4" y="4" width="6.5" height="6.5" rx="1"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="1"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="1"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1"/>',
  folder: '<path d="M3 7a2 2 0 012-2h4l2 2h8a2 2 0 012 2v8a2 2 0 01-2 2H5a2 2 0 01-2-2z"/>',
  trash: '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v5M14 11v5"/>',
  undo: '<path d="M8 5L4 9l4 4M4 9h10a6 6 0 010 12h-3"/>',
  left: '<path d="M15 5l-7 7 7 7"/>',
  right: '<path d="M9 5l7 7-7 7"/>',
  down: '<path d="M5 9l7 7 7-7"/>',
  star: '<path d="M12 3l2.8 5.900 6.2.8-4.6 4.4 1.200 6.300L12 17.3 6.4 20.4l1.200-6.300L3 9.700l6.200-.8z"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  check: '<path d="M5 13l4 4L19 7"/>',
  tray: '<path d="M3 13l3-8h12l3 8v6H3zM3 13h5l1.5 3h5L16 13h5"/>',
  photo: '<rect x="3" y="4" width="18" height="16" rx="2"/><circle cx="8.5" cy="9.5" r="1.5"/><path d="M4 18l6-6 4 4 2-2 4 4"/>',
  play: '<path d="M8 5l11 7-11 7z" fill="currentColor"/>',
  video: '<path d="M3 6h12v12H3zM15 10l6-3v10l-6-3z" fill="currentColor"/>',
};
const icon = (name, extra = '') => `<svg class="icon ${extra}" viewBox="0 0 24 24" aria-hidden="true">${icons[name]}</svg>`;

// MARK: Model (SorterModel.swift, PhotoGroup.swift, DailyGoal.swift)

const DELETE = 'Delete';
const TABS = { home: ['Home', 'house'], organize: ['Organize', 'stack'], photos: ['Photos', 'grid'], albums: ['Albums', 'folder'] };
const GOALS = [10, 25, 50, 100, 200];

let state;

function start(library, phase = 'ready') {
  stopVideo();
  library.items.sort((a, b) => b.date - a.date);
  state = {
    phase,
    tab: TABS[location.hash.slice(1)] ? location.hash.slice(1) : 'home',
    items: library.items,
    byID: new Map(library.items.map((item) => [item.id, item])),
    albums: library.albums,
    albumCount: new Map(),
    groupID: 'everything',
    queue: [],
    position: 0,
    history: [],
    goal: { target: 25, done: 0 },
    span: 'months',
    filter: 'timeline',
    batchFilter: 'all',
    includeSorted: false,
    sheet: null,
    viewer: null,
    dialog: null,
    goalMenu: false,
    selected: new Set(),
    busy: false,
  };
  for (const album of state.albums) for (const id of album.items) countAlbum(id, 1);
  state.groups = makeGroups();
  rebuildQueue();
  render();
}

function countAlbum(id, by) {
  state.albumCount.set(id, (state.albumCount.get(id) || 0) + by);
}
const isSorted = (item) => (state.albumCount.get(item.id) || 0) > 0;
const isDeleteAlbum = (album) => album.title.toLowerCase() === DELETE.toLowerCase();
const deleteAlbum = () => state.albums.find(isDeleteAlbum);
const sortingAlbums = () => state.albums.filter((album) => !isDeleteAlbum(album));
const current = () => state.queue[state.position];
const albumsWith = (item) => state.albums.filter((album) => album.items.includes(item.id));
const canUndo = () => state.history.length > 0 && !state.busy;

function makeGroups() {
  const now = new Date();
  const [y, m, d] = [now.getFullYear(), now.getMonth(), now.getDate()];
  const weekStart = new Date(y, m, d - now.getDay());
  const weekEnd = new Date(y, m, d - now.getDay() + 7);
  const group = (id, title, contains) => ({ id, title, contains, total: 0, sorted: 0 });
  const groups = {
    everything: group('everything', 'Unsorted', () => true),
    recent: [
      group('week', 'This week', (date) => date >= weekStart && date < weekEnd),
      group('month', 'This month', (date) => date.getFullYear() === y && date.getMonth() === m),
      group('onThisDay', 'On this day', (date) => date.getMonth() === m && date.getDate() === d && date.getFullYear() < y),
    ],
    months: [],
    years: [],
  };
  const count = (g, sorted) => { g.total += 1; if (sorted) g.sorted += 1; };
  for (const item of state.items) {
    const sorted = isSorted(item);
    const [iy, im] = [item.date.getFullYear(), item.date.getMonth()];
    count(groups.everything, sorted);
    for (const g of groups.recent) if (g.contains(item.date)) count(g, sorted);
    // Items are newest first, so each month and year ends before the next starts.
    if (!groups.months.length || !groups.months.at(-1).contains(item.date)) {
      const title = item.date.toLocaleDateString('en-US', { month: 'long', year: 'numeric' });
      groups.months.push(group(`month-${iy}-${im}`, title, (date) => date.getFullYear() === iy && date.getMonth() === im));
    }
    count(groups.months.at(-1), sorted);
    if (!groups.years.length || !groups.years.at(-1).contains(item.date)) {
      groups.years.push(group(`year-${iy}`, String(iy), (date) => date.getFullYear() === iy));
    }
    count(groups.years.at(-1), sorted);
  }
  return groups;
}

const allGroups = () => [state.groups.everything, ...state.groups.recent, ...state.groups.months, ...state.groups.years];
const openGroup = () => allGroups().find((g) => g.id === state.groupID) || state.groups.everything;

function changeSorted(item, by) {
  for (const g of allGroups()) if (g.contains(item.date)) g.sorted += by;
  state.goal.done = Math.max(0, state.goal.done + by);
}

function rebuildQueue() {
  const item = current();
  const group = openGroup();
  state.queue = state.items.filter((i) => (state.includeSorted || !isSorted(i)) && group.contains(i.date));
  let index = item ? state.queue.indexOf(item) : -1;
  // If the item is no longer in the batch, go to the next one after it.
  if (item && index < 0) index = state.queue.findIndex((i) => i.date <= item.date);
  state.position = index >= 0 ? index : Math.min(state.position, state.queue.length);
}

function addAlbum(title) {
  const album = { id: 'album-' + Math.random().toString(36).slice(2), title, items: [] };
  state.albums.push(album);
  state.albums.sort((a, b) => a.title.localeCompare(b.title, undefined, { numeric: true }));
  return album;
}
const albumTitled = (title) => state.albums.find((a) => a.title.toLowerCase() === title.toLowerCase());

/// Changes one album and keeps the counts right. Progress only moves when an
/// item gets its first album or loses its last one.
function setMembership(item, album, isMember, index = album.items.length) {
  const wasSorted = isSorted(item);
  if (isMember) album.items.splice(index, 0, item.id);
  else album.items.splice(album.items.indexOf(item.id), 1);
  countAlbum(item.id, isMember ? 1 : -1);
  if (isSorted(item) !== wasSorted) changeSorted(item, isMember ? 1 : -1);
}

const isIn = (item, title) => Boolean(item && albumTitled(title)?.items.includes(item.id));

/// Adds the current item to an album. Albums it's already in are kept.
function fileIntoAlbum(title) {
  const item = current();
  if (!item || !title.trim() || isIn(item, title.trim())) return;
  const album = albumTitled(title.trim()) || addAlbum(title.trim());
  state.history.push({ kind: 'added', item, album, position: state.position, goal: state.goal.done });
  setMembership(item, album, true);
  if (state.includeSorted) state.position += 1;
  else state.queue.splice(state.position, 1);
}

function removeFromAlbum(title) {
  const item = current();
  const album = albumTitled(title);
  state.history.push({ kind: 'removed', item, album, index: album.items.indexOf(item.id), position: state.position, goal: state.goal.done });
  setMembership(item, album, false);
}

function toggleFavorite() {
  const item = current();
  if (!item) return;
  state.history.push({ kind: 'favorite', item, was: item.favorite });
  item.favorite = !item.favorite;
}

function undo() {
  if (!canUndo()) return;
  const step = state.history.pop();
  if (step.kind === 'favorite') step.item.favorite = step.was;
  if (step.kind === 'added') setMembership(step.item, step.album, false);
  if (step.kind === 'removed') setMembership(step.item, step.album, true, step.index);
  if ('goal' in step) state.goal.done = step.goal;

  if (!state.includeSorted && isSorted(step.item)) { rebuildQueue(); return; }
  const existing = state.queue.indexOf(step.item);
  state.position = existing >= 0 ? existing : Math.min(step.position ?? state.position, state.queue.length);
  if (existing < 0) state.queue.splice(state.position, 0, step.item);
}

function putBack(ids) {
  const album = deleteAlbum();
  album.items = album.items.filter((id) => !ids.has(id));
  for (const id of ids) countAlbum(id, -1);
  state.history = [];
  state.groups = makeGroups();
  rebuildQueue();
}

// MARK: Shared pieces (Theme.swift, Grids.swift)

const bar = (done, total, extra = '') =>
  `<div class="bar ${extra}" aria-hidden="true"><i style="width:${total ? Math.min(100, (done / total) * 100) : 0}%"></i></div>`;

const header = (title, subtitle, close) => `
  <header class="header"><div><h2>${esc(title)}</h2><p>${esc(subtitle)}</p></div>
  ${close ? `<button class="link" data-act="${close}">Done</button>` : ''}</header>`;

const message = (iconName, title, text, action, act, extra = '') => `
  <div class="message"><span class="tile">${icon(iconName)}</span><h3>${esc(title)}</h3><p>${esc(text)}</p>
  <button class="primary" data-act="${act}">${esc(action)}</button>${extra}</div>`;

const items = (count) => (count === 1 ? '1 item' : `${num(count)} items`);

function thumb(item, showsDuration) {
  if (!item) return `<span class="thumb empty">${icon('photo')}</span>`;
  const media = item.url && item.type === 'video'
    ? `<video src="${item.url}#t=0.1" preload="metadata" muted playsinline></video>`
    : `<img src="${picture(item)}" alt="" draggable="false">`;
  const length = showsDuration && item.type === 'video'
    ? `<span class="length">${icon('video')}${item.duration ? time(item.duration) : ''}</span>` : '';
  return `<span class="thumb">${media}${length}</span>`;
}

const cover = (album) => thumb(state.byID.get(album.items.at(-1)));

const albumGrid = (act, item) => `<div class="scroll" data-scroll="albums-${act}"><div class="albums">
  ${sortingAlbums().map((album) => `<button data-act="${act}" data-id="${album.id}" class="${isIn(item, album.title) ? 'member' : ''}" aria-label="${esc(album.title)}, ${items(album.items.length)}${isIn(item, album.title) ? ', contains this item' : ''}">
    ${memberCover(album, item)}<b>${esc(album.title)}</b><small>${num(album.items.length)}</small></button>`).join('')}</div></div>`;

const memberCover = (album, item) => `<span class="cover">${cover(album)}${isIn(item, album.title) ? `<span class="tick">${icon('check')}</span>` : ''}</span>`;

const gridSlot = (name) => `<div class="scroll grid" data-grid="${name}" data-scroll="grid-${name}"></div>`;

/// Only draws the rows on screen, so 40,000 items stay fast.
function mountGrid(element) {
  const name = element.dataset.grid;
  const list = gridItems(name);
  const inner = document.createElement('div');
  element.append(inner);
  let shown = '';
  const size = () => element.clientWidth / 4;

  const draw = () => {
    const cell = size();
    const first = Math.max(0, Math.floor(element.scrollTop / cell) - 2) * 4;
    const last = Math.min(list.length, Math.ceil((element.scrollTop + element.clientHeight) / cell + 2) * 4);
    if (shown === `${first}-${last}`) return;
    shown = `${first}-${last}`;
    inner.style.height = Math.ceil(list.length / 4) * cell + 'px';
    let html = '';
    for (let i = first; i < last; i++) {
      const item = list[i];
      const isSelected = name === 'delete' && state.selected.has(item.id);
      const isCurrent = name === 'batch' && item === current();
      const albums = name === 'batch' && isSorted(item) ? albumsWith(item) : [];
      const isDeleted = albums.some(isDeleteAlbum);
      const names = albums.map((album) => album.title).join(', ');
      html += `<button class="cell ${isSelected || isCurrent ? 'outlined' : ''} ${albums.length ? 'filed' : ''}" data-act="grid" data-grid-name="${name}" data-index="${i}"
        aria-label="${item.type === 'video' ? 'Video' : 'Photo'} ${i + 1}${name === 'batch' ? (names ? `, in ${esc(names)}` : ', not in an album') : ''}" ${name === 'delete' ? `aria-pressed="${isSelected}"` : ''}
        style="width:${cell - 2}px;height:${cell - 2}px;transform:translate(${(i % 4) * cell}px,${Math.floor(i / 4) * cell}px)">
        ${thumb(item, true)}${isSelected ? `<span class="tick">${icon('check')}</span>` : ''}
        ${albums.length ? `<span class="tick top ${isDeleted ? 'red' : ''}">${icon(isDeleted ? 'trash' : 'check')}</span><span class="album-name">${esc(names)}</span>` : ''}</button>`;
    }
    inner.innerHTML = html;
  };
  inner.style.height = Math.ceil(list.length / 4) * size() + 'px';
  if (name === 'batch' && !(name in gridSeen)) {
    element.scrollTop = Math.floor(Math.max(0, list.indexOf(current())) / 4) * size() - element.clientHeight / 2 + size() / 2;
    gridSeen[name] = true;
  }
  element.addEventListener('scroll', draw, { passive: true });
  element.redraw = () => { shown = ''; draw(); };
  draw();
}
let gridSeen = {};

function gridItems(name) {
  const inAlbum = (album) => (album ? album.items.map((id) => state.byID.get(id)) : []);
  if (name === 'batch') {
    // Everything in the period, not only what's left to sort.
    const group = openGroup();
    return state.items.filter((item) => group.contains(item.date)
      && (state.batchFilter === 'all' || isSorted(item) === (state.batchFilter === 'filed')));
  }
  if (name === 'delete') return inAlbum(deleteAlbum());
  if (name === 'album') return inAlbum(state.albums.find((a) => a.id === state.sheet.albumID));
  if (state.filter === 'videos') return state.items.filter((i) => i.type === 'video');
  if (state.filter === 'favorites') return state.items.filter((i) => i.favorite);
  return state.items;
}

// MARK: Screens

function welcomeScreen() {
  return `<div class="center">${message('photo', 'Sort your photos into albums',
    "Swipe through the photos and videos that aren't in an album yet, and tap an album to file each one. The app never deletes or edits them.",
    'Allow photo access', 'allow')}</div>`;
}

// OverviewView.swift
function homeScreen(isSheet) {
  const { everything, recent } = state.groups;
  const left = everything.total - everything.sorted;
  const percent = everything.total ? Math.floor((everything.sorted / everything.total) * 100) : 0;
  const top = isSheet ? header('Choose what to sort', 'Pick a period', 'close') : header('Album Sorter', 'Your progress, and what to sort next');
  if (!everything.total) {
    return top + `<div class="center">${message('photo', 'Nothing to sort yet', 'Photos and videos you take or save will show up here.', 'Check again', 'reload')}</div>`;
  }
  const { target, done } = state.goal;
  const goalText = `${num(done)} of ${num(target)} sorted today`;
  const row = (g) => {
    const isDone = g.total > 0 && g.sorted === g.total;
    const status = !g.total ? 'Nothing here' : isDone ? `All ${num(g.total)} sorted` : `${num(g.sorted)} of ${num(g.total)}`;
    return `<button class="row" data-act="open" data-id="${g.id}" ${g.total ? '' : 'disabled'}>
      <span>${esc(g.title)}</span><small>${isDone ? icon('check') : ''}${status}</small>${icon('right', 'chevron')}${bar(g.sorted, g.total, 'thin')}</button>`;
  };
  return top + `<div class="scroll" data-scroll="home"><div class="cards">
    <section class="card padded">
      <h3 class="big">${num(everything.sorted)} of ${num(everything.total)} sorted</h3>
      <p>${percent === 0 && everything.sorted ? 'Less than 1%' : percent + '%'} of your library is sorted</p>
      ${bar(everything.sorted, everything.total)}
      ${left ? `<button class="primary wide" data-act="open" data-id="everything">Sort ${num(left)} unsorted</button>`
        : `<p class="done">${icon('check')}Everything is sorted</p>`}
    </section>
    <section class="card goal">
      <div class="split"><h3>Today's goal</h3><button class="link" data-act="goalMenu" aria-label="Change today's goal" aria-expanded="${state.goalMenu}">Change</button></div>
      ${state.goalMenu ? `<div class="menu">${GOALS.map((n) => `<button data-act="goal" data-id="${n}"><span>${n === target ? icon('check') : ''}</span>${n} a day</button>`).join('')}</div>` : ''}
      ${bar(done, target)}
      <p>${done >= target ? icon('check') + 'Goal reached, ' : ''}${goalText}</p>
    </section>
    <section class="card"><h3 class="title">Recent</h3><div class="rows">${recent.map(row).join('')}</div></section>
    <section class="card">
      <div class="segments-wrap">${segments('span', { months: 'Months', years: 'Years' }, state.span)}</div>
      <div class="rows">${state.groups[state.span].map(row).join('')}</div>
    </section></div></div>`;
}

const segments = (act, options, selected) => `<div class="segments">${Object.entries(options).map(([id, title]) =>
  `<button data-act="${act}" data-id="${id}" aria-pressed="${id === selected}">${title}</button>`).join('')}</div>`;

// OrganizeView.swift
function organizeScreen() {
  const group = openGroup();
  const item = current();
  const deleted = deleteAlbum()?.items.length || 0;
  const title = group.id === 'everything' && state.includeSorted ? 'Everything' : group.title;
  const place = item ? `<b>${num(state.position + 1)} / ${num(state.queue.length)}</b>${item.date.toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' })}` : '';
  return `<div class="organize">
    <div class="topbar">
      <button class="home" data-act="tab" data-id="home" aria-label="Back to home">${icon('left')}Home</button>
      <button class="pill" data-act="sheet" data-id="groups" aria-label="${esc(title)}, choose what to sort"><span>${esc(title)}</span>${icon('down')}</button>
      <button class="square" data-act="sheet" data-id="delete" aria-label="Delete album, ${items(deleted)}">${icon('trash')}
        ${deleted ? `<span class="badge">${deleted > 999 ? '999+' : deleted}</span>` : ''}</button>
    </div>
    ${bar(group.sorted, group.total, 'thin flat')}
    <div class="info">
      ${item ? `<button class="square ${item.favorite ? 'starred' : ''}" data-act="favorite" aria-label="${item.favorite ? 'Remove from favorites' : 'Add to favorites'}">${icon('star')}</button><span class="place">${place}</span>` : ''}
      ${group.total ? `<button class="switch" role="switch" aria-checked="${state.includeSorted}" data-act="includeSorted">Include sorted<i></i></button>` : ''}
      ${group.total ? `<button class="link end" data-act="sheet" data-id="batch" aria-label="Show this batch as a grid">${icon('grid')}Grid</button>` : ''}
    </div>
    ${state.queue.length ? '<div class="pager" data-pager="queue"></div>'
      : `<div class="center">${message('check', 'Nothing left to sort here', 'Everything in this batch is in an album.', 'Choose something else', 'groups',
        group.total ? '<button class="link" data-act="includeSorted">Show sorted ones</button>' : '')}</div>`}
    <div class="strip">
      <div class="split"><h3>Sort to album</h3>
        <button class="small" data-act="undo" ${canUndo() ? '' : 'disabled'}>${icon('undo')}Undo</button>
        <button class="small muted" data-act="sheet" data-id="albums" aria-label="Show albums as a grid">${icon('grid')}Grid</button></div>
      <div class="strip-row ${item ? '' : 'off'}" ${item ? '' : 'inert'}>
        <button class="strip-item fixed" data-act="file" data-title="${DELETE}"><span class="cover"><span class="tile danger">${icon('trash')}</span>${isIn(item, DELETE) ? `<span class="tick red">${icon('check')}</span>` : ''}</span>Delete</button>
        <div class="strip-scroll" data-scroll="strip">
          ${sortingAlbums().map((a) => `<button class="strip-item" data-act="file" data-title="${esc(a.title)}" aria-label="${esc(a.title)}${isIn(item, a.title) ? ', contains this item' : ''}">${memberCover(a, item)}<span class="name">${esc(a.title)}</span></button>`).join('')}
          <button class="strip-item" data-act="newAlbum" data-id="file"><span class="tile accent">${icon('plus')}</span>New album</button>
        </div>
      </div>
    </div></div>`;
}

// BrowseViews.swift
function photosScreen() {
  const empty = {
    timeline: 'Photos and videos you take or save will show up here.',
    videos: 'Videos you take or save will show up here.',
    favorites: 'Pull a photo or video down while sorting to make it a favorite.',
  };
  const count = gridItems('library').length;
  return header('Photos', items(count))
    + `<div class="segments-wrap">${segments('filter', { timeline: 'Timeline', videos: 'Videos', favorites: 'Favorites' }, state.filter)}</div>`
    + (count ? gridSlot('library') : `<p class="center quiet">${empty[state.filter]}</p>`);
}

function albumsScreen() {
  const count = sortingAlbums().length;
  return header('Albums', count === 1 ? '1 album' : `${num(count)} albums`) + (count
    ? albumGrid('album') + '<div class="footer"><button class="secondary wide" data-act="newAlbum" data-id="empty">' + icon('plus') + 'New album</button></div>'
    : `<div class="center">${message('folder', 'No albums yet', 'Albums you create here also show up in the Photos app.', 'New album', 'newAlbum')}</div>`);
}

function sheetContent({ kind, albumID }) {
  if (kind === 'groups') return homeScreen(true);
  if (kind === 'batch') {
    const { id, title, total, sorted } = openGroup();
    const empty = state.batchFilter === 'filed' ? 'Nothing here is in an album yet.' : 'Everything here is in an album.';
    return header(id === 'everything' ? 'All photos and videos' : title, `${num(sorted)} of ${num(total)} in an album`, 'close')
      + `<div class="segments-wrap">${segments('batchFilter', {
        all: `All ${num(total)}`, unfiled: `Not in album ${num(total - sorted)}`, filed: `In album ${num(sorted)}`,
      }, state.batchFilter)}</div>`
      + (gridItems('batch').length ? gridSlot('batch') : `<p class="center quiet">${empty}</p>`);
  }
  if (kind === 'albums') {
    return header('Sort to album', isSorted(current()) ? 'Tap to add. Tap a checked album to take it out.' : 'Tap an album to add the current item', 'close') + (sortingAlbums().length
      ? albumGrid('pick', current()) + `<div class="footer"><button class="secondary wide" data-act="newAlbum" data-id="file">${icon('plus')}New album</button></div>`
      : `<div class="center">${message('folder', 'No albums yet', 'Create one to file the current item.', 'New album', 'newAlbum')}</div>`);
  }
  if (kind === 'album') {
    const album = state.albums.find((a) => a.id === albumID);
    return header(album.title, items(album.items.length), 'close')
      + (album.items.length ? gridSlot('album') : '<p class="center quiet">This album is empty. Add to it from the Organize tab.</p>');
  }
  // DeleteAlbumView.swift
  const count = deleteAlbum()?.items.length || 0;
  if (!count) {
    return header('Delete album', items(0), 'close')
      + '<div class="center"><div class="message"><h3>Nothing to delete</h3><p>Swipe a photo or video up to put it here. It stays in your library until you delete it yourself.</p></div></div>';
  }
  return header('Delete album', items(count), 'close') + gridSlot('delete') + `<div class="footer raised">${state.selected.size
    ? `<button class="primary wide" data-act="putBack">Put back ${num(state.selected.size)}</button>`
    : `<p>To delete these, open the \u201cDelete\u201d album in Photos, select them, tap the trash and choose Delete, not Remove from Album. To keep any, select them here.</p>
       <button class="secondary wide" data-act="openPhotos">Open Photos</button>`}</div>`;
}

function viewerContent({ list, position }) {
  const date = list[position].date.toLocaleString('en-US', { dateStyle: 'long', timeStyle: 'short' });
  const names = albumsWith(list[position]).map((album) => album.title).join(', ');
  return header(`${num(position + 1)} / ${num(list.length)}`, names ? `${date} \u00b7 ${names}` : date, 'closeViewer') + '<div class="pager" data-pager="viewer"></div>';
}

const dialogContent = ({ mode }) => `<form class="dialog" role="dialog" aria-modal="true" aria-label="New album">
  <h3>New album</h3>${mode === 'file' ? '<p>The current photo or video will be added to it.</p>' : ''}
  <input name="title" placeholder="Album name" aria-label="Album name" autocomplete="off" maxlength="80">
  <div><button type="button" data-act="cancel">Cancel</button><button type="submit">${mode === 'file' ? 'Create and add' : 'Create'}</button></div></form>`;

// MARK: Rendering

function render() {
  const scrolls = {};
  document.querySelectorAll('[data-scroll]').forEach((el) => { scrolls[el.dataset.scroll] = [el.scrollTop, el.scrollLeft]; });
  const isReady = state.phase === 'ready';
  const screens = { home: homeScreen, organize: organizeScreen, photos: photosScreen, albums: albumsScreen };

  stopVideo();
  $('#screen').innerHTML = isReady ? screens[state.tab](false) : welcomeScreen();
  $('#tabs').hidden = !isReady;
  $('#tabs').innerHTML = Object.entries(TABS).map(([id, [title, name]]) =>
    `<button data-act="tab" data-id="${id}" ${id === state.tab ? 'aria-current="page"' : ''}>${icon(name)}${title}</button>`).join('');

  // Layers that were already open don't slide in again.
  const open = new Set([...$('#layers').children].map((el) => el.dataset.layer));
  const layer = (name, className, html) => `<div class="layer ${className} ${open.has(name) ? 'still' : ''}" data-layer="${name}">${html}</div>`;
  const covered = state.sheet || state.viewer || state.dialog;
  $('#layers').innerHTML =
    (state.sheet ? layer('sheet', 'sheet-layer', `<div class="shade" data-act="close"></div><div class="sheet" role="dialog" aria-modal="true"><span class="handle"></span>${sheetContent(state.sheet)}</div>`) : '')
    + (state.viewer ? layer('viewer', 'viewer', viewerContent(state.viewer)) : '')
    + (state.dialog ? layer('dialog', 'dialog-layer', dialogContent(state.dialog)) : '');
  $('#screen').inert = $('#tabs').inert = Boolean(covered);

  document.querySelectorAll('[data-grid]').forEach(mountGrid);
  document.querySelectorAll('[data-scroll]').forEach((el) => {
    const saved = scrolls[el.dataset.scroll];
    if (saved) [el.scrollTop, el.scrollLeft] = saved;
    el.redraw?.();
  });
  document.querySelectorAll('[data-pager]').forEach(mountPager);
  if (state.dialog) $('.dialog input').focus();
  history.replaceState(null, '', '#' + state.tab);
}

let toastTimer;
function toast(text) {
  $('#toast').textContent = text;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { $('#toast').textContent = ''; }, 3000);
}

// MARK: Pager (SwipePager.swift, VideoView.swift)

let pager;

function mountPager(element) {
  const isQueue = element.dataset.pager === 'queue';
  const list = isQueue ? state.queue : state.viewer.list;
  const position = isQueue ? state.position : state.viewer.position;
  const last = isQueue ? list.length : list.length - 1;
  const page = (i) => {
    if (i < 0 || i > last) return '';
    if (i === list.length) {
      return `<div class="page" data-offset="${i - position}">${message('tray', "You've reached the end",
        `${state.includeSorted ? `You've gone through all ${num(list.length)}.` : `${num(list.length)} skipped in this batch.`} Swipe right to go back, or start again from the first one.`, 'Start again', 'restart')}</div>`;
    }
    const item = list[i];
    const media = item.type === 'video' && item.url
      ? `<video src="${item.url}#t=0.1" preload="metadata" playsinline></video>`
      : `<img src="${picture(item)}" alt="${item.type === 'video' ? 'Video' : 'Photo'} ${i + 1} of ${list.length}" draggable="false">`;
    const controls = item.type === 'video'
      ? `<span class="play">${icon('play')}</span><span class="clock">${item.duration ? time(item.duration) : 'Video'}</span>` : '';
    const names = isQueue ? albumsWith(item).map((album) => album.title).join(', ') : '';
    const chip = names ? `<span class="in-album">${icon('check')}<span>In ${esc(names)}</span></span>` : '';
    return `<div class="page ${item.type}" data-offset="${i - position}">${media}${controls}${chip}</div>`;
  };
  element.innerHTML = [position - 1, position, position + 1].map(page).join('') + '<span class="hint"></span>';
  element.querySelectorAll('.page > img').forEach((img) => {
    img.onerror = () => img.replaceWith(Object.assign(document.createElement('p'), { className: 'quiet', textContent: "This couldn't be loaded." }));
  });
  pager = { element, isQueue, position, last, item: list[position], x: 0, y: 0 };
  place(false);

  let drag = null;
  element.onpointerdown = (event) => {
    if (state.busy || event.button || event.target.closest('button')) return;
    drag = { x: event.clientX, y: event.clientY, axis: null, trail: [[event.timeStamp, event.clientX, event.clientY]] };
    element.setPointerCapture(event.pointerId);
  };
  element.onpointermove = (event) => {
    if (!drag) return;
    const [dx, dy] = [event.clientX - drag.x, event.clientY - drag.y];
    drag.trail = [...drag.trail.slice(-5), [event.timeStamp, event.clientX, event.clientY]];
    if (!drag.axis) {
      if (Math.hypot(dx, dy) < 10) return;
      drag.axis = Math.abs(dy) > Math.abs(dx) && isQueue && pager.item ? 'y' : 'x';
    }
    if (drag.axis === 'x') {
      const isPastEdge = (position === 0 && dx > 0) || (position === last && dx < 0);
      pager.x = dx * (isPastEdge ? .3 : 1);
    } else {
      pager.y = dy;
    }
    place(false);
  };
  element.onpointercancel = () => { drag = null; pager.x = pager.y = 0; place(true); };
  element.onpointerup = (event) => {
    if (!drag) return;
    const { x, y, axis, trail } = drag;
    drag = null;
    if (!axis) { toggleVideo(); return; }
    // Counts a short flick as a full swipe, like iOS does.
    const elapsed = Math.max(1, event.timeStamp - trail[0][0]);
    const throwX = event.clientX - x + ((event.clientX - trail[0][1]) / elapsed) * 150;
    const throwY = event.clientY - y + ((event.clientY - trail[0][2]) / elapsed) * 150;
    if (axis === 'x') {
      const width = element.clientWidth;
      move(throwX < -width * .4 ? 1 : throwX > width * .4 ? -1 : 0);
    } else if (throwY < -120) {
      trashByGesture();
    } else {
      if (throwY > 120) { toggleFavorite(); }
      pager.y = 0;
      place(true);
      if (throwY > 120) wait(200).then(render);
    }
  };
}

function place(animated) {
  const { element, x, y } = pager;
  const width = element.clientWidth + 16;
  element.classList.toggle('animated', animated && !reduceMotion);
  element.querySelectorAll('.page').forEach((page) => {
    const offset = Number(page.dataset.offset);
    page.style.transform = `translate(${offset * width + x}px, ${offset === 0 ? y : 0}px)`;
  });
  const hint = $('.hint', element);
  hint.style.opacity = Math.abs(y) > 24 ? Math.min(1, Math.abs(y) / 120) : 0;
  hint.className = 'hint ' + (y < 0 ? 'danger' : '');
  hint.innerHTML = y < 0 ? icon('trash') + 'Delete' : icon('star') + 'Favorite';
}

async function move(by) {
  const target = Math.min(Math.max(0, pager.position + by), pager.last);
  const step = target - pager.position;
  pager.x = -step * (pager.element.clientWidth + 16);
  place(true);
  if (!step) return;
  state.busy = true;
  stopVideo();
  await wait(200);
  state.busy = false;
  if (pager.isQueue) state.position = target; else state.viewer.position = target;
  render();
}

async function trashByGesture() {
  if (isIn(current(), DELETE)) { pager.y = 0; place(true); toast('Already in Delete'); return; }
  state.busy = true;
  pager.y = -pager.element.clientHeight * 1.2;
  place(true);
  await wait(180);
  state.busy = false;
  fileIntoAlbum(DELETE);
  render();
}

/// Tapping an album adds the item, or takes it out if it's already there.
function tapAlbum(title) {
  if (state.busy || !current()) return;
  if (!isIn(current(), title)) { fileCurrent(title); return; }
  removeFromAlbum(title);
  render();
  toast(`Removed from ${title}`);
}

/// Shrinks the current item towards the albums, then files it.
async function fileCurrent(title) {
  if (state.busy || !current()) return;
  if (isIn(current(), title)) { toast(`Already in ${title}`); return; }
  state.busy = true;
  $('.page[data-offset="0"]')?.classList.add('filing');
  await wait(180);
  state.busy = false;
  fileIntoAlbum(title);
  render();
}

let playing;
function stopVideo() {
  clearInterval(playing?.timer);
  playing?.video?.pause();
  playing = null;
}

function toggleVideo() {
  const page = $('.page.video[data-offset="0"]', pager.element);
  if (!page) return;
  if (!playing) playing = { page, elapsed: 0, isOn: false, video: $('video', page) };
  playing.isOn = !playing.isOn;
  page.classList.toggle('playing', playing.isOn);
  clearInterval(playing.timer);
  if (playing.video) playing.isOn ? playing.video.play() : playing.video.pause();
  if (!playing.isOn) return;

  const session = playing;
  session.timer = setInterval(() => {
    // Sample videos are only a moving picture with a running clock.
    session.elapsed = session.video ? session.video.currentTime : session.elapsed + .25;
    const length = session.video ? session.video.duration || 0 : pager.item?.duration ?? state.viewer.list[state.viewer.position].duration;
    if (session.video ? session.video.ended : session.elapsed >= length) {
      session.elapsed = 0;
      session.isOn = false;
      page.classList.remove('playing');
      clearInterval(session.timer);
    }
    $('.clock', page).textContent = `${time(session.elapsed)} / ${time(length)}`;
  }, 250);
}

// MARK: Actions

const actions = {
  tab(id) { state.tab = id; state.goalMenu = false; },
  open(id) {
    state.groupID = id;
    state.history = [];
    state.position = 0;
    state.queue = [];
    rebuildQueue();
    state.sheet = null;
    state.tab = 'organize';
  },
  span(id) { state.span = id; },
  filter(id) { state.filter = id; delete gridSeen.library; resetScroll('grid-library'); },
  batchFilter(id) { state.batchFilter = id; delete gridSeen.batch; resetScroll('grid-batch'); },
  goalMenu() { state.goalMenu = !state.goalMenu; },
  goal(id) { state.goal.target = Number(id); state.goalMenu = false; },
  sheet(kind) { state.sheet = { kind }; state.batchFilter = 'all'; state.selected.clear(); gridSeen = {}; },
  groups() { actions.sheet('groups'); },
  close() { state.sheet = null; state.goalMenu = false; },
  closeViewer() { state.viewer = null; },
  favorite: toggleFavorite,
  undo,
  restart() { state.position = 0; },
  allow() { state.phase = 'ready'; },
  reload() { toast('Nothing new yet'); },
  openPhotos() { toast('The real app opens Photos here'); },
  putBack() { putBack(state.selected); state.sheet = null; },
  album(id) { state.sheet = { kind: 'album', albumID: id }; },
  newAlbum(id) { state.dialog = { mode: id === 'file' || state.sheet?.kind === 'albums' ? 'file' : 'empty' }; state.sheet = null; },
  cancel() { state.dialog = null; },
  pick(id) {
    const { title } = state.albums.find((a) => a.id === id);
    state.sheet = null;
    render();
    tapAlbum(title);
    return false;
  },
  file(_, { title }) { tapAlbum(title); return false; },
  includeSorted() {
    const wasAtEnd = !current();
    state.includeSorted = !state.includeSorted;
    rebuildQueue();
    if (wasAtEnd) state.position = 0;
  },
  grid(_, { gridName, index }) {
    const list = gridItems(gridName);
    const position = Number(index);
    if (gridName === 'batch' && state.queue.includes(list[position])) {
      state.position = state.queue.indexOf(list[position]);
      state.sheet = null;
    } else if (gridName === 'delete') {
      const { id } = list[position];
      if (!state.selected.delete(id)) state.selected.add(id);
    } else {
      state.viewer = { list, position };
    }
  },
};

const resetScroll = (name) => $(`[data-scroll="${name}"]`)?.removeAttribute('data-scroll');

document.addEventListener('click', (event) => {
  const button = event.target.closest('[data-act]');
  if (!button || button.disabled || state.busy) return;
  if (actions[button.dataset.act](button.dataset.id, button.dataset) !== false) render();
});

document.addEventListener('submit', (event) => {
  event.preventDefault();
  const title = new FormData(event.target).get('title').trim();
  const { mode } = state.dialog;
  state.dialog = null;
  if (title && mode === 'empty' && !albumTitled(title)) addAlbum(title);
  render();
  if (title && mode === 'file') fileCurrent(title);
});

document.addEventListener('keydown', (event) => {
  if (event.target.matches('input, select')) {
    if (event.key === 'Escape' && state.dialog) { state.dialog = null; render(); }
    return;
  }
  if (event.key === 'Escape') {
    if (state.viewer) state.viewer = null; else state.sheet = null;
    render();
    return;
  }
  const isSorting = state.phase === 'ready' && state.tab === 'organize' && !state.sheet && state.queue.length;
  if (state.busy || !(isSorting || state.viewer)) return;
  if (event.key === 'ArrowRight') move(1);
  if (event.key === 'ArrowLeft') move(-1);
  if (state.viewer || !current()) return;
  if (event.key === 'ArrowUp') { event.preventDefault(); trashByGesture(); }
  if (event.key === 'ArrowDown') { event.preventDefault(); toggleFavorite(); render(); }
});

addEventListener('resize', () => state && render());

// MARK: Mockup controls

const library = $('#library');
library.value = 'sample';
library.onchange = () => start(makeLibrary(library.value));
$('#reset').onclick = () => { location.hash = 'home'; library.value ||= 'sample'; start(makeLibrary(library.value)); };
$('#welcome').onclick = () => { state.phase = 'needsPermission'; state.sheet = state.viewer = state.dialog = null; render(); };
$('#pick').onclick = () => $('#files').click();
$('#files').onchange = (event) => {
  if (!event.target.files.length) return;
  const files = libraryFromFiles(event.target.files);
  library.value = '';
  start(files);
  for (const item of files.items.filter((i) => i.type === 'video')) {
    const video = document.createElement('video');
    video.preload = 'metadata';
    video.onloadedmetadata = () => { item.duration = video.duration; };
    video.src = item.url;
  }
};

start(makeLibrary('sample'));
