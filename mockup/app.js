// A browser copy of the iPhone app. Wording, screens and rules match the Swift
// code in ../Sources, so finished changes can be carried over.

const $ = (selector, root = document) => root.querySelector(selector);
const esc = (text) => String(text).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const num = (value) => value.toLocaleString('en-US');
const time = (seconds) => `${Math.floor(seconds / 60)}:${String(Math.round(seconds) % 60).padStart(2, '0')}`;
const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;
const wait = (ms) => new Promise((done) => setTimeout(done, reduceMotion ? 0 : ms));

const icons = {
  share: '<path d="M12 15V3M8 7l4-4 4 4M8 10H6v11h12V10h-2"/>',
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
  x: '<path d="M6 6l12 12M18 6L6 18"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  check: '<path d="M5 13l4 4L19 7"/>',
  tray: '<path d="M3 13l3-8h12l3 8v6H3zM3 13h5l1.5 3h5L16 13h5"/>',
  photo: '<rect x="3" y="4" width="18" height="16" rx="2"/><circle cx="8.5" cy="9.5" r="1.5"/><path d="M4 18l6-6 4 4 2-2 4 4"/>',
  calendar: '<rect x="4" y="5" width="16" height="15" rx="2"/><path d="M4 10h16M8 3v4M16 3v4"/>',
  updown: '<path d="M8 9l4-4 4 4M8 15l4 4 4-4"/>',
  live: '<circle cx="12" cy="12" r="2.5" fill="currentColor"/><circle cx="12" cy="12" r="6"/><circle cx="12" cy="12" r="9.5" stroke-dasharray=".1 3.7"/>',
  swap: '<path d="M8 20V4M4 8l4-4 4 4M16 4v16M12 16l4 4 4-4"/>',
  back: '<path d="M15 4l-8 8 8 8"/>',
  more: '<circle cx="12" cy="12" r="9"/><path d="M8 12h.01M12 12h.01M16 12h.01" stroke-width="2.4"/>',
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v6M12 7.5v.5"/>',
  play: '<path d="M8 5l11 7-11 7z" fill="currentColor"/>',
  video: '<path d="M3 6h12v12H3zM15 10l6-3v10l-6-3z" fill="currentColor"/>',
};
const icon = (name, extra = '') => `<svg class="icon ${extra}" viewBox="0 0 24 24" aria-hidden="true">${icons[name]}</svg>`;

// MARK: Model (SorterModel.swift, PhotoGroup.swift)

const DELETE = '[DELETE]';
const TABS = { home: ['Home', 'house'], organize: ['Organize', 'stack'], photos: ['Photos', 'grid'], albums: ['Albums', 'folder'] };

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
    albumOrder: [],
    groupID: 'everything',
    queue: [],
    position: 0,
    history: [],
    span: 'months',
    yearID: null,
    filter: 'timeline',
    layout: 'days',
    showsDeleted: true,
    batchFilter: 'all',
    includeSorted: false,
    albumID: null,
    sheet: null,
    viewer: null,
    info: null,
    picker: false,
    dialog: null,
    selected: new Set(),
    /// What's selected in a timeline, or null while not selecting.
    picked: null,
    /// The albums picked to combine, or null while not selecting.
    pickedAlbums: null,
    /// What was combined last, for Undo.
    combination: null,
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
const isDeleteTitle = (title) => title.replace(/\s/g, '').toLowerCase() === DELETE.replace(/\s/g, '').toLowerCase();
const isDeleteAlbum = (album) => isDeleteTitle(album.title);
const deleteAlbum = () => state.albums.find(isDeleteAlbum);
const sortingAlbums = () => state.albums.filter((album) => !isDeleteAlbum(album));
/// Whether a grid only has what's in the Delete album.
const showsDeleteAlbum = (grid) => grid === 'delete' || (grid === 'album' && state.albumID === deleteAlbum()?.id);
const isDeleted = (item) => Boolean(deleteAlbum()?.items.includes(item.id));
/// The albums an item is in, without the Delete album.
const albumsOf = (item) => albumsWith(item).filter((album) => !isDeleteAlbum(album));
const current = () => state.queue[state.position];
/// The open photo, or else the one being sorted.
const shownItem = () => (state.viewer ? state.viewer.list[state.viewer.position] : current());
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
  sortAlbums();
  return album;
}
/// The user's own order first, then the other albums by name.
function sortAlbums() {
  const place = (album) => { const at = state.albumOrder.indexOf(album.id); return at < 0 ? state.albumOrder.length : at; };
  state.albums.sort((a, b) => place(a) - place(b) || a.title.localeCompare(b.title, undefined, { numeric: true }));
}
const albumTitled = (title) => (isDeleteTitle(title) ? deleteAlbum() : null) || state.albums.find((a) => a.title.toLowerCase() === title.toLowerCase());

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
  state.history.push({ kind: 'added', item, album, position: state.position });
  state.bumped = album.title;
  setMembership(item, album, true);
  if (state.includeSorted) state.position += 1;
  else state.queue.splice(state.position, 1);
}

function removeFromAlbum(title) {
  const item = current();
  const album = albumTitled(title);
  state.history.push({ kind: 'removed', item, album, index: album.items.indexOf(item.id), position: state.position });
  setMembership(item, album, false);
}

function toggleFavorite() {
  const item = current();
  if (!item) return;
  state.history.push({ kind: 'favorite', item, was: item.favorite });
  item.favorite = !item.favorite;
  state.bumped = 'favorite';
}

function undo() {
  if (!canUndo()) return;
  const step = state.history.pop();
  if (step.kind === 'favorite') step.item.favorite = step.was;
  if (step.kind === 'added') setMembership(step.item, step.album, false);
  if (step.kind === 'removed') setMembership(step.item, step.album, true, step.index);

  if (!state.includeSorted && isSorted(step.item)) { rebuildQueue(); return; }
  const existing = state.queue.indexOf(step.item);
  state.position = existing >= 0 ? existing : Math.min(step.position ?? state.position, state.queue.length);
  if (existing < 0) state.queue.splice(state.position, 0, step.item);
}

/// Returns what's wrong with the name, or nothing if the album was renamed.
function renameAlbum(album, title) {
  if (!title) return 'Enter a name.';
  if (isDeleteTitle(title)) return 'That name is used for things you want to delete. Choose another one.';
  const existing = albumTitled(title);
  if (existing && existing !== album) return `There's already an album called \u201c${existing.title}\u201d.`;
  album.title = title;
  sortAlbums();
}

/// Changes any item, not only the one being sorted. Not part of Undo, because the
/// same button reverses it.
function setMember(item, title, isMember) {
  const album = albumTitled(title) || addAlbum(title);
  if (album.items.includes(item.id) === isMember) return;
  setMembership(item, album, isMember);
  state.history = state.history.filter((step) => step.item !== item);
  rebuildQueue();
}

function putBack(ids) {
  const album = deleteAlbum();
  album.items = album.items.filter((id) => !ids.has(id));
  for (const id of ids) countAlbum(id, -1);
  state.history = [];
  state.groups = makeGroups();
  rebuildQueue();
}

// CombineAlbums.swift. Adds everything first, and only then takes it out of the others.
function combineAlbums(albums, target) {
  const sources = albums.filter((album) => album !== target).map((album) => ({ album, ids: [...album.items] }));
  const added = [...new Set(sources.flatMap(({ ids }) => ids))].filter((id) => !target.items.includes(id))
    .sort((a, b) => state.byID.get(a).date - state.byID.get(b).date);
  for (const id of added) setMembership(state.byID.get(id), target, true);
  for (const { album, ids } of sources) for (const id of ids) setMembership(state.byID.get(id), album, false);
  state.combination = { target, sources, added };
  state.history = [];
}
function undoCombination() {
  const { target, sources, added } = state.combination;
  for (const { album, ids } of sources) for (const id of ids) if (!album.items.includes(id)) setMembership(state.byID.get(id), album, true);
  for (const id of added) if (target.items.includes(id)) setMembership(state.byID.get(id), target, false);
  state.combination = null;
  state.history = [];
  rebuildQueue();
}
const listed = (names) => new Intl.ListFormat('en').format(names);

// MARK: Shared pieces (Theme.swift, Grids.swift)

const bar = (done, total, extra = '') =>
  `<div class="bar ${extra}" data-key="bar" aria-hidden="true"><i data-key="fill" style="width:${total ? Math.min(100, (done / total) * 100) : 0}%"></i></div>`;

const header = (title, subtitle, close, extra = '') => `
  <header class="header"><div><h2>${esc(title)}</h2><p>${esc(subtitle)}</p></div>
  ${extra}${close ? `<button class="link" data-act="${close}">Done</button>` : ''}</header>`;

const message = (iconName, title, text, action, act, extra = '') => `
  <div class="message"><span class="tile">${icon(iconName)}</span><h3>${esc(title)}</h3><p>${esc(text)}</p>
  <button class="primary" data-act="${act}">${esc(action)}</button>${extra}</div>`;

const items = (count) => (count === 1 ? '1 item' : `${num(count)} items`);

/// PhotoMark.swift: almost black for what's in the Delete album, and a tiny folder for
/// what's in any other album.
/// The folder is black on a light picture and white on a dark one. `dim` is how much
/// of the picture's brightness is left.
/// `marksDeleted` is false inside the Delete album.
function mark(item, { dim = 1, marksDeleted = true } = {}) {
  if (!isSorted(item)) return '';
  if (marksDeleted && isDeleted(item)) return markDeleted;
  if (!albumsOf(item).length) return '';
  return `<span class="mark-album ${hasBlackIcon(item, dim) ? 'black' : ''}" data-mark="${item.id}" data-dim="${dim}">${icon('folder')}</span>`;
}
const markDeleted = `<span class="mark-deleted">${icon('trash')}</span>`;
const deletedCorner = (style) => `<span class="deleted-corner" style="${style}">${icon('trash')}</span>`;

function hasBlackIcon(item, dim) {
  if (item.corner === undefined) measureCorner(item);
  return item.corner * dim > .55;
}

/// Finds how light the corner behind the folder is, and then colors the folder.
async function measureCorner(item) {
  item.corner = 0;
  if (item.url && item.type === 'video') return;
  const image = new Image();
  image.src = picture(item);
  await image.decode();
  const side = Math.min(image.naturalWidth, image.naturalHeight);
  const spot = side * .16;
  const canvas = Object.assign(document.createElement('canvas'), { width: 4, height: 4 });
  const context = canvas.getContext('2d');
  context.drawImage(image, (image.naturalWidth + side) / 2 - spot, (image.naturalHeight - side) / 2, spot, spot, 0, 0, 4, 4);
  const { data } = context.getImageData(0, 0, 4, 4);
  for (let i = 0; i < data.length; i += 4) item.corner += (data[i] * .3 + data[i + 1] * .59 + data[i + 2] * .11) / 255 / 16;
  for (const element of document.querySelectorAll(`[data-mark="${item.id}"]`)) element.classList.toggle('black', item.corner * element.dataset.dim > .55);
}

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

const albumGrid = (act, item, list = sortingAlbums(), picked) => `<div class="scroll" data-scroll="albums-${act}"><div class="albums">
  ${list.map((album) => `<button data-act="${act}" data-id="${album.id}" class="${isIn(item, album.title) || picked?.has(album.id) ? 'member' : ''}" ${picked ? `aria-pressed="${picked.has(album.id)}"` : ''} aria-label="${esc(album.title)}, ${items(album.items.length)}${isIn(item, album.title) ? ', contains this item' : ''}">
    ${memberCover(album, item, picked?.has(album.id))}<b>${esc(album.title)}</b><small>${num(album.items.length)}</small></button>`).join('')}</div></div>`;

