// Made-up photos and videos for the mockup. Each picture is drawn from a number,
// so the library looks the same after every refresh.

function random(seed) {
  let t = (seed + 1) * 0x6d2b79f5;
  return () => {
    t = (t + 0x6d2b79f5) | 0;
    let r = Math.imul(t ^ (t >>> 15), 1 | t);
    r = (r + Math.imul(r ^ (r >>> 7), 61 | r)) ^ r;
    return ((r ^ (r >>> 14)) >>> 0) / 4294967296;
  };
}

const pictures = new Map();

function picture(item) {
  if (item.url) return item.url;
  if (!pictures.has(item.seed)) {
    if (pictures.size > 1500) pictures.clear();
    pictures.set(item.seed, 'data:image/svg+xml,' + encodeURIComponent(draw(item)));
  }
  return pictures.get(item.seed);
}

function draw({ seed, width: w, height: h }) {
  const r = random(seed);
  const between = (a, b) => a + r() * (b - a);
  const hue = Math.floor(r() * 360);
  const color = (shift, s, l) => `hsl(${(hue + shift) % 360} ${s}% ${l}%)`;
  const circle = (x, y, size, fill) => `<circle cx="${x}" cy="${y}" r="${size}" fill="${fill}"/>`;
  const rect = (x, y, rw, rh, fill) => `<rect x="${x}" y="${y}" width="${rw}" height="${rh}" fill="${fill}"/>`;

  const scenes = [
    function hills() {
      let out = circle(between(w * .2, w * .8), h * .25, w * .08, color(40, 90, 82));
      for (let i = 0; i < 3; i++) {
        const y = h * (.45 + i * .17);
        out += `<path d="M0 ${y} Q${w * .25} ${y - between(40, 160)} ${w * .5} ${y} T${w} ${y - 30} V${h} H0Z" fill="${color(100, 35, 46 - i * 12)}"/>`;
      }
      return out;
    },
    function sea() {
      return circle(w * .5, h * .5, w * .12, color(30, 95, 75))
        + rect(0, h * .5, w, h * .3, color(180, 45, 42))
        + rect(0, h * .8, w, h * .2, color(20, 45, 70));
    },
    function city() {
      let out = '';
      for (let x = 0; x < w; x += w / 7) {
        const top = between(h * .25, h * .65);
        out += rect(x, top, w / 7 - 6, h - top, color(200, 25, between(18, 38)));
        for (let y = top + 24; y < h; y += 48) out += rect(x + 16, y, 18, 18, r() > .5 ? '#ffd98a' : '#00000040');
      }
      return out;
    },
    function plate() {
      let out = rect(0, 0, w, h, color(0, 30, 30)) + circle(w / 2, h / 2, w * .36, '#f4f1ea') + circle(w / 2, h / 2, w * .28, '#e6e1d6');
      for (let i = 0; i < 7; i++) out += circle(w / 2 + between(-w * .15, w * .15), h / 2 + between(-w * .15, w * .15), between(20, 60), color(i * 50, 65, 50));
      return out;
    },
    function note() {
      let out = rect(0, 0, w, h, '#f6f3e8');
      for (let y = h * .12; y < h * .85; y += 54) out += rect(w * .1, y, w * between(.35, .8), 16, '#8a8678');
      return out;
    },
    function person() {
      return circle(w / 2, h * .42, w * .17, color(20, 45, 72))
        + `<path d="M${w * .2} ${h} Q${w * .2} ${h * .62} ${w / 2} ${h * .62} T${w * .8} ${h}Z" fill="${color(150, 45, 42)}"/>`;
    },
  ];
  const scene = scenes[Math.floor(r() * scenes.length)]();
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}" width="${w}" height="${h}">
    <defs><linearGradient id="g" x2="0" y2="1"><stop stop-color="${color(0, 60, 62)}"/><stop offset="1" stop-color="${color(40, 65, 80)}"/></linearGradient></defs>
    <rect width="${w}" height="${h}" fill="url(#g)"/>${scene}</svg>`;
}

const bytes = (size) => (size < 1e6 ? `${Math.round(size / 1e3)} KB` : `${(size / 1e6).toFixed(1)} MB`);

/// What the details sheet shows. Invented for sample items. Your own files only
/// have what the browser knows about them.
function detailsOf(item) {
  if (item.file) {
    const isMeasured = item.width && item.height;
    return {
      name: item.file.name,
      type: item.file.type.split('/')[1]?.toUpperCase(),
      size: bytes(item.file.size),
      resolution: isMeasured ? resolution(item.width, item.height) : '',
    };
  }
  const r = random(item.seed + 50000);
  const isVideo = item.type === 'video';
  const isTall = item.height > item.width;
  const [long, short] = isVideo ? [1920, 1080] : [4032, 3024];
  const [lens, aperture, focal] = [
    ['Main camera', '\u0192/1.8', '24 mm'], ['Ultra wide camera', '\u0192/2.2', '13 mm'], ['Telephoto camera', '\u0192/2.8', '77 mm'],
  ][Math.floor(r() * 3)];
  return {
    name: `IMG_${String(1000 + (item.seed % 9000))}.${isVideo ? 'MOV' : 'HEIC'}`,
    type: isVideo ? 'QuickTime movie' : 'HEIC image',
    size: bytes(isVideo ? item.duration * 1.9e6 : 1.2e6 + r() * 3e6),
    resolution: isTall ? resolution(short, long) : resolution(long, short),
    frameRate: isVideo ? '30 fps' : '',
    camera: 'Apple iPhone 15 Pro',
    lens,
    aperture,
    focal,
    shutter: isVideo ? '' : `1/${[60, 120, 250, 500, 1000][Math.floor(r() * 5)]} s`,
    iso: isVideo ? '' : String([50, 80, 125, 200, 400, 800][Math.floor(r() * 6)]),
    location: r() < .7 ? `${(11 + r()).toFixed(4)}, ${(124 + r()).toFixed(4)}` : '',
  };
}

function resolution(width, height) {
  return `${width} \u00d7 ${height} (${((width * height) / 1e6).toFixed(1)} MP)`;
}

const DAY = 86400000;

function makeLibrary(kind) {
  const count = { sample: 600, large: 40000, empty: 0 }[kind];
  const r = random(7);
  const now = Date.now();
  const years = kind === 'large' ? 9 : 3;
  const items = [];

  for (let i = 0; i < count; i++) {
    // Squared, so recent weeks have more photos than old ones.
    let time = now - Math.pow(r(), 2) * years * 365 * DAY;
    if (i < 12) time = now - r() * 2 * DAY;
    if (i >= 12 && i < 20) {
      const lastYear = new Date(now);
      lastYear.setFullYear(lastYear.getFullYear() - 1 - (i % 2));
      time = lastYear.getTime() - r() * 60000;
    }
    const isVideo = r() < .12;
    const isTall = r() < .6;
    items.push({
      id: 'item-' + i,
      seed: i,
      date: new Date(time),
      type: isVideo ? 'video' : 'photo',
      duration: isVideo ? Math.round(4 + r() * 80) : 0,
      favorite: r() < .05,
      live: !isVideo && i % 3 === 0,
      width: isTall ? 900 : 1200,
      height: isTall ? 1200 : 900,
    });
  }

  const titles = ['Family', 'Food', 'Friends', 'Notes', 'Pets', 'School', 'Travel', 'Work'];
  const albums = count ? titles.map((title, i) => ({ id: 'album-' + i, title, items: [] })) : [];
  for (const item of items) {
    const isRecent = now - item.date < 40 * DAY;
    if (albums.length && r() < (isRecent ? .08 : .3)) {
      albums[Math.floor(r() * albums.length)].items.push(item.id);
    }
  }
  return { items, albums };
}

function libraryFromFiles(files) {
  const items = [...files].map((file, i) => ({
    id: 'file-' + i,
    date: new Date(file.lastModified),
    type: file.type.startsWith('video/') ? 'video' : 'photo',
    duration: 0,
    favorite: false,
    url: URL.createObjectURL(file),
    file,
  }));
  return { items, albums: [] };
}