const memberCover = (album, item, isChecked = isIn(item, album.title)) => `<span class="cover">${cover(album)}${isDeleteAlbum(album) ? markDeleted : ''}${isChecked ? `<span class="tick">${icon('check')}</span>` : ''}</span>`;

/// Lets an album be held and dragged to another place, like in AlbumGrid.swift.
function mountAlbums(element) {
  const tiles = [...element.querySelectorAll('.albums button')];
  let drag = null;
  let timer;
  const slide = (tile, [x, y], scale = '') => { tile.style.transform = `translate(${x}px, ${y}px) ${scale}`; };

  const begin = (tile, pointer) => {
    const slots = tiles.map((el) => [el.offsetLeft, el.offsetTop]);
    const from = tiles.indexOf(tile);
    drag = { tile, slots, from, to: from, pointer, start: [...pointer], top: element.scrollTop };
    element.classList.add('reordering');
    tile.classList.add('dragged');
    follow();
    drag.frame = requestAnimationFrame(scrollAtEdge);
  };
  const follow = () => {
    const { tile, slots, from, pointer, start, top } = drag;
    const by = [pointer[0] - start[0], pointer[1] - start[1] + element.scrollTop - top];
    slide(tile, by, 'scale(1.08)');
    const [x, y] = [slots[from][0] + by[0], slots[from][1] + by[1]];
    const distance = ([slotX, slotY]) => Math.hypot(slotX - x, slotY - y);
    drag.to = slots.reduce((best, slot, i) => (distance(slot) < distance(slots[best]) ? i : best), 0);
    // The others close the gap it left and make room where it is now.
    tiles.forEach((other, i) => {
      if (other === tile) return;
      const slot = i > from && i <= drag.to ? i - 1 : i < from && i >= drag.to ? i + 1 : i;
      slide(other, [slots[slot][0] - slots[i][0], slots[slot][1] - slots[i][1]]);
    });
  };
  /// Scrolls while an album is held near the top or bottom, faster near the edge.
  const scrollAtEdge = () => {
    if (!drag) return;
    const box = element.getBoundingClientRect();
    const [above, below] = [drag.pointer[1] - box.top, box.bottom - drag.pointer[1]];
    const speed = above < 72 ? above / 72 - 1 : below < 72 ? 1 - below / 72 : 0;
    const before = element.scrollTop;
    element.scrollTop += Math.max(-1, Math.min(1, speed)) * 10;
    if (element.scrollTop !== before) follow();
    drag.frame = requestAnimationFrame(scrollAtEdge);
  };
  const end = async (isDropped) => {
    clearTimeout(timer);
    if (!drag) return;
    const { tile, slots, from, to, frame } = drag;
    drag = null;
    cancelAnimationFrame(frame);
    // Letting go isn't a tap on the album.
    swallowClick = true;
    setTimeout(() => { swallowClick = false; });
    state.busy = true;
    tile.classList.replace('dragged', 'dropped');
    const target = isDropped ? to : from;
    slide(tile, [slots[target][0] - slots[from][0], slots[target][1] - slots[from][1]]);
    if (!isDropped) tiles.forEach((other) => { if (other !== tile) slide(other, [0, 0]); });
    await wait(200);
    state.busy = false;
    const ids = tiles.map((el) => el.dataset.id);
    ids.splice(target, 0, ...ids.splice(from, 1));
    // The Organize screen leaves out the Delete album, so it keeps its place.
    const bin = deleteAlbum();
    if (bin && !ids.includes(bin.id)) ids.splice(state.albums.indexOf(bin), 0, bin.id);
    if (target !== from) { state.albumOrder = ids; sortAlbums(); }
    render();
  };

  element.onpointerdown = (event) => {
    const tile = event.target.closest('.albums button');
    if (!tile || event.button || state.busy) return;
    const pointer = [event.clientX, event.clientY];
    element.held = pointer;
    clearTimeout(timer);
    timer = setTimeout(() => { element.setPointerCapture(event.pointerId); begin(tile, element.held); }, 300);
  };
  element.onpointermove = (event) => {
    if (drag) { drag.pointer = [event.clientX, event.clientY]; follow(); return; }
    // Moving first is scrolling, not holding.
    if (element.held && Math.hypot(event.clientX - element.held[0], event.clientY - element.held[1]) > 10) clearTimeout(timer);
  };
  element.onpointerup = () => end(true);
  element.onpointercancel = () => end(false);
  element.addEventListener('touchmove', (event) => { if (drag) event.preventDefault(); }, { passive: false });
  element.oncontextmenu = (event) => event.preventDefault();
}
let swallowClick = false;

/// The Photos tab and albums are separated by day. Other grids aren't.
const isTimeline = (name) => name === 'library' || name === 'album';

/// Days, with a title for each, or one unbroken grid like in Apple's Photos.
/// The button shows the layout it switches to.
const layoutButton = () => (state.layout === 'days'
  ? `<button class="square accent" data-act="layout" data-id="grid" aria-label="Show as a grid">${icon('grid')}</button>`
  : `<button class="square accent" data-act="layout" data-id="days" aria-label="Separate by date">${icon('calendar')}</button>`);
// The Delete album is in the order things were put in, so days make no sense there.
const isByDay = (name) => isTimeline(name) && state.layout === 'days' && !showsDeleteAlbum(name);
const columnsOf = (name) => (isTimeline(name) && !isByDay(name) ? 3 : 4);

// Selection.swift
const selectButton = (count) => `<button data-act="select" ${count ? '' : 'disabled'}>Select</button>`;
const pickedTitle = () => (state.picked.size ? `${num(state.picked.size)} selected` : 'Select items');
const PICK_HINT = 'Tap items, or drag sideways';
const cancelButton = '<button class="link" data-act="stopSelecting">Cancel</button>';
const shownToPick = () => gridItems(state.tab === 'albums' ? 'album' : 'library');
const selectAllButton = () => `<button class="link" data-act="selectAll">${state.picked.size >= shownToPick().length ? 'Deselect all' : 'Select all'}</button>`;
const pickedItems = () => [...state.picked].map((id) => state.byID.get(id));
function selectionBar() {
  if (!state.picked) return '';
  const album = state.tab === 'albums' ? state.albums.find((a) => a.id === state.albumID) : null;
  const button = (act, name, title, extra = '') => `<button data-act="${act}" class="${extra}" ${state.picked.size ? '' : 'disabled'}>${icon(name)}${title}</button>`;
  const putsBack = (album && isDeleteAlbum(album)) || (state.picked.size && pickedItems().every(isDeleted));
  return `<div class="selection-bar">${button('picker', 'folder', 'Add to album')}${album && !isDeleteAlbum(album) ? button('removePicked', 'x', 'Take out') : ''}${button('sharePicked', 'share', 'Share')}${putsBack ? button('restorePicked', 'undo', 'Put back') : button('deletePicked', 'trash', 'Delete', 'danger')}</div>`;
}
function changePicked(title, isMember, result) {
  const count = items(state.picked.size);
  for (const item of pickedItems().sort((a, b) => a.date - b.date)) setMember(item, title, isMember);
  state.picked = null;
  toast(`${count} ${result}`);
}

const moreMenu = (content) => `<details class="more"><summary class="square" aria-label="More">${icon('more')}</summary><div>${content}</div></details>`;
const showDeletedToggle = () => `<button class="check" role="menuitemcheckbox" aria-checked="${state.showsDeleted}" data-act="showDeleted">Show deleted items${state.showsDeleted ? icon('check') : ''}</button>`;

const gridSlot = (name) => `<div class="grid-slot ${state.fresh === 'grid' ? 'fresh' : ''}"><div class="scroll grid" data-grid="${name}" data-scroll="grid-${name}"></div>
  ${isTimeline(name) ? `<div class="scrubber" aria-hidden="true"><span></span><i>${icon('updown')}</i></div>` : ''}</div>`;

// Made once, because creating one for every day is slow.
const monthTitle = new Intl.DateTimeFormat('en-US', { month: 'long', year: 'numeric' });
const shortDate = new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', year: 'numeric' });
const dayTitleFormat = new Intl.DateTimeFormat('en-US', { weekday: 'long', month: 'long', day: 'numeric' });

/// Splits a timeline into rows: month titles, day titles and lines of photos.
/// Other grids are only lines of photos.
function gridRows(name, list, cell) {
  const rows = [];
  let y = 0;
  const push = (height, row) => { rows.push({ y, height, ...row }); y += height; };
  const columns = columnsOf(name);
  const pushPhotos = (first, last) => {
    for (let i = first; i < last; i += columns) push(cell, { first: i, last: Math.min(i + columns, last) });
  };
  if (!isByDay(name)) {
    pushPhotos(0, list.length);
    return { rows, height: y };
  }
  const now = new Date();
  const dayOf = (date) => new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
  const today = dayOf(now);
  const yesterday = dayOf(new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1));
  let month = '';
  for (let first = 0; first < list.length;) {
    const { date } = list[first];
    const day = dayOf(date);
    let last = first + 1;
    while (last < list.length && dayOf(list[last].date) === day) last += 1;
    const title = monthTitle.format(date);
    const isNewMonth = title !== month;
    if (isNewMonth) push(rows.length ? 64 : 48, { month: title, index: first });
    month = title;
    const dayTitle = day === today ? 'Today' : day === yesterday ? 'Yesterday'
      : dayTitleFormat.format(date);
    push(isNewMonth ? 32 : 48, { day: dayTitle, index: first, isFirst: isNewMonth });
    pushPhotos(first, last);
    first = last;
  }
  return { rows, height: y };
}

/// Only draws the rows on screen, so 40,000 items stay fast.
function mountGrid(element) {
  const name = element.dataset.grid;
  const list = gridItems(name);
  const inner = document.createElement('div');
  element.append(inner);
  const columns = columnsOf(name);
  const cell = element.clientWidth / columns;
  const { rows, height } = gridRows(name, list, cell);
  inner.style.height = height + 'px';
  let shown = '';
  let lastTop;
  let settling;

  /// The first row that ends below a point.
  const rowAt = (y) => {
    let [low, high] = [0, rows.length];
    while (low < high) {
      const middle = (low + high) >> 1;
      if (rows[middle].y + rows[middle].height > y) high = middle; else low = middle + 1;
    }
    return low;
  };

  const photo = (i, y, isPassing) => {
    const item = list[i];
    const isSelected = name === 'delete' ? state.selected.has(item.id) : isTimeline(name) && Boolean(state.picked?.has(item.id));
    const isCurrent = name === 'batch' && item === current();
    const albums = name === 'batch' && isSorted(item) ? albumsWith(item) : [];
    const names = albums.map((album) => album.title).join(', ');
    const column = (i - rows[rowAt(y)].first) % columns;
    return `<button class="cell ${isSelected || isCurrent ? 'outlined' : ''}" data-act="grid" data-grid-name="${name}" data-index="${i}"
      aria-label="${item.type === 'video' ? 'Video' : 'Photo'} ${i + 1}${name === 'batch' ? (names ? `, in ${esc(names)}` : ', not in an album') : ''}" ${name === 'delete' ? `aria-pressed="${isSelected}"` : ''}
      style="width:${cell - 2}px;height:${cell - 2}px;transform:translate(${column * cell}px,${y}px)">
      ${isPassing ? '<span class="thumb"></span>' : thumb(item, true)}${mark(item, { marksDeleted: !showsDeleteAlbum(name) })}${isSelected ? `<span class="tick">${icon('check')}</span>` : ''}</button>`;
  };

  const draw = () => {
    const first = rowAt(element.scrollTop - 200);
    const last = Math.min(rows.length, rowAt(element.scrollTop + element.clientHeight + 200) + 1);
    if (shown === `${first}-${last}`) return;
    shown = `${first}-${last}`;
    // Pictures that are rushed past wait until the scrolling slows down.
    const isPassing = Math.abs(element.scrollTop - lastTop) > element.clientHeight;
    lastTop = element.scrollTop;
    clearTimeout(settling);
    if (isPassing) settling = setTimeout(element.redraw, 100);
    inner.innerHTML = rows.slice(first, last).map((row) => {
      const style = `style="height:${row.height}px;transform:translateY(${row.y}px)"`;
      if (row.month) return `<h3 class="month" ${style}>${row.month}</h3>`;
      if (row.day) return `<h4 class="day ${row.isFirst ? 'first' : ''}" ${style}>${row.day}</h4>`;
      let html = '';
      for (let i = row.first; i < row.last; i++) html += photo(i, row.y, isPassing);
      return html;
    }).join('');
  };
  if (name === 'batch' && !(name in gridSeen)) {
    const index = Math.max(0, list.indexOf(current()));
    const row = rows.find((r) => index < r.last);
    element.scrollTop = row.y - element.clientHeight / 2 + cell / 2;
    gridSeen[name] = true;
  }
  const rowOf = (index) => rows.find((row) => index < row.last);
  // Keeps the same photos on screen when the layout changes.
  if (state.keepIndex !== undefined && isTimeline(name)) {
    element.scrollTop = state.keepIndex ? rowOf(state.keepIndex).y : 0;
    state.keepIndex = undefined;
  }
  element.firstShown = () => {
    const row = rows[Math.min(rows.length - 1, rowAt(element.scrollTop + cell / 2))];
    return row.first ?? row.index;
  };
  /// Scrolls to an item if it's out of view, and returns where it is.
  element.reveal = (index) => {
    const row = rowOf(index);
    if (row.y < element.scrollTop || row.y + row.height > element.scrollTop + element.clientHeight) {
      element.scrollTop = row.y - (element.clientHeight - cell) / 2;
      element.redraw();
    }
    return $(`.cell[data-index="${index}"]`, element)?.getBoundingClientRect();
  };
  if (state.picked && isTimeline(name)) mountPicking(element, list);
  element.addEventListener('scroll', draw, { passive: true });
  element.redraw = () => { shown = ''; lastTop = element.scrollTop; draw(); };
  draw();
  if (isTimeline(name) && !showsDeleteAlbum(name)) {
    mountScrubber(element, (y) => {
      const row = rows[Math.min(rows.length - 1, rowAt(y))];
      return shortDate.format(list[row.first ?? row.index].date);
    });
  }
}

/// Dragging sideways selects everything from there to the finger. If it starts on
/// something selected, it takes those out instead.
function mountPicking(element, list) {
  let drag = null;
  const indexAt = (x, y) => document.elementFromPoint(x, y)?.closest('.cell')?.dataset.index;
  element.style.touchAction = 'pan-y';
  element.onpointerdown = (event) => { if (!event.button) drag = { x: event.clientX, y: event.clientY, from: indexAt(event.clientX, event.clientY) }; };
  element.onpointermove = (event) => {
    if (!drag?.from || !event.buttons) return;
    if (!drag.before) {
      const [dx, dy] = [Math.abs(event.clientX - drag.x), Math.abs(event.clientY - drag.y)];
      if (Math.hypot(dx, dy) < 10) return;
      // A swipe to scroll often starts a little sideways, so only a clear one selects.
      if (dx <= 2 * dy) { drag = null; return; }
      drag.before = new Set(state.picked);
      element.setPointerCapture(event.pointerId);
    }
    const to = indexAt(event.clientX, event.clientY);
    if (to === undefined || to === drag.to) return;
    drag.to = to;
    const [first, last] = [Number(drag.from), Number(to)].sort((a, b) => a - b);
    const isAdding = !drag.before.has(list[drag.from].id);
    state.picked = new Set(drag.before);
    for (const { id } of list.slice(first, last + 1)) isAdding ? state.picked.add(id) : state.picked.delete(id);
    element.redraw();
  };
  element.onpointerup = element.onpointercancel = () => {
    if (drag?.before) { swallowClick = true; setTimeout(() => { swallowClick = false; render(); }); }
    drag = null;
  };
}

/// The handle beside a timeline. It shows up while scrolling, with the date at
/// that height, and can be dragged to scroll through time.
function mountScrubber(element, dateAt) {
  const scrubber = $('.scrubber', element.parentElement);
  const [label, handle] = scrubber.children;
  const mounted = performance.now();
  const limit = element.scrollHeight - element.clientHeight;
  const track = element.clientHeight - scrubber.offsetHeight;
  if (limit <= 0) return;
  let grab = null;
  let timer;

  const show = () => {
    const part = Math.min(1, Math.max(0, element.scrollTop / limit));
    scrubber.style.transform = `translateY(${part * track}px)`;
    label.textContent = dateAt(element.scrollTop + part * element.clientHeight);
    scrubber.classList.add('on');
    clearTimeout(timer);
    if (grab === null) timer = setTimeout(() => scrubber.classList.remove('on'), 1500);
  };
  element.addEventListener('scroll', () => {
    // Putting the scroll position back after a redraw isn't the user scrolling.
    if (performance.now() - mounted > 100) show();
  }, { passive: true });
  handle.onpointerdown = (event) => {
    grab = event.clientY - scrubber.getBoundingClientRect().top;
    handle.setPointerCapture(event.pointerId);
    show();
  };
  handle.onpointermove = (event) => {
    if (grab === null) return;
    const y = event.clientY - grab - element.getBoundingClientRect().top;
    element.scrollTop = Math.min(1, Math.max(0, y / track)) * limit;
  };
  handle.onpointerup = handle.onpointercancel = () => { grab = null; show(); };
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
  // What was put in last comes first.
  if (name === 'delete') return inAlbum(deleteAlbum()).reverse();
  const hidden = new Set(state.showsDeleted ? [] : deleteAlbum()?.items);
  const shown = (list) => (hidden.size ? list.filter((item) => !hidden.has(item.id)) : list);
  if (name === 'album') {
    const album = state.albums.find((a) => a.id === state.albumID);
    // The Delete album itself always shows everything, and what was put in last first.
    if (isDeleteAlbum(album)) return inAlbum(album).reverse();
    return shown(inAlbum(album).sort((a, b) => b.date - a.date));
  }
  if (state.filter === 'videos') return shown(state.items.filter((i) => i.type === 'video'));
  if (state.filter === 'favorites') return shown(state.items.filter((i) => i.favorite));
  return shown(state.items);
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
  const upNext = state.items.filter((item) => !isSorted(item)).slice(0, 3);
  // Periods without photos are left out.
  const periods = recent.filter((g) => g.total);
  // This week and this month often have the same best photo.
  const covers = periods.reduce((used, g) => [...used, coverOf(g, used)], []);
  return top + `<div class="scroll" data-scroll="home"><div class="cards">
    <section class="card padded">
      <div class="hero"><div><h3 class="percent">${percent === 0 && everything.sorted ? '&lt;1' : percent}%</h3><p>${num(everything.sorted)} of ${num(everything.total)} sorted</p></div>
      ${upNext.length ? `<button class="fan" data-act="open" data-id="everything" tabindex="-1" aria-hidden="true">${upNext.map((item) => thumb(item)).reverse().join('')}</button>` : ''}</div>
      ${bar(everything.sorted, everything.total)}
      ${left ? `<button class="primary wide" data-act="open" data-id="everything">Sort ${num(left)} unsorted</button>`
        : `<p class="done">${icon('check')}Everything is sorted</p>`}
    </section>
    ${periods.length ? `<section><h3 class="section-title">Recent</h3><div class="recents">${periods.map((g, i) => groupCard(g, g.title, [covers[i]])).join('')}</div></section>` : ''}
    ${librarySection()}</div></div>`;
}

/// A photo from a period that isn't deleted, and a favorite if there is one.
function coverOf(group, used = []) {
  const own = state.items.filter((item) => group.contains(item.date) && !isDeleted(item));
  const best = [...own.filter((item) => item.favorite), ...own];
  return best.find((item) => !used.includes(item)) || best[0];
}

/// A period with a photo from it, how much is in it and how far you are.
function groupCard(g, title, photos) {
  const isDone = g.sorted === g.total;
  return `<button class="group-card" data-act="open" data-id="${g.id}" aria-label="${esc(g.title)}, ${num(g.sorted)} of ${num(g.total)} sorted">
    <span class="photos">${photos.map((item) => thumb(item)).join('')}</span>
    ${isDone ? `<span class="tick">${icon('check')}</span>` : ''}
    <span class="label"><b>${esc(title)}</b><small><i>${items(g.total)}</i><i>${isDone ? 'All sorted' : `${num(g.total - g.sorted)} left`}</i></small>${bar(g.sorted, g.total)}</span></button>`;
}

/// Months are shown one year at a time. Shorter years leave room below, so the page
/// doesn't jump when the year changes.
function librarySection() {
  const { months, years } = state.groups;
  const monthsOf = (year) => months.filter((month) => month.id.startsWith(`month-${year.title}-`));
  const at = Math.max(0, years.findIndex((year) => year.id === state.yearID));
  const isMonths = state.span === 'months';
  const step = (year, label) => (year ? `<button class="link" data-act="year" data-id="${year.id}" aria-label="Show ${year.title}">${label}</button>` : '<span></span>');
  const nav = isMonths ? `<div class="years">${step(years[at + 1], `${icon('left')}${years[at + 1]?.title}`)}<h3>${years[at].title}</h3>${step(years[at - 1], `${years[at - 1]?.title}${icon('right')}`)}</div>` : '';
  const rows = Math.max(...years.map((year) => Math.ceil(monthsOf(year).length / 2)));
  const cards = isMonths ? monthsOf(years[at]).map((g) => groupCard(g, g.title.split(' ')[0], [coverOf(g)]))
    // Each year shows a photo from up to four of its months.
    : years.map((g) => { const covers = monthsOf(g).map((month) => coverOf(month)).filter(Boolean).slice(0, 4); return groupCard(g, g.title, covers.length ? covers : [undefined]); });
  return `<section>${segments('span', { months: 'Months', years: 'Years' }, state.span)}${nav}
    <div class="group-cards ${isMonths ? 'two' : ''} ${state.fresh === 'rows' ? 'fresh' : ''}" ${isMonths ? `style="min-height:${rows * 140}px"` : ''}>${cards.join('')}</div></section>`;
}

const segments = (act, options, selected) => `<div class="segments">${Object.entries(options).map(([id, title]) =>
  `<button data-act="${act}" data-id="${id}" aria-pressed="${id === selected}">${title}</button>`).join('')}</div>`;

// OrganizeView.swift
function organizeScreen() {
  const group = openGroup();
  const item = current();
  const deleted = deleteAlbum()?.items.length || 0;
  const title = group.id === 'everything' && state.includeSorted ? 'Everything' : group.title;
  const place = item ? `<b>${num(state.position + 1)} / ${num(state.queue.length)}</b>${shortDate.format(item.date)}` : '';
  return `<div class="organize" data-key="organize">
    <div class="topbar">
      <button class="home" data-act="tab" data-id="home" aria-label="Back to home">${icon('left')}Home</button>
      <button class="pill" data-act="sheet" data-id="groups" aria-label="${esc(title)}, choose what to sort"><span>${esc(title)}</span>${icon('down')}</button>
      <button class="square ${state.bumped === DELETE ? 'bump' : ''}" data-act="sheet" data-id="delete" aria-label="${DELETE} album, ${items(deleted)}">${icon('trash')}
        ${deleted ? `<span class="badge">${deleted > 999 ? '999+' : deleted}</span>` : ''}</button>
    </div>
    ${bar(group.sorted, group.total, 'thin flat')}
    <div class="info">
      ${item ? `<button class="square ${item.favorite ? 'starred' : ''} ${state.bumped === 'favorite' ? 'bump' : ''}" data-act="favorite" aria-label="${item.favorite ? 'Remove from favorites' : 'Add to favorites'}">${icon('star')}</button>
        <button class="square" data-act="info" aria-label="Show details">${icon('info')}</button><span class="place">${place}</span>` : ''}
      ${group.total ? `<button class="switch" role="switch" aria-checked="${state.includeSorted}" data-act="includeSorted">Include sorted<i></i></button>` : ''}
    </div>
    ${group.total ? film(state.queue, state.position, 'jump', `<button class="film-grid" data-act="sheet" data-id="batch" aria-label="See all in this batch">${icon('grid')}See all</button>`) : ''}
    ${state.queue.length ? '<div class="pager" data-pager="queue" data-key="pager"></div>'
      : `<div class="center">${message('check', 'Nothing left to sort here', 'Everything in this batch is in an album.', 'Choose something else', 'groups',
        group.total ? '<button class="link" data-act="includeSorted">Show sorted ones</button>' : '')}</div>`}
    <div class="strip">
      <div class="split"><h3>Sort to album</h3>
        <button class="small" data-act="undo" ${canUndo() ? '' : 'disabled'}>${icon('undo')}Undo</button>
        <button class="small muted" data-act="sheet" data-id="albums" aria-label="Reorder albums">${icon('swap')}Reorder</button></div>
      <div class="strip-row ${item ? '' : 'off'}" ${item ? '' : 'inert'}>
        <div class="strip-scroll" data-scroll="strip">
          ${sortingAlbums().map((a) => `<button class="strip-item ${state.bumped === a.title ? 'bump' : ''}" data-act="file" data-title="${esc(a.title)}" aria-label="${esc(a.title)}${isIn(item, a.title) ? ', contains this item' : ''}">${memberCover(a, item)}<span class="name">${esc(a.title)}</span><small>${num(a.items.length)}</small></button>`).join('')}
          <button class="strip-item" data-act="newAlbum" data-id="file"><span class="tile accent">${icon('plus')}</span>New album</button>
        </div>
      </div>
    </div></div>`;
}

// Filmstrip.swift
const FILM_BLOCK = 30;
const FILM_STEP = 39;

/// The items around the current one, faded so the current one stands out.
/// Tapping one goes to it. The range moves on a block at a time, so most swipes
/// only slide the row along.
function film(list, position, act, button = '') {
  const block = Math.floor(position / FILM_BLOCK) * FILM_BLOCK;
  const first = Math.max(0, block - FILM_BLOCK);
  const frames = list.slice(first, block + FILM_BLOCK * 2).map((item, i) => {
    const index = first + i;
    const isCurrent = index === position;
    return `<button data-key="${item.id}" data-act="${act}" data-id="${index}" ${isCurrent ? 'class="now" aria-current="true"' : ''}
      aria-label="${item.type === 'video' ? 'Video' : 'Photo'} ${index + 1}">${thumb(item)}${mark(item, { dim: index === position ? 1 : .4, marksDeleted: !state.viewer || !showsDeleteAlbum(state.viewer.grid) })}</button>`;
  }).join('');
  return `<div class="film" data-key="film"><div class="film-scroll" data-key="frames" data-first="${first}" data-at="${Math.min(position, list.length - 1)}">${frames}</div>${button}</div>`;
}

// BrowseViews.swift
function photosScreen() {
  const empty = {
    timeline: 'Photos and videos you take or save will show up here.',
    videos: 'Videos you take or save will show up here.',
    favorites: 'Pull a photo or video down while sorting to make it a favorite.',
  };
  const count = gridItems('library').length;
  return (state.picked ? header(pickedTitle(), PICK_HINT, '', selectAllButton() + cancelButton)
    : header('Photos', items(count), '', layoutButton() + moreMenu(selectButton(count) + showDeletedToggle())))
    + `<div class="segments-wrap" ${state.picked ? 'inert' : ''}>${segments('filter', { timeline: 'Timeline', videos: 'Videos', favorites: 'Favorites' }, state.filter)}</div>`
    + (count ? gridSlot('library') : `<p class="center quiet">${empty[state.filter]}</p>`) + selectionBar();
}

function albumsScreen() {
  const album = state.albums.find((a) => a.id === state.albumID);
  if (album) {
    const count = gridItems('album').length;
    return `<div class="page-in ${state.isOpening ? 'opening' : ''}">
      <header class="header titled">${state.picked ? `<span>${selectAllButton()}</span>` : `<button class="home" data-act="back" aria-label="Back to albums">${icon('left')}Albums</button>`}
        <div><h2>${state.picked ? pickedTitle() : esc(album.title)}</h2><p>${state.picked ? PICK_HINT : items(count)}</p></div>
        <span class="tools">${state.picked ? cancelButton : (count && !isDeleteAlbum(album) ? layoutButton() : '') + moreMenu(`${selectButton(count)}${isDeleteAlbum(album) ? '' : showDeletedToggle()}<p>In Photos, look for \u201c${esc(album.title)}\u201d under Albums</p><button data-act="openPhotos">Open Photos</button><button data-act="rename" ${isDeleteAlbum(album) ? 'disabled' : ''}>Rename</button>`)}</span></header>
      ${count ? gridSlot('album') : `<p class="center quiet">${album.items.length ? 'Nothing to show. Deleted items are hidden.' : 'This album is empty. Add to it from the Organize tab.'}</p>`}${selectionBar()}</div>`;
  }
  const count = state.albums.length;
  const picked = state.pickedAlbums;
  if (picked) {
    const { size } = picked;
    // The Delete album can't be combined with others.
    return header(size ? `${size} selected` : 'Select albums', 'Tap the albums to combine', '', '<button class="link" data-act="stopAlbums">Cancel</button>')
      + albumGrid('pickAlbum', null, sortingAlbums(), picked)
      + `<div class="footer"><button class="primary wide" data-act="combine" ${size < 2 ? 'disabled' : ''}>${size < 2 ? 'Combine' : `Combine ${size} albums`}</button></div>`;
  }
  return header('Albums', count === 1 ? '1 album' : count ? `${num(count)} albums \u00b7 Hold and drag to reorder` : '0 albums', '',
    sortingAlbums().length > 1 ? moreMenu('<button data-act="selectAlbums">Select</button>') : '') + (count
    ? albumGrid('album', null, state.albums) + `<div class="footer">${combinedCard()}<button class="secondary wide" data-act="newAlbum" data-id="empty">${icon('plus')}New album</button></div>`
    : `<div class="center">${message('folder', 'No albums yet', 'Albums you create here also show up in the Photos app.', 'New album', 'newAlbum')}</div>`);
}

/// Says which albums were combined, and undoes it.
function combinedCard() {
  if (!state.combination) return '';
  const { target, sources } = state.combination;
  return `<div class="card combined"><div><b>${esc(listed(sources.map(({ album }) => album.title)))} combined into \u201c${esc(target.title)}\u201d</b><p>You can delete the empty albums in Photos.</p></div>
    <button class="link" data-act="undoCombine">Undo</button><button class="square" data-act="forgetCombine" aria-label="Close">${icon('x')}</button></div>`;
}

/// Asks which album to keep, and says what will happen first.
function combineSheet({ target, title = '', error }) {
  const albums = state.albums.filter((album) => state.pickedAlbums.has(album.id));
  const kept = albums.find((album) => album.id === target);
  const all = albums.flatMap((album) => album.items);
  const total = new Set(all).size;
  const shared = [...new Set(all)].filter((id) => albums.filter((album) => album.items.includes(id)).length > 1).length;
  const name = kept?.title ?? title.trim();
  const row = (id, label, detail, face) => `<button class="choice" data-act="combineInto" data-id="${id}" aria-pressed="${id === target}">${face}<span><b>${esc(label)}</b><small>${detail}</small></span>${id === target ? `<i class="tick">${icon('check')}</i>` : '<i class="radio"></i>'}</button>`;
  const fact = (name, text) => `<p>${icon(name)}<span>${text}</span></p>`;
  return header('Combine albums', 'Choose where everything goes', '', '<button class="link" data-act="close">Cancel</button>') + `<div class="scroll" data-scroll="combine"><div class="cards">
    <section class="card choices">${albums.map((album) => row(album.id, album.title, items(album.items.length), cover(album))).join('')}
      ${row('new', 'New album', 'Keeps none of these names', `<span class="thumb empty">${icon('plus')}</span>`)}
      ${target === 'new' ? `<input data-combine-title value="${esc(title)}" placeholder="Album name" aria-label="Album name" autocomplete="off" maxlength="80">` : ''}</section>
    <section class="facts">${fact('photo', `<span data-combine-name>${name ? `\u201c${esc(name)}\u201d` : 'The new album'}</span> will have ${items(total)}.`)}
      ${shared ? fact('stack', shared === 1 ? '1 of them is in more than one of these albums. It shows up once.' : `${num(shared)} of them are in more than one of these albums. They show up once.`) : ''}
      ${fact('folder', `${esc(listed(albums.filter((album) => album !== kept).map((album) => album.title)))} will be empty. To remove an empty album, delete it in the Photos app.`)}
      ${fact('check', "Your photos and videos aren't changed or deleted. You can undo this.")}</section></div></div>
    <div class="footer">${error ? `<p class="error" role="alert">${esc(error)}</p>` : ''}<button class="primary wide" data-act="doCombine">Combine</button></div>`;
}

function sheetContent({ kind }) {
  if (kind === 'combine') return combineSheet(state.sheet);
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
    return header('Albums', !state.picked && sortingAlbums().some((album) => isIn(shownItem(), album.title)) ? 'Tap to add or take out. Hold and drag to reorder.' : 'Tap to add. Hold and drag to reorder.', 'close') + (sortingAlbums().length
      ? albumGrid('pick', state.picked ? null : shownItem()) + `<div class="footer"><button class="secondary wide" data-act="newAlbum" data-id="file">${icon('plus')}New album</button></div>`
      : `<div class="center">${message('folder', 'No albums yet', 'Create one to start sorting into.', 'New album', 'newAlbum')}</div>`);
  }
  // DeleteAlbumView.swift
  const count = deleteAlbum()?.items.length || 0;
  if (!count) {
    return header(DELETE, items(0), 'close')
      + '<div class="center"><div class="message"><h3>Nothing to delete</h3><p>Swipe a photo or video up to put it here. It stays in your library until you delete it yourself.</p></div></div>';
  }
  return header(DELETE, items(count), 'close') + gridSlot('delete') + `<div class="footer raised">${state.selected.size
    ? `<button class="primary wide" data-act="putBack">Put back ${num(state.selected.size)}</button>`
    : `<p>To delete these, open the \u201c${DELETE}\u201d album in Photos, select them, tap the trash and choose Delete, not Remove from Album. To keep any, select them here.</p>
       <button class="secondary wide" data-act="openPhotos">Open Photos</button>`}</div>`;
}

function viewerContent({ list, position }) {
  const item = list[position];
  const names = albumsOf(item).map((album) => album.title).join(', ') || (isDeleted(item) ? '' : 'Not in an album');
  const back = `<button class="back" data-act="closeViewer" aria-label="Back">${icon('back')}</button>`;
  return header(item.date.toLocaleDateString('en-US', { dateStyle: 'long' }), `${item.date.toLocaleTimeString('en-US', { timeStyle: 'short' })}${names && ` \u00b7 ${names}`}`, '', photoActions(item)).replace('<div>', `${back}<div>`)
    + '<div class="pager" data-pager="viewer" data-key="pager"></div>' + film(list, position, 'jumpViewer');
}

// PhotoActions.swift
function photoActions(item) {
  const albums = albumsOf(item);
  return `<div class="actions"><button data-act="favoriteOpen" class="${item.favorite ? 'starred' : ''}" aria-label="${item.favorite ? 'Remove from favorites' : 'Add to favorites'}">${icon('star')}</button>
    <button data-act="info" aria-label="Show details">${icon('info')}</button>
    <details class="more"><summary aria-label="Albums">${icon('folder', albums.length ? 'solid' : '')}</summary><div>
      ${albums.length ? '' : '<p>Not in an album</p>'}
      ${albums.map((album) => `<div class="in">${icon('folder', 'solid')}<span>${esc(album.title)}</span><button data-act="unfile" data-title="${esc(album.title)}" aria-label="Remove from ${esc(album.title)}">${icon('x')}</button></div>`).join('')}
      <button class="add" data-act="picker">${icon('plus')}Add to album</button></div></details>
    <button data-act="toggleDeleted" class="${isDeleted(item) ? 'is-deleted' : ''}" aria-label="${isDeleted(item) ? 'Take out of' : 'Move to'} ${DELETE}">${icon('trash')}</button></div>`;
}

// InfoView.swift
function infoContent(item) {
  const details = detailsOf(item);
  const names = albumsWith(item).map((album) => album.title).join(', ');
  const rows = (list) => `<dl class="card">${list.filter(([, value]) => value).map(([name, value]) => `<div><dt>${name}</dt><dd>${esc(value)}</dd></div>`).join('')}</dl>`;
  return header('Details', item.date.toLocaleString('en-US', { dateStyle: 'full', timeStyle: 'short' }), 'closeInfo')
    + `<div class="scroll"><div class="cards">${rows([
      ['Name', details.name], ['Type', details.type], ['Size', details.size], ['Resolution', details.resolution],
      ['Length', item.duration ? time(item.duration) : ''], ['Frame rate', details.frameRate], ['Albums', names || 'Not in an album'],
    ])}${details.camera ? `<h3>Camera</h3>${rows([
      ['Camera', details.camera], ['Lens', details.lens], ['Aperture', details.aperture], ['Shutter speed', details.shutter], ['ISO', details.iso], ['Focal length', details.focal],
    ])}` : ''}${details.location ? `<h3>Location</h3><div class="map card" role="img" aria-label="Map"><i></i></div><p class="coordinates">${details.location}</p>` : ''}</div></div>
      <div class="footer raised"><p>The file you share includes its details, such as where it was taken.</p>
        <div class="pair">${state.viewer ? '<button class="secondary wide" data-act="organizeHere">Organize from here</button>' : ''}<button class="secondary wide" data-act="share">${icon('share')}Share</button></div></div>`;
}

const dialogContent = ({ mode, value = '', error, item }) => `<form class="dialog" role="dialog" aria-modal="true" aria-label="${mode === 'rename' ? 'Rename album' : 'New album'}">
  <h3>${mode === 'rename' ? 'Rename album' : 'New album'}</h3>${mode === 'picked' ? '<p>The selected items will be added to it.</p>' : mode === 'file' ? `<p>${item ? 'This' : 'The current'} photo or video will be added to it.</p>` : ''}
  ${error ? `<p class="error" role="alert">${esc(error)}</p>` : ''}
  <input name="title" value="${esc(value)}" placeholder="Album name" aria-label="Album name" autocomplete="off" maxlength="80">
  <div><button type="button" data-act="cancel">Cancel</button><button type="submit">${{ file: 'Create and add', picked: 'Create and add', rename: 'Rename' }[mode] || 'Create'}</button></div></form>`;

// MARK: Rendering

/// Puts new HTML in place of the old. Elements with a data-key that were already
/// there are updated instead of replaced, so they can glide to their new place.
function update(parent, html) {
  const next = typeof html === 'string' ? Object.assign(document.createElement('template'), { innerHTML: html }).content : html;
  const old = new Map([...parent.children].filter((el) => el.dataset.key).map((el) => [el.dataset.key, el]));
  const wanted = [...next.childNodes].map((node) => {
    const kept = node.dataset?.key && old.get(node.dataset.key);
    if (!kept) return node;
    for (const { name } of [...kept.attributes]) if (!node.hasAttribute(name)) kept.removeAttribute(name);
    for (const { name, value } of node.attributes) if (kept.getAttribute(name) !== value) kept.setAttribute(name, value);
    // The pager looks after its own cards.
    if (!('pager' in kept.dataset) && kept.innerHTML !== node.innerHTML) update(kept, node);
    return kept;
  });
  const staying = new Set(wanted);
  for (const child of [...parent.childNodes]) if (!staying.has(child)) child.remove();
  wanted.forEach((node, i) => { if (parent.childNodes[i] !== node) parent.insertBefore(node, parent.childNodes[i] || null); });
}

let albumsScroll;

/// Everything on the screen and its layers, but not layers on their way out.
const all = (selector) => document.querySelectorAll(`#screen ${selector}, #layers ${selector}`);

/// Lets a closed sheet, photo or dialog slide or fade away. It can't be used any
/// more, so nothing has to wait for it.
function sendAway(layer) {
  const scrolls = [...layer.querySelectorAll('.scroll')].map((el) => [el, el.scrollTop]);
  return () => {
    if (reduceMotion) return;
    layer.inert = true;
    layer.classList.remove('still');
    layer.classList.add('leaving');
    $('#ghosts').append(layer);
    for (const [el, top] of scrolls) el.scrollTop = top;
    setTimeout(() => layer.remove(), 240);
  };
}

/// Grows a photo out of its place in the grid, or shrinks it back into it.
function zoom(layer, item, from, isLeaving) {
  if (reduceMotion) return;
  const area = $('.pager', layer);
  const face = $('.page[data-offset="0"] .face', layer);
  const box = area.getBoundingClientRect();
  const size = fit(item, box.width, box.height);
  const side = Math.min(size.width, size.height);
  const middle = (rect) => [rect.x + rect.width / 2, rect.y + rect.height / 2];
  const full = { transform: 'none', clipPath: 'inset(0px)', opacity: 1 };
  let small = { transform: 'scale(.92)', clipPath: 'inset(0px)', opacity: 0 };
  if (from) {
    const [[x, y], [toX, toY]] = [middle(box), middle(from)];
    small = {
      transform: `translate(${toX - x}px, ${toY - y}px) scale(${from.width / side})`,
      clipPath: `inset(${(box.height - side) / 2}px ${(box.width - side) / 2}px)`,
      opacity: 1,
    };
  }
  area.style.overflow = 'visible';
  // A photo that was pulled down leaves from where the finger let go.
  const pulled = isLeaving && face.style.transform;
  if (pulled) {
    full.transform = pulled;
    if (!from) small.transform = `${pulled} scale(.92)`;
  }
  const run = face.animate(isLeaving ? [full, small] : [small, full], {
    duration: isLeaving ? 220 : 280, easing: 'cubic-bezier(.2, .7, .2, 1)', fill: isLeaving ? 'forwards' : 'none',
  });
  if (!isLeaving) run.onfinish = () => { area.style.overflow = ''; };
}

function render() {
  const scrolls = {};
  all('[data-scroll]').forEach((el) => { scrolls[el.dataset.scroll] = [el.scrollTop, el.scrollLeft]; });
  // Going back from an album returns to the same place in the list.
  albumsScroll = scrolls['albums-album'] ??= albumsScroll;
  const isReady = state.phase === 'ready';
  const screens = { home: homeScreen, organize: organizeScreen, photos: photosScreen, albums: albumsScreen };

  stopVideo();
  update($('#screen'), isReady ? screens[state.tab](false) : welcomeScreen());
  state.isOpening = false;
  state.fresh = state.bumped = null;
  $('#tabs').hidden = !isReady;
  $('#tabs').innerHTML = Object.entries(TABS).map(([id, [title, name]]) =>
    `<button data-act="tab" data-id="${id}" ${id === state.tab ? 'aria-current="page"' : ''}>${icon(name)}${title}</button>`).join('');

  // Layers that were already open don't slide in again.
  const open = new Set([...$('#layers').children].map((el) => el.dataset.layer));
  const layer = (name, className, html) => `<div class="layer ${className} ${open.has(name) ? 'still' : ''}" data-layer="${name}" ${name === 'viewer' ? 'data-key="viewer"' : ''}>${html}</div>`;
  const covered = state.sheet || state.picker || state.viewer || state.info || state.dialog;
  const leaving = [...$('#layers').children].filter((el) => !state[el.dataset.layer]).map((el) => [el, sendAway(el)]);
  update($('#layers'),
    (state.sheet ? layer('sheet', 'sheet-layer', `<div class="shade" data-act="close"></div><div class="sheet" role="dialog" aria-modal="true"><span class="handle"></span>${sheetContent(state.sheet)}</div>`) : '')
    + (state.viewer ? layer('viewer', 'viewer', viewerContent(state.viewer)) : '')
    + (state.picker ? layer('picker', 'sheet-layer', `<div class="shade" data-act="closePicker"></div><div class="sheet info-sheet" role="dialog" aria-modal="true"><span class="handle"></span>${sheetContent({ kind: 'albums' }).replace('data-act="close"', 'data-act="closePicker"')}</div>`) : '')
    + (state.info ? layer('info', 'sheet-layer', `<div class="shade" data-act="closeInfo"></div><div class="sheet info-sheet" role="dialog" aria-modal="true"><span class="handle"></span>${infoContent(state.info)}</div>`) : '')
    + (state.dialog ? layer('dialog', 'dialog-layer', dialogContent(state.dialog)) : ''));
  $('#screen').inert = $('#tabs').inert = Boolean(covered);

  for (const [, go] of leaving) go();
  all('[data-grid]').forEach(mountGrid);
  all('[data-scroll]').forEach((el) => {
    const saved = scrolls[el.dataset.scroll];
    if (saved) [el.scrollTop, el.scrollLeft] = saved;
    el.redraw?.();
  });
  all('[data-scroll^="albums-"]').forEach(mountAlbums);
  all('[data-pager]').forEach(mountPager);
  all('.film-scroll').forEach(centerFilm);
  if (state.zoomFrom) zoom($('#layers .viewer'), state.viewer.list[state.viewer.position], state.zoomFrom, false);
  if (state.zoomTo) {
    const { list, position, grid } = state.zoomTo;
    // The photo may have left the grid, or be in another place by now.
    const index = gridItems(grid).indexOf(list[position]);
    const layer = leaving.find(([el]) => el.dataset.layer === 'viewer')?.[0];
    if (layer) zoom(layer, list[position], index < 0 ? null : [...all(`[data-grid="${grid}"]`)][0]?.reveal(index), true);
  }
  state.zoomFrom = state.zoomTo = null;
  if (state.dialog) $('#layers .dialog input').select();
  history.replaceState(null, '', '#' + state.tab);
}

/// Slides the row of previews until the current one is in the middle.
function centerFilm(row) {
  const [first, at] = [Number(row.dataset.first), Number(row.dataset.at)];
  const isNew = row.shownFirst === undefined;
  // Previews were added or removed on the left, so what's on screen moved.
  if (!isNew) row.scrollLeft += (row.shownFirst - first) * FILM_STEP;
  row.shownFirst = first;
  const middle = 24 + (at - first) * FILM_STEP + ($('.now', row) ? 27 : 18);
  const left = Math.max(0, middle - row.clientWidth / 2);
  const isFar = Math.abs(left - row.scrollLeft) > row.clientWidth * 2;
  row.scrollTo({ left, behavior: isNew || isFar || reduceMotion ? 'instant' : 'smooth' });
}

let toastTimer;
function toast(text) {
  $('#toast').textContent = text;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { $('#toast').textContent = ''; }, 3000);
}

// MARK: Pager (SwipePager.swift, VideoView.swift)

let pager;

/// Draws the current item, the one before it and the next two. Cards that were
/// already there are kept, so they move to their new place without a flash.
function mountPager(element) {
  const isQueue = element.dataset.pager === 'queue';
  const list = isQueue ? state.queue : state.viewer.list;
  const position = isQueue ? state.position : state.viewer.position;
  const last = isQueue ? list.length : list.length - 1;
  const old = new Map([...element.querySelectorAll('.page')].map((page) => [page.dataset.page, page]));
  const wasShown = old.size > 0;
  if (!wasShown) element.innerHTML = '<span class="hint"></span>';

  for (let i = Math.max(0, position - 1); i <= Math.min(last, position + 2); i++) {
    const item = list[i];
    const id = item ? item.id : 'end';
    // A card that flew away starts over, instead of crossing the screen again.
    let page = old.get(id);
    if (page?.hasFlown) page = null; else old.delete(id);
    const isNew = !page;
    if (isNew) { page = item ? makePage(item) : endPage(); element.append(page); }
    page.dataset.offset = i - position;
    page.classList.toggle('entering', isNew && wasShown && i <= position);
    page.classList.toggle('new', isNew);
    if (!isQueue) $('.face', page).style.transform = '';
    $('.face', page).style.translate = $('.face', page).style.scale = '';
    if (!item) { $('.face', page).innerHTML = endMessage(); continue; }

    $('.face > img', page)?.setAttribute('alt', `${item.type === 'video' ? 'Video' : 'Photo'} ${i + 1} of ${list.length}`);
    const names = isQueue ? albumsWith(item).map((album) => album.title).join(', ') : '';
    $('.in-album', page)?.remove();
    $('.deleted-corner', page)?.remove();
    if (isDeleted(item)) {
      // In the photo's own corner. Full screen, the page is larger than it.
      const { width, height } = fit(item, element.clientWidth, element.clientHeight);
      const edge = isQueue ? '' : `right:${(element.clientWidth - width) / 2}px;top:${(element.clientHeight - height) / 2}px`;
      $('.face', page).insertAdjacentHTML('beforeend', deletedCorner(edge));
    } else if (names) $('.face', page).insertAdjacentHTML('beforeend', `<span class="in-album">${icon('folder', 'solid')}<span>${esc(names)}</span></span>`);
  }
  for (const page of old.values()) page.remove();
  pager = { element, isQueue, position, last, list, item: list[position], x: 0, y: 0, zoom: { scale: 1, x: 0, y: 0 } };
  showZoom(pager.zoom);
  place(wasShown);
  // New cards start out in their own shape instead of growing into it.
  void element.offsetWidth;
  element.querySelectorAll('.new').forEach((page) => page.classList.remove('new'));

  let drag = null;
  let pinch = null;
  let tapped = null;
  const fingers = new Map();
  const spread = () => {
    const [a, b] = [...fingers.values()];
    return { size: Math.max(1, Math.hypot(a[0] - b[0], a[1] - b[1])), at: fromMiddle((a[0] + b[0]) / 2, (a[1] + b[1]) / 2) };
  };
  element.onpointerdown = (event) => {
    if (state.busy || event.button || event.target.closest('button')) return;
    fingers.set(event.pointerId, [event.clientX, event.clientY]);
    if (fingers.size === 2 && pager.item) {
      element.onpointercancel(event, true);
      pinch = { start: { ...pager.zoom }, from: spread() };
      return;
    }
    if (fingers.size > 1) return;
    drag = { x: event.clientX, y: event.clientY, axis: null, trail: [[event.timeStamp, event.clientX, event.clientY]] };
    if (pager.item?.live) drag.timer = setTimeout(() => { if (drag && !drag.axis) { drag.isHeld = true; playLive(true); } }, 250);
    element.setPointerCapture(event.pointerId);
  };
  element.onpointermove = (event) => {
    if (fingers.has(event.pointerId)) fingers.set(event.pointerId, [event.clientX, event.clientY]);
    if (pinch) {
      const now = spread();
      const scale = pinch.start.scale * now.size / pinch.from.size;
      pinch.scale = scale;
      showZoom(scaled(pinch.start, scale < 1 ? 1 - (1 - scale) * .6 : Math.min(limits().largest, scale), pinch.from.at, now.at));
      return;
    }
    if (!drag || drag.isHeld) return;
    const [dx, dy] = [event.clientX - drag.x, event.clientY - drag.y];
    drag.trail = [...drag.trail.slice(-5), [event.timeStamp, event.clientX, event.clientY]];
    if (!drag.axis) {
      if (Math.hypot(dx, dy) < 10) return;
      clearTimeout(drag.timer);
      if (isZoomed()) { drag.axis = 'pan'; drag.zoom = { ...pager.zoom }; }
    }
    if (drag.axis === 'pan') {
      const inside = settled({ ...drag.zoom, x: drag.zoom.x + dx, y: drag.zoom.y + dy });
      const follow = (limit, value) => limit + (value - limit) * .4;
      showZoom({ scale: drag.zoom.scale, x: follow(inside.x, drag.zoom.x + dx), y: follow(inside.y, drag.zoom.y + dy) });
      return;
    }
    if (!drag.axis) {
      drag.axis = Math.abs(dy) <= Math.abs(dx) ? 'x' : !isQueue ? 'pull' : pager.item ? 'y' : 'x';
    }
    if (drag.axis === 'pull') { pull(dx, dy); return; }
    if (drag.axis === 'x') {
      const isPastEdge = (position === 0 && dx > 0) || (position === last && dx < 0);
      pager.x = dx * (isPastEdge ? .3 : 1);
    } else {
      pager.y = dy;
    }
    place(false);
  };
  element.onpointercancel = (event, keepsFingers) => { if (!keepsFingers) { fingers.clear(); if (pinch) { pinch = null; showZoom(settled(pager.zoom), true); } } clearTimeout(drag?.timer); if (drag?.isHeld) playLive(false); if (drag?.axis === 'pull') pull(0, 0, true); drag = null; pager.x = pager.y = 0; place(true); };
  element.onpointerup = (event) => {
    fingers.delete(event.pointerId);
    if (pinch) {
      const { start, scale } = pinch;
      pinch = null;
      if (!isQueue && start.scale === 1 && scale < .7) { actions.closeViewer(); render(); } else showZoom(settled(pager.zoom), true);
      return;
    }
    if (!drag) return;
    const { x, y, axis, trail, isHeld, zoom: drag0 } = drag;
    clearTimeout(drag.timer);
    drag = null;
    if (isHeld) { playLive(false); return; }
    if (!axis) {
      // Waits to see if a second tap follows, because that zooms.
      if (tapped) {
        clearTimeout(tapped);
        tapped = null;
        const at = fromMiddle(event.clientX, event.clientY);
        if (pager.item) showZoom(isZoomed() ? { scale: 1, x: 0, y: 0 } : settled(scaled(pager.zoom, limits().doubleTap, at, at)), true);
        return;
      }
      tapped = setTimeout(() => {
        tapped = null;
        if (pager.element !== element || !element.isConnected) return;
        if (pager.item?.type === 'video') toggleVideo();
        else if (!isQueue) $('#layers .viewer')?.classList.toggle('bare');
      }, 250);
      return;
    }
    // Counts a short flick as a full swipe, like iOS does.
    const elapsed = Math.max(1, event.timeStamp - trail[0][0]);
    const throwX = event.clientX - x + ((event.clientX - trail[0][1]) / elapsed) * 150;
    const throwY = event.clientY - y + ((event.clientY - trail[0][2]) / elapsed) * 150;
    if (axis === 'pan') {
      const { width } = settled.reach(drag0.scale);
      const [dx, dy] = [event.clientX - x, event.clientY - y];
      const by = Math.abs(dx) <= Math.abs(dy) ? 0
        : drag0.x <= 1 - width && drag0.x + dx < -width - 80 ? 1
          : drag0.x >= width - 1 && drag0.x + dx > width + 80 ? -1 : 0;
      if (by && position + by >= 0 && position + by <= last) { move(by); return; }
      showZoom(settled({ scale: drag0.scale, x: drag0.x + throwX, y: drag0.y + throwY }), true);
    } else if (axis === 'pull') {
      // Flicking the photo back to its place doesn't count.
      const isSameWay = throwY > 0 === event.clientY > y;
      if (isSameWay && Math.abs(throwY) > 120) { actions.closeViewer(); render(); } else pull(0, 0, true);
    } else if (axis === 'x') {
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

// MARK: Zoom (PhotoZoom.swift)

const isZoomed = () => pager.zoom.scale > 1.01;
const currentFace = () => $('.page[data-offset="0"] .face', pager.element);

/// A point on screen, measured from the middle of the photo when it isn't zoomed.
function fromMiddle(x, y) {
  const box = pager.element.getBoundingClientRect();
  return [x - box.x - box.width / 2, y - box.y - box.height / 2 + (pager.isQueue ? 8 : 0)];
}

/// The photo's size, and how far it can be zoomed.
function limits() {
  const [width, height] = [pager.element.clientWidth, pager.element.clientHeight];
  const photo = pager.isQueue ? cardSize(pager.position, 1) : fit(pager.item, width, height);
  const fill = Math.max(width / photo.width, height / photo.height);
  return { width, height, photo, largest: Math.max(5, fill * 2), doubleTap: Math.max(2.5, fill) };
}

/// Changes the scale so that what was at `from` ends up at `to`.
const scaled = (zoom, scale, from, to) => ({
  scale,
  x: to[0] - (from[0] - zoom.x) * scale / zoom.scale,
  y: to[1] - (from[1] - zoom.y) * scale / zoom.scale,
});

/// Where a zoomed photo comes to rest.
function settled(zoom) {
  if (zoom.scale <= 1.05) return { scale: 1, x: 0, y: 0 };
  const reach = settled.reach(zoom.scale);
  const clamp = (value, limit) => Math.min(limit, Math.max(-limit, value));
  const middle = pager.isQueue ? 8 : 0;
  return { scale: zoom.scale, x: clamp(zoom.x, reach.width), y: clamp(zoom.y - middle, reach.height) + middle };
}
/// How far the photo can be moved each way before its edge comes into view.
settled.reach = (scale) => {
  const { width, height, photo } = limits();
  return { width: Math.max(0, (photo.width * scale - width) / 2), height: Math.max(0, (photo.height * scale - height) / 2) };
};

function showZoom(zoom, animated = false) {
  const wasZoomed = isZoomed();
  pager.zoom = zoom;
  const face = currentFace();
  if (!face) return;
  face.classList.toggle('zooming', animated && !reduceMotion);
  face.style.scale = zoom.scale === 1 ? '' : zoom.scale;
  face.style.translate = zoom.x || zoom.y ? `${zoom.x}px ${zoom.y}px` : '';
  pager.element.classList.toggle('zoomed', isZoomed());
  if (!pager.isQueue && wasZoomed !== isZoomed()) $('#layers .viewer').classList.toggle('bare', isZoomed());
}

/// Moves the open photo with the finger and lets the grid show behind it.
function pull(x, y, animated = false) {
  const layer = $('#layers .viewer');
  const progress = Math.min(1, Math.abs(y) / 300);
  // Brings its place in the grid into view before the grid shows.
  const index = gridItems(state.viewer.grid).indexOf(pager.item);
  if (!layer.style.length && index >= 0) [...all(`[data-grid="${state.viewer.grid}"]`)][0]?.reveal(index);
  pager.element.classList.toggle('animated', animated && !reduceMotion);
  layer.classList.toggle('settling', animated);
  layer.style.setProperty('--page-shown', 1 - .8 * progress);
  layer.style.setProperty('--bars-shown', 1 - Math.min(1, progress * 3));
  pager.element.style.overflow = y ? 'visible' : '';
  $('.page[data-offset="0"] .face', pager.element).style.transform = x || y ? `translate(${x}px, ${y}px) scale(${1 - .3 * progress})` : '';
}

/// Live Photos play while they're held (LivePhotoView.swift). Here the picture
/// only moves a little.
function playLive(isOn) {
  $('.page[data-offset="0"]', pager.element)?.classList.toggle('live-on', isOn);
  clearInterval(liveTimer);
  if (!isOn) return;
  let beat = 0;
  playNote(beat);
  liveTimer = setInterval(() => playNote(++beat), 250);
}
let liveTimer;

/// Sample videos and Live Photos have no sound of their own, so a soft tune stands
/// in for it.
let audio;
function playNote(beat) {
  audio ??= new AudioContext();
  const [tone, volume] = [audio.createOscillator(), audio.createGain()];
  tone.type = 'triangle';
  tone.frequency.value = [262, 330, 392, 523, 440, 392, 330, 294][beat % 8];
  volume.gain.setValueAtTime(.12, audio.currentTime);
  volume.gain.exponentialRampToValueAtTime(.001, audio.currentTime + .3);
  tone.connect(volume).connect(audio.destination);
  tone.start();
  tone.stop(audio.currentTime + .3);
}

function makePage(item) {
  const page = document.createElement('div');
  page.className = `page ${item.type}`;
  page.dataset.page = item.id;
  const media = item.type === 'video' && item.url
    ? `<video src="${item.url}#t=0.1" preload="metadata" playsinline></video>`
    : `<img src="${picture(item)}" draggable="false">`;
  const controls = item.type === 'video'
    ? `<span class="play">${icon('play')}</span><span class="clock">${item.duration ? time(item.duration) : 'Video'}</span>`
    : item.live ? `<span class="clock live">${icon('live')}Live</span>` : '';
  page.innerHTML = `<div class="face">${media}${controls}</div>`;
  // The size of the user's own files is only known once they've loaded.
  const measure = (width, height) => {
    if (!item.file || item.width) return;
    item.width = width;
    item.height = height;
    if (pager?.element.contains(page)) place(false);
  };
  const [img, video] = [$('.face > img', page), $('.face > video', page)];
  if (video) video.onloadedmetadata = () => measure(video.videoWidth, video.videoHeight);
  if (img) {
    img.onload = () => measure(img.naturalWidth, img.naturalHeight);
    img.onerror = () => img.replaceWith(Object.assign(document.createElement('p'), { className: 'quiet', textContent: "This couldn't be loaded." }));
  }
  return page;
}

function endPage() {
  const page = document.createElement('div');
  page.className = 'page';
  page.dataset.page = 'end';
  page.innerHTML = '<div class="face"></div>';
  return page;
}

const endMessage = () => message('tray', "You've reached the end",
  `${state.includeSorted ? `You've gone through all ${num(state.queue.length)}.` : `${num(state.queue.length)} skipped in this batch.`} Swipe right to go back, or start again from the first one.`, 'Start again', 'restart');

/// The largest size with the item's own proportions that fits.
function fit(item, width, height) {
  if (!item?.width || !item.height) return { width, height };
  const scale = Math.min(width / item.width, height / item.height);
  return { width: item.width * scale, height: item.height * scale };
}

/// A card has the shape of its photo. While it's under another card it has that
/// card's shape, and it changes to its own as the top one moves away.
function cardSize(index, uncovered) {
  const { element, list } = pager;
  const [width, height] = [element.clientWidth - 24, element.clientHeight - 16];
  const own = fit(list[index], width, height);
  if (uncovered >= 1) return own;
  const top = fit(list[index - 1], width, height);
  const between = (a, b) => a + (b - a) * uncovered;
  return { width: between(top.width, own.width), height: between(top.height, own.height) };
}

/// Lays the pages out. Full screen, they're side by side. While sorting, they're
/// a stack of cards. The next one waits behind, the one after it
/// fades in under that, and the previous one waits off to the left so it can be
/// swiped back on top.
function place(animated) {
  const { element, isQueue, x, y, isFiling } = pager;
  const width = element.clientWidth;
  const turn = reduceMotion ? 0 : 1;
  const hasPrevious = pager.position > 0;
  const back = hasPrevious ? Math.min(1, Math.max(0, x) / width) : 0;
  const forward = isFiling ? 1 : Math.min(1, Math.max(-x / width, Math.abs(y) / element.clientHeight));
  const behind = (progress) => `translateY(${(1 - progress) * 24}px) scale(${.94 + progress * .06})`;
  element.classList.toggle('animated', animated && !reduceMotion);
  element.querySelectorAll('.page').forEach((page) => {
    const offset = Number(page.dataset.offset);
    page.style.zIndex = 2 - offset;
    if (isQueue) {
      // The third card stays hidden behind the second, so it takes its shape.
      const uncovered = { '-1': 1, 0: 1 - back }[offset] ?? (back ? 0 : forward);
      const { width: w, height: h } = cardSize(pager.position + Math.min(1, offset), uncovered);
      Object.assign($('.face', page).style, { width: `${w}px`, height: `${h}px` });
    }
    page.style.opacity = '';
    // Cards underneath are darker, so they aren't mixed up with the top one.
    const shade = { 0: back, 1: back ? 1 : 1 - forward, 2: 1 }[offset] ?? 0;
    $('.face', page).style.setProperty('--shade', isQueue ? shade * .65 : 0);
    if (!isQueue) {
      page.style.transform = `translateX(calc(${offset * 100}% + ${offset * 16 + x}px))`;
    } else if (offset === 2) {
      page.style.transform = behind(0);
      page.style.opacity = forward;
    } else if (offset === 1) {
      page.style.transform = behind(back ? 0 : forward);
      page.style.opacity = 1 - back;
    } else if (offset === -1) {
      page.style.transform = `translateX(${(back - 1) * 125}%) rotate(${(back - 1) * 10 * turn}deg)`;
    } else {
      page.style.transform = back ? behind(1 - back) : `translate(${x}px, ${y}px) rotate(${(x / width) * 8 * turn}deg)`;
    }
  });
  const hint = $('.hint', element);
  hint.style.opacity = Math.abs(y) > 24 ? Math.min(1, Math.abs(y) / 120) : 0;
  const putsBack = y < 0 && pager.item && isDeleted(pager.item);
  hint.className = 'hint ' + (y < 0 && !putsBack ? 'danger' : '');
  hint.innerHTML = putsBack ? icon('undo') + 'Put back' : y < 0 ? icon('trash') + 'Delete' : icon('star') + 'Favorite';
}

function move(by) {
  const target = Math.min(Math.max(0, pager.position + by), pager.last);
  pager.x = 0;
  if (target === pager.position) { place(true); return; }
  if (pager.isQueue) state.position = target; else state.viewer.position = target;
  render();
}

async function trashByGesture() {
  if (isIn(current(), DELETE)) {
    // It stays here, so it only slides back.
    pager.y = 0;
    place(true);
    removeFromAlbum(DELETE);
    await wait(200);
    render();
    toast(`Removed from ${DELETE}`);
    return;
  }
  state.busy = true;
  pager.y = -pager.element.clientHeight * 1.2;
  $('.page[data-offset="0"]', pager.element).hasFlown = true;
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

/// Shrinks the current item into the album it was put in, then files it.
async function fileCurrent(title) {
  if (state.busy || !current()) return;
  if (isIn(current(), title)) { toast(`Already in ${title}`); return; }
  state.busy = true;
  const page = $('.page[data-offset="0"]', pager.element);
  const tile = [...all('.strip-item')].find((el) => el.dataset.title === title)?.getBoundingClientRect();
  const [face, area] = [$('.face', page), pager.element.getBoundingClientRect()];
  const box = face.getBoundingClientRect();
  const x = tile ? Math.min(area.right, Math.max(area.left, tile.x + tile.width / 2)) : area.x + area.width / 2;
  face.style.transformOrigin = `${x - box.x}px ${area.bottom - box.y}px`;
  page.classList.add('filing');
  page.hasFlown = true;
  pager.isFiling = true;
  place(true);
  await wait(180);
  state.busy = false;
  fileIntoAlbum(title);
  render();
}

let playing;

/// The bar at the bottom of a video that has started. Dragging goes forward and back.
function showProgress({ page, elapsed, video }) {
  const clock = $('.clock', page);
  const length = video ? video.duration || 0 : pager.item.duration;
  if (!$('.track', clock)) {
    clock.classList.add('bar-on');
    clock.innerHTML = '<span></span><i class="track"><b></b></i><span></span>';
    const track = $('.track', clock);
    clock.onpointerdown = (event) => {
      event.stopPropagation();
      if (!event.composedPath().includes(track)) return;
      const session = playing;
      const go = ({ clientX }) => {
        const { left, width } = track.getBoundingClientRect();
        const end = session.video ? session.video.duration || 0 : pager.item.duration;
        session.elapsed = Math.min(1, Math.max(0, (clientX - left) / width)) * end;
        if (session.video) session.video.currentTime = session.elapsed;
        showProgress(session);
      };
      track.setPointerCapture(event.pointerId);
      session.isHeld = true;
      page.classList.add('scrubbing');
      session.video?.pause();
      go(event);
      track.onpointermove = go;
      track.onpointerup = track.onpointercancel = () => {
        track.onpointermove = track.onpointerup = track.onpointercancel = null;
        session.isHeld = false;
        page.classList.remove('scrubbing');
        if (session.isOn) session.video?.play();
      };
    };
  }
  const [now, , all] = clock.children;
  now.textContent = time(Math.floor(elapsed));
  all.textContent = time(length);
  $('b', clock).style.width = `${length ? Math.min(100, (elapsed / length) * 100) : 0}%`;
}
function stopVideo() {
  clearInterval(liveTimer);
  clearInterval(playing?.timer);
  if (!playing) return;
  const { page, video, length } = playing;
  page.classList.remove('playing');
  if (video) { video.pause(); video.currentTime = 0; }
  const clock = $('.clock', page);
  clock.classList.remove('bar-on');
  clock.onpointerdown = null;
  clock.textContent = length;
  playing = null;
}

function toggleVideo() {
  const page = $('.page.video[data-offset="0"]', pager.element);
  if (!page) return;
  if (!playing) playing = { page, elapsed: 0, isOn: false, video: $('video', page), length: $('.clock', page).textContent };
  playing.isOn = !playing.isOn;
  page.classList.toggle('playing', playing.isOn);
  clearInterval(playing.timer);
  if (playing.video) playing.isOn ? playing.video.play() : playing.video.pause();
  showProgress(playing);
  if (!playing.isOn) return;

  const session = playing;
  session.timer = setInterval(() => {
    if (session.isHeld) return;
    // Sample videos are only a moving picture with a running clock.
    if (!session.video) playNote(Math.round(session.elapsed * 4));
    session.elapsed = session.video ? session.video.currentTime : session.elapsed + .25;
    const length = session.video ? session.video.duration || 0 : pager.item?.duration ?? state.viewer.list[state.viewer.position].duration;
    if (session.video ? session.video.ended : session.elapsed >= length) {
      session.elapsed = 0;
      session.isOn = false;
      page.classList.remove('playing');
      clearInterval(session.timer);
    }
    showProgress(session);
  }, 250);
}

// MARK: Actions

const actions = {
  tab(id) {
    // Like in iOS, tapping the open tab goes back to its first screen.
    if (id === state.tab) state.albumID = null;
    state.tab = id;
    state.picked = null;
    state.pickedAlbums = null;
  },
  selectAlbums() { state.pickedAlbums = new Set(); },
  stopAlbums() { state.pickedAlbums = null; },
  pickAlbum(id) { if (!state.pickedAlbums.delete(id)) state.pickedAlbums.add(id); },
  combine() {
    const albums = state.albums.filter((album) => state.pickedAlbums.has(album.id));
    // Moves as little as possible.
    state.sheet = { kind: 'combine', target: albums.reduce((a, b) => (b.items.length > a.items.length ? b : a)).id };
  },
  combineInto(id) { state.sheet = { ...state.sheet, target: id, error: '' }; },
  doCombine() {
    const albums = state.albums.filter((album) => state.pickedAlbums.has(album.id));
    const { target } = state.sheet;
    const title = (state.sheet.title || '').trim();
    if (target === 'new') {
      const existing = title && albumTitled(title);
      const error = !title ? 'The new album needs a name.'
        : existing ? `There's already an album called \u201c${existing.title}\u201d. Choose another name.`
          : isDeleteTitle(title) ? 'That name is used for things you want to delete. Choose another one.' : '';
      if (error) { state.sheet.error = error; return; }
    }
    combineAlbums(albums, albums.find((album) => album.id === target) || addAlbum(title));
    state.sheet = null;
    state.pickedAlbums = null;
  },
  undoCombine: undoCombination,
  forgetCombine() { state.combination = null; },
  select() { state.picked = new Set(); },
  selectAll() {
    const list = shownToPick();
    state.picked = new Set(state.picked.size >= list.length ? [] : list.map((item) => item.id));
  },
  stopSelecting() { state.picked = null; },
  deletePicked() { changePicked(DELETE, true, `moved to ${DELETE}`); },
  restorePicked() { changePicked(DELETE, false, `taken out of ${DELETE}`); },
  removePicked() { const { title } = state.albums.find((a) => a.id === state.albumID); changePicked(title, false, `removed from ${title}`); },
  open(id) {
    state.groupID = id;
    state.history = [];
    state.position = 0;
    state.queue = [];
    rebuildQueue();
    state.sheet = null;
    state.tab = 'organize';
  },
  organizeHere() {
    const item = shownItem();
    state.viewer = state.info = null;
    actions.open('everything');
    const index = state.queue.indexOf(item);
    if (index >= 0) { state.position = index; return; }
    // It's in an album already, so it isn't part of the batch.
    const next = state.queue.findIndex((i) => i.date <= item.date);
    state.position = next >= 0 ? next : state.queue.length;
    toast(next >= 0 ? 'Already in an album. This is the next one that isn\'t.' : 'Everything after that one is in an album.');
  },
  span(id) { state.span = id; state.fresh = 'rows'; },
  year(id) { state.yearID = id; state.fresh = 'rows'; },
  layout(id) {
    if (id === state.layout) return;
    state.keepIndex = $('#screen [data-grid]')?.firstShown();
    state.layout = id;
    state.fresh = 'grid';
    resetScroll('grid-library');
    resetScroll('grid-album');
  },
  filter(id) { state.filter = id; state.fresh = 'grid'; delete gridSeen.library; resetScroll('grid-library'); },
  batchFilter(id) { state.batchFilter = id; state.fresh = 'grid'; delete gridSeen.batch; resetScroll('grid-batch'); },
  sheet(kind) { state.sheet = { kind }; state.batchFilter = 'all'; state.selected.clear(); gridSeen = {}; },
  groups() { actions.sheet('groups'); },
  close() { state.sheet = null; },
  closeViewer() { state.zoomTo = state.viewer; state.viewer = null; },
  favorite: toggleFavorite,
  undo,
  restart() { state.position = 0; },
  jump(index) { state.position = Number(index); },
  jumpViewer(index) { state.viewer.position = Number(index); },
  info() { state.info = state.viewer ? state.viewer.list[state.viewer.position] : current(); },
  closeInfo() { state.info = null; },
  rename() {
    const album = state.albums.find((a) => a.id === state.albumID);
    state.dialog = { mode: 'rename', album, value: album.title };
  },
  allow() { state.phase = 'ready'; },
  reload() { toast('Nothing new yet'); },
  sharePicked() { state.picked = null; toast('The real app opens the share sheet here'); },
  share() { toast('The real app opens the share sheet here'); },
  openPhotos() { toast('The real app opens Photos here'); },
  putBack() { putBack(state.selected); state.sheet = null; },
  album(id) { state.albumID = id; state.isOpening = true; },
  back() { state.albumID = null; },
  newAlbum(id) { state.dialog = { mode: state.picked ? 'picked' : id === 'file' || state.sheet?.kind === 'albums' ? 'file' : 'empty', item: state.viewer && shownItem() }; state.sheet = null; state.picker = false; },
  showDeleted() { state.showsDeleted = !state.showsDeleted; state.fresh = 'grid'; },
  picker() { state.picker = true; },
  closePicker() { state.picker = false; },
  unfile(_, { title }) { setMember(shownItem(), title, false); toast(`Removed from ${title}`); render(); $('.actions .more').open = true; return false; },
  favoriteOpen() {
    const item = shownItem();
    item.favorite = !item.favorite;
    state.history = state.history.filter((step) => step.item !== item);
    toast(item.favorite ? 'Added to favorites' : 'Removed from favorites');
  },
  toggleDeleted() {
    const wasDeleted = isDeleted(shownItem());
    setMember(shownItem(), DELETE, !wasDeleted);
    toast(wasDeleted ? `Taken out of ${DELETE}` : `Moved to ${DELETE}`);
  },
  cancel() { state.dialog = null; },
  pick(id) {
    const { title } = state.albums.find((a) => a.id === id);
    if (state.picked) { changePicked(title, true, `added to ${title}`); state.picker = false; return true; }
    if (state.viewer) {
      const isMember = isIn(shownItem(), title);
      setMember(shownItem(), title, !isMember);
      toast(isMember ? `Removed from ${title}` : `Added to ${title}`);
      state.picker = false;
      return true;
    }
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
  grid(_, { gridName, index }, button) {
    const list = gridItems(gridName);
    const position = Number(index);
    if (gridName === 'batch' && state.queue.includes(list[position])) {
      state.position = state.queue.indexOf(list[position]);
      state.sheet = null;
    } else if (gridName === 'delete') {
      const { id } = list[position];
      if (!state.selected.delete(id)) state.selected.add(id);
    } else if (state.picked) {
      const { id } = list[position];
      if (!state.picked.delete(id)) state.picked.add(id);
    } else {
      state.viewer = { list, position, grid: gridName };
      state.zoomFrom = button.getBoundingClientRect();
    }
  },
};

const resetScroll = (name) => $(`[data-scroll="${name}"]`)?.removeAttribute('data-scroll');

document.addEventListener('click', (event) => {
  const menu = $('.more[open]');
  if (menu && !menu.contains(event.target)) menu.open = false;
  const button = event.target.closest('[data-act]');
  if (!button || button.disabled || state.busy || swallowClick) return;
  if (actions[button.dataset.act](button.dataset.id, button.dataset, button) !== false) render();
});

document.addEventListener('input', ({ target }) => {
  if (!target.matches('[data-combine-title]')) return;
  state.sheet.title = target.value;
  $('#layers [data-combine-name]').textContent = target.value.trim() ? `\u201c${target.value.trim()}\u201d` : 'The new album';
});

document.addEventListener('submit', (event) => {
  event.preventDefault();
  const title = new FormData(event.target).get('title').trim();
  const { mode, album, item } = state.dialog;
  if (mode === 'rename') {
    const error = renameAlbum(album, title);
    state.dialog = error ? { mode, album, value: title, error } : null;
    render();
    return;
  }
  state.dialog = null;
  if (title && mode === 'picked') { changePicked(title, true, `added to ${title}`); render(); return; }
  if (title && item) { setMember(item, title, true); toast(`Added to ${title}`); render(); return; }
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
    if (state.picker) state.picker = false; else if (state.info) state.info = null; else if (state.viewer) actions.closeViewer(); else state.sheet = null;
    render();
    return;
  }
  const isSorting = state.phase === 'ready' && state.tab === 'organize' && !state.sheet && state.queue.length;
  if (state.busy || state.info || state.picker || !(isSorting || state.viewer)) return;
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
$('#welcome').onclick = () => { state.phase = 'needsPermission'; state.sheet = state.viewer = state.info = state.dialog = null; state.picker = false; render(); };
$('#pick').onclick = () => $('#files').click();
$('#files').onchange = (event) => {
  if (!event.target.files.length) return;
  const files = libraryFromFiles(event.target.files);
  library.value = '';
  start(files);
  for (const item of files.items.filter((i) => i.type === 'video')) {
    const video = document.createElement('video');
    video.preload = 'metadata';
    video.onloadedmetadata = () => { item.duration = video.duration; item.width = video.videoWidth; item.height = video.videoHeight; };
    video.src = item.url;
  }
};

start(makeLibrary('sample'));
