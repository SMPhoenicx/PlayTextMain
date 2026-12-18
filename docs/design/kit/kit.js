/*
 * PlayText design kit: SVG primitives for mockups, one per PieceArt/BoardDrawing
 * draw block, with the same proportions. Colors come from tokens.json, the same
 * numbers Theme+Play.swift uses (DesignTokensTests keeps them in sync).
 *
 *   <script src="kit/kit.js"></script>
 *   PTKit.load('kit/tokens.json').then(kit => { el.innerHTML = kit.screen(...) })
 *
 * Pages that fetch tokens.json must be served over http (python3 -m http.server),
 * not opened as file://. Every primitive returns an SVG string; compose them and
 * set innerHTML. Map to Swift: see DESIGN_SYSTEM.md, "Mockup to code".
 */
(function (root) {
  'use strict';

  // ---------- OKLCH, ported from PlayTextUI/Theme/OKLCH.swift ----------
  const enc = x => { x = Math.min(Math.max(x, 0), 1); return x <= 0.0031308 ? 12.92 * x : 1.055 * Math.pow(x, 1 / 2.4) - 0.055; };
  const dec = x => { x = Math.min(Math.max(x, 0), 1); return x <= 0.04045 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4); };
  function srgb(l, c, h) {
    const r = h * Math.PI / 180, a = c * Math.cos(r), b = c * Math.sin(r);
    const L = Math.pow(l + 0.3963377774 * a + 0.2158037573 * b, 3);
    const M = Math.pow(l - 0.1055613458 * a - 0.0638541728 * b, 3);
    const S = Math.pow(l - 0.0894841775 * a - 1.2914855480 * b, 3);
    return [enc(4.0767416621 * L - 3.3077115913 * M + 0.2309699292 * S),
            enc(-1.2684380046 * L + 2.6097574011 * M - 0.3413193965 * S),
            enc(-0.0041960863 * L - 0.7034186147 * M + 1.7076147010 * S)];
  }
  function oklch(r, g, b) {
    r = dec(r); g = dec(g); b = dec(b);
    const L = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    const M = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    const S = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    const l = 0.2104542553 * L + 0.7936177850 * M - 0.0040720468 * S;
    const A = 1.9779984951 * L - 2.4285922050 * M + 0.4505937099 * S;
    const B = 0.0259040371 * L + 0.7827717662 * M - 0.8086757660 * S;
    const d = Math.atan2(B, A) * 180 / Math.PI;
    return [l, Math.hypot(A, B), d < 0 ? d + 360 : d];
  }
  const hex2 = v => Math.round(v * 255).toString(16).padStart(2, '0');
  const toHex = rgb => '#' + rgb.map(hex2).join('');
  const fromHex = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255);
  const n = v => +(+v).toFixed(2);

  function build(T) {
    const A = T.app, P = A.pieces, X = T.proposed;
    const css = t => { const h = toHex(srgb(t.l, t.c, t.h)); return t.a == null || t.a === 1 ? h : `rgba(${fromHex(h).map(v => Math.round(v * 255)).join(',')},${t.a})`; };

    const kit = { tokens: T, n };
    /** An app token by name ('brand', 'bone', …) as a CSS color. */
    kit.c = name => { const t = A.colors[name]; if (!t) throw new Error('No token ' + name); return css(t); };
    kit.oklch = (l, c, h, a) => css({ l, c, h, a });
    /** A tokens.json OKLCH object ({ l, c, h, a? }) as a CSS color, for `proposed` values. */
    kit.color = t => css(t);
    /** Black or white at an alpha: the overlays Theme+Play builds with black(_:) and white(_:). */
    kit.black = a => `rgba(0,0,0,${a})`;
    kit.white = a => `rgba(255,255,255,${a})`;
    /** Any hex shifted in OKLCH lightness: PieceArt's chip edge is shift(base, -0.12). */
    kit.shift = (hex, dl) => { const [l, c, h] = oklch(...fromHex(hex)); return toHex(srgb(l + dl, c, h)); };
    /** A per-game accent shade ('tile', 'marking', 'coloredSlab', …) at `hue`. */
    kit.accent = (shade, hue, o = {}) => { const s = A.accents[shade]; return css({ l: s.l + (o.lift || 0), c: o.chroma ?? s.c, h: hue }); };
    kit.game = code => A.games[code];
    /** Slab, ledge and well colors for a board style or a game code, as Theme.slab/slabLedge/wells. */
    kit.boardColors = style => {
      if (typeof style === 'string') style = A.games[style].board;
      if (style.style === 'colored') {
        const o = { lift: style.lift || 0 };
        return { slab: kit.accent('coloredSlab', style.hue, o), ledge: kit.accent('coloredLedge', style.hue, o),
                 well: kit.accent('coloredWell', style.hue, o), wellShadow: kit.accent('coloredWellShadow', style.hue, o) };
      }
      return { slab: kit.c('bone'), ledge: kit.c('boneLedge'), well: kit.c('well'), wellShadow: kit.c('wellShadow') };
    };

    let uid = 0;
    const id = p => p + (uid++);
    const F = "'Bricolage Grotesque', Figtree, system-ui, sans-serif", B = "Figtree, system-ui, sans-serif";
    kit.fonts = { display: F, body: B };

    // ---------- text ----------
    /** Text on the felt. o: anchor ('middle'), ramp (a tokens font name), size, color, alpha. */
    kit.text = (x, y, s, o = {}) => {
      const f = A.fonts[o.ramp || 'caption'];
      const fam = f.family === 'figtree' ? B : F;
      const w = { regular: 400, medium: 500, semibold: 600, bold: 700, extraBold: 800 }[f.weight];
      return `<text x="${n(x)}" y="${n(y)}" text-anchor="${o.anchor || 'middle'}" font-family="${fam}" font-weight="${w}" font-size="${n(o.size || f.size)}" fill="${o.color || kit.c('ink')}"${o.alpha != null ? ` fill-opacity="${o.alpha}"` : ''}>${s}</text>`;
    };

    // ---------- table ----------
    /** The felt: radial gradient feltHi → background → feltLo (UIUX §11 rule 1). `base` hex overrides it for a card-room felt. */
    const feltStops = base => base ? [kit.shift(base, 0.07), base, kit.shift(base, -0.07)] : [kit.c('feltHi'), kit.c('background'), kit.c('feltLo')];
    kit.felt = (w, h, base) => {
      const g = id('felt'), [hi, mid, lo] = feltStops(base);
      return `<defs><radialGradient id="${g}" cx="50%" cy="40%" r="75%"><stop offset="0" stop-color="${hi}"/><stop offset=".6" stop-color="${mid}"/><stop offset="1" stop-color="${lo}"/></radialGradient></defs><rect width="${w}" height="${h}" fill="url(#${g})"/>`;
    };
    /** The same felt as a CSS background, for mocks laid out in HTML. */
    kit.feltCss = base => { const [hi, mid, lo] = feltStops(base); return `radial-gradient(120% 90% at 50% 40%,${hi},${mid} 60%,${lo})`; };
    /** A phone-sized game screen (360×560 by default) on the felt. */
    kit.screen = (body, o = {}) => {
      const w = o.w || 360, h = o.h || 560;
      return `<svg viewBox="0 0 ${w} ${h}" role="img" aria-label="${o.label || 'Game screen'}">${kit.felt(w, h, o.felt)}${body}</svg>`;
    };

    // ---------- boards (BoardDrawing.slab / .well) ----------
    /** A slab over its boardLedge, with the 1 pt inner highlight. o: game or style, r. */
    kit.slab = (x, y, w, h, o = {}) => {
      const col = kit.boardColors(o.style || o.game || { style: 'bone' });
      const r = Math.min(o.r ?? A.radius.board, w / 2, h / 2), L = A.metrics.boardLedge;
      return `<rect x="${n(x)}" y="${n(y + L)}" width="${n(w)}" height="${n(h)}" rx="${n(r)}" fill="${col.ledge}"/>` +
        `<rect x="${n(x)}" y="${n(y)}" width="${n(w)}" height="${n(h)}" rx="${n(r)}" fill="${col.slab}"/>` +
        `<rect x="${n(x + 1)}" y="${n(y + 1)}" width="${n(w - 2)}" height="${n(h - 2)}" rx="${n(Math.max(r - 1, 0))}" fill="none" stroke="#fff" stroke-opacity="${P.slabHighlightAlpha}"/>`;
    };
    /** A sunken round hole: always darker than its slab, with a dark crescent on top. */
    kit.well = (cx, cy, r, o = {}) => {
      const col = kit.boardColors(o.style || o.game || { style: 'bone' }), c = id('well');
      const d = Math.max(P.minWellDepth, P.wellDepth * r);
      return `<clipPath id="${c}"><circle cx="${n(cx)}" cy="${n(cy)}" r="${n(r)}"/></clipPath><circle cx="${n(cx)}" cy="${n(cy)}" r="${n(r)}" fill="${col.wellShadow}"/><circle cx="${n(cx)}" cy="${n(cy + d)}" r="${n(r)}" fill="${col.well}" clip-path="url(#${c})"/>`;
    };

    // ---------- pieces (PieceArt) ----------
    /** A matte chip (.stone, or .disc with thin): shadow, edge, raised face, optional ring. `color` hex. */
    kit.chip = (cx, cy, r, color, o = {}) => {
      const thin = !!o.thin, ring = o.ring ?? !thin;
      const e = thin ? Math.max(P.minDiscLift, P.discLift * r) : Math.max(P.minChipLift, P.chipLift * r);
      let s = `<circle cx="${n(cx)}" cy="${n(cy + P.chipShadowDrop * e)}" r="${n(r)}" fill="#000" fill-opacity="0.28"/>` +
        `<circle cx="${n(cx)}" cy="${n(cy)}" r="${n(r)}" fill="${kit.shift(color, P.edgeLightness)}"/>` +
        `<circle cx="${n(cx)}" cy="${n(cy - e)}" r="${n(r - P.chipFaceInset * e)}" fill="${color}"/>`;
      if (ring) s += `<circle cx="${n(cx)}" cy="${n(cy - e)}" r="${n(P.chipRing * r)}" fill="none" stroke="#fff" stroke-opacity="${P.chipRingAlpha}" stroke-width="${n(Math.max(P.minChipRingStroke, P.chipRingStroke * r))}"/>`;
      if (o.king) { const k = [[-.42, .2], [-.42, -.22], [-.2, 0], [0, -.32], [.2, 0], [.42, -.22], [.42, .2]];
        const pts = dy => k.map(([a, b]) => `${n(cx + a * r)},${n(cy - e + (b + dy) * r)}`).join(' ');
        s += `<polygon points="${pts(.06)}" fill="${kit.c('winLedge')}"/><polygon points="${pts(0)}" fill="${kit.c('win')}"/>`; }
      return s;
    };
    /** A flat dot or pebble over its contact shadow (.dot, .mancalaStone). */
    kit.dot = (cx, cy, r, color) => `<circle cx="${n(cx)}" cy="${n(cy + r * P.flatShadowDrop)}" r="${n(r)}" fill="#000" fill-opacity="0.28"/><circle cx="${n(cx)}" cy="${n(cy)}" r="${n(r)}" fill="${color}"/>`;
    /** The gold last-move ring: 3 pt, 4 pt outside a piece of radius r. */
    kit.lastMove = (cx, cy, r) => `<circle cx="${n(cx)}" cy="${n(cy)}" r="${n(r + 4)}" fill="none" stroke="${kit.c('lastMove')}" stroke-width="3"/>`;

    // ---------- dice (proposed: Yacht) ----------
    const DIE = X.die;
    // Pip spots on a 3×3 grid (column, row), per face.
    const PIPS = {
      1: [[1, 1]], 2: [[0, 0], [2, 2]], 3: [[0, 0], [1, 1], [2, 2]],
      4: [[0, 0], [2, 0], [0, 2], [2, 2]], 5: [[0, 0], [2, 0], [1, 1], [0, 2], [2, 2]],
      6: [[0, 0], [0, 1], [0, 2], [2, 0], [2, 1], [2, 2]]
    };
    /**
     * A die whose stack (face top to shadow bottom) fills the square (x, y, s): contact shadow,
     * an edge band at edgeLightness, the face, and drilled pips (a dark crescent along each top).
     * Cream with markDark pips by default: a die belongs to the table, never a seat.
     * o: look ('cream' | 'ink'), held (lifts it), heldColor (a bar under a held die), ghost (alpha).
     */
    kit.die = (x, y, s, value, o = {}) => {
      const ink = o.look === 'ink', face = kit.c(ink ? 'markDark' : 'markCream'), pip = kit.c(ink ? 'markCream' : 'markDark');
      const th = s * DIE.thickness, dr = s * DIE.drop, h = s - th - dr, r = s * DIE.corner;
      const fy = y - (o.held ? s * DIE.lift : 0), spread = o.held ? s * 0.02 : 0;
      // The shadow stays on the table; a lifted die's spreads a little and fades.
      let b = `<rect x="${n(x - spread)}" y="${n(y + th + dr)}" width="${n(s + 2 * spread)}" height="${n(h)}" rx="${n(r)}" fill="#000" fill-opacity="${o.held ? 0.22 : 0.28}"/>` +
        `<rect x="${n(x)}" y="${n(fy + th)}" width="${n(s)}" height="${n(h)}" rx="${n(r)}" fill="${kit.shift(face, P.edgeLightness)}"/>` +
        `<rect x="${n(x)}" y="${n(fy)}" width="${n(s)}" height="${n(h)}" rx="${n(r)}" fill="${face}"/>`;
      const step = (s - 2 * s * DIE.pipInset) / 2, pr = s * DIE.pip;
      for (const [i, j] of PIPS[value] || []) {
        const px = x + s * DIE.pipInset + i * step, py = fy + h / 2 + (j - 1) * step * (h / s), c = id('pip');
        b += `<clipPath id="${c}"><circle cx="${n(px)}" cy="${n(py)}" r="${n(pr)}"/></clipPath>` +
          `<circle cx="${n(px)}" cy="${n(py)}" r="${n(pr)}" fill="#000" fill-opacity="${ink ? 0.35 : 0.55}"/>` +
          `<circle cx="${n(px)}" cy="${n(py + s * DIE.pipDepth)}" r="${n(pr)}" fill="${pip}" clip-path="url(#${c})"/>`;
      }
      if (o.held && o.heldColor) b += `<rect x="${n(x + s * 0.18)}" y="${n(y + s * 1.05)}" width="${n(s * 0.64)}" height="${n(Math.max(3, s * 0.06))}" rx="${n(s * 0.03)}" fill="${o.heldColor}"/>`;
      return `<g${o.ghost ? ` opacity="${o.ghost}"` : ''}>${b}</g>`;
    };

    // ---------- cards (proposed: card room) ----------
    const CF = X.cardFace, CC = X.colorCard, DECK = X.colorDeck, CARD = X.cards;
    let fourColor = false;
    kit.setFourColor = v => { fourColor = !!v; };
    const suitColor = s => fourColor ? { S: CARD.black, H: CARD.red, D: CARD.fourColorDiamonds, C: CARD.fourColorClubs }[s] : (s === 'H' || s === 'D' ? CARD.red : CARD.black);
    const SUIT = {
      H: '<path d="M50 90C22 68 5 52 5 31 5 15 17 5 30 5c9 0 16 5 20 13 4-8 11-13 20-13 13 0 25 10 25 26 0 21-17 37-45 59z"/>',
      D: '<path d="M50 3Q68 28 88 50 68 72 50 97 32 72 12 50 32 28 50 3z"/>',
      S: '<path d="M50 4C78 27 95 43 95 61c0 13-10 22-22 22-9 0-16-5-19-11 1 10 4 17 11 24H35c7-7 10-14 11-24-3 6-10 11-19 11C15 83 5 74 5 61 5 43 22 27 50 4z"/>',
      C: '<circle cx="50" cy="27" r="20"/><circle cx="27" cy="57" r="20"/><circle cx="73" cy="57" r="20"/><circle cx="50" cy="50" r="12"/><path d="M46 58c0 17-4 28-11 38h30c-7-10-11-21-11-38z"/>'
    };
    /** A suit shape of size z centered at (x, y). */
    kit.suit = (s, x, y, z, color) => `<g fill="${color || suitColor(s)}" transform="translate(${n(x - z / 2)} ${n(y - z / 2)}) scale(${n(z / 100)})">${SUIT[s]}</g>`;
    kit.lattice = () => `<pattern id="ptkLat" width="7" height="7" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><path d="M0 0H7M0 0V7" stroke="#fff" stroke-opacity=".16" stroke-width="1.4"/></pattern>`;
    let latDone = false;
    const lat = () => latDone ? '' : (latDone = true, `<defs>${kit.lattice()}</defs>`);

    function face52(w, h, rk, s) {
      const col = suitColor(s), c = id('cf'), ten = rk === '10';
      let o = `<clipPath id="${c}"><rect width="${w}" height="${n(h)}" rx="${n(w * CF.corner)}"/></clipPath><rect width="${w}" height="${n(h)}" rx="${n(w * CF.corner)}" fill="${CARD.face}" stroke="#2E2A3A" stroke-opacity=".14"/>`;
      o += `<g clip-path="url(#${c})" opacity="${CF.wmAlpha}"><g transform="rotate(${CF.wmRot} ${n(w * CF.wmX)} ${n(w * CF.wmY)})">${kit.suit(s, w * CF.wmX, w * CF.wmY, w * CF.wmSize, col)}</g></g>`;
      o += `<text x="${n(w * CF.rankX)}" y="${n(w * CF.rankBase)}" font-family="${F}" font-weight="800" font-size="${n(w * (ten ? CF.tenSize : CF.rankSize))}" fill="${col}"${ten ? ` textLength="${n(w * CF.tenWidth)}" lengthAdjust="spacingAndGlyphs"` : ''}>${rk}</text>`;
      return o + kit.suit(s, w * CF.suitX, w * CF.suitY, w * CF.suitSize, col);
    }
    function back(w, h, hue) {
      const i = w * .07;
      return lat() + `<rect width="${w}" height="${n(h)}" rx="${n(w * .1)}" fill="${hue}"/><rect x="${n(i)}" y="${n(i)}" width="${n(w - 2 * i)}" height="${n(h - 2 * i)}" rx="${n(w * .06)}" fill="url(#ptkLat)" stroke="${CARD.face}" stroke-opacity=".9" stroke-width="${n(Math.max(1, w * .03))}"/><circle cx="${n(w / 2)}" cy="${n(h / 2)}" r="${n(w * .17)}" fill="${CARD.face}"/><circle cx="${n(w / 2)}" cy="${n(h / 2)}" r="${n(w * .115)}" fill="none" stroke="${hue}" stroke-width="${n(Math.max(.8, w * .022))}"/>` + kit.suit('S', w / 2, h / 2, w * .1, hue);
    }
    const COLORS = ['coral', 'gold', 'cobalt', 'plum'];
    const pie = (cx, cy, r) => [[r, 0, 0, r], [0, r, -r, 0], [-r, 0, 0, -r], [0, -r, r, 0]].map(([a, b, c, d], i) => `<path d="M${n(cx)} ${n(cy)}L${n(cx + a)} ${n(cy + b)}A${n(r)} ${n(r)} 0 0 1 ${n(cx + c)} ${n(cy + d)}Z" fill="${DECK[COLORS[i]].fill}"/>`).join('');
    /** A colored deck's shape: coral circle, gold down-triangle, cobalt square, plum star, wild pie. */
    kit.colorShape = (c, x, y, z, col) => {
      switch (DECK[c].shape) {
        case 'circle': return `<circle cx="${n(x)}" cy="${n(y)}" r="${n(z * .45)}" fill="${col}"/>`;
        case 'triangleDown': return `<path d="M${n(x - z * .55)} ${n(y - z * .42)}H${n(x + z * .55)}L${n(x)} ${n(y + z * .5)}Z" fill="${col}"/>`;
        case 'square': return `<rect x="${n(x - z * .4)}" y="${n(y - z * .4)}" width="${n(z * .8)}" height="${n(z * .8)}" rx="${n(z * .12)}" fill="${col}"/>`;
        case 'star': { const a = z * .6, b = z * .24; return `<path d="M${n(x)} ${n(y - a)}Q${n(x + b)} ${n(y - b)} ${n(x + a)} ${n(y)}Q${n(x + b)} ${n(y + b)} ${n(x)} ${n(y + a)}Q${n(x - b)} ${n(y + b)} ${n(x - a)} ${n(y)}Q${n(x - b)} ${n(y - b)} ${n(x)} ${n(y - a)}Z" fill="${col}"/>`; }
        default: return pie(x, y, z * .48);
      }
    };
    function symbol(c, v, cx, cy, z) {
      const col = c === 'wild' ? CARD.black : DECK[c].deep, k = DECK[c];
      if (/^\d$/.test(v)) return `<text x="${n(cx)}" y="${n(cy + z * .47)}" text-anchor="middle" font-family="${F}" font-weight="800" font-size="${n(z * 1.35)}" fill="${col}">${v}</text>` + (v === '6' || v === '9' ? `<rect x="${n(cx - z * .26)}" y="${n(cy + z * .6)}" width="${n(z * .52)}" height="${n(z * .1)}" rx="${n(z * .05)}" fill="${col}"/>` : '');
      if (v === 'skip') return `<circle cx="${n(cx)}" cy="${n(cy)}" r="${n(z * .52)}" fill="none" stroke="${col}" stroke-width="${n(z * .18)}"/><line x1="${n(cx - z * .36)}" y1="${n(cy + z * .36)}" x2="${n(cx + z * .36)}" y2="${n(cy - z * .36)}" stroke="${col}" stroke-width="${n(z * .18)}"/>`;
      if (v === 'rev') { const a = `<path d="M-30 -2A30 30 0 0 1 18 -24" fill="none" stroke="${col}" stroke-width="11" stroke-linecap="round"/><path d="M30 -8 31 -34 8 -18Z" fill="${col}"/>`; return `<g transform="translate(${n(cx)} ${n(cy)}) scale(${n(z * CC.revScale / 48)})">${a}<g transform="rotate(180)">${a}</g></g>`; }
      if (v === '+2') { const w = z * .62, h = z * .86; return `<rect x="${n(cx - w * .85)}" y="${n(cy - h * .62)}" width="${n(w)}" height="${n(h)}" rx="${n(w * .14)}" fill="${col}"/><rect x="${n(cx - w * .2)}" y="${n(cy - h * .38)}" width="${n(w)}" height="${n(h)}" rx="${n(w * .14)}" fill="${k.fill}" stroke="${CARD.face}" stroke-width="${n(z * .07)}"/>`; }
      if (v === '+4') return `<circle cx="${n(cx)}" cy="${n(cy)}" r="${n(z * .6)}" fill="${CARD.face}"/><text x="${n(cx)}" y="${n(cy + z * .26)}" text-anchor="middle" font-family="${F}" font-weight="800" font-size="${n(z * .72)}" fill="${CARD.black}">+4</text>`;
      return '';
    }
    function colorFace(w, h, c, v) {
      const k = DECK[c], cx = w / 2, cy = h / 2, r = w * CC.chipR, e = Math.max(1.2, r * .1);
      if (v === 'back') return lat() + `<rect width="${w}" height="${n(h)}" rx="${n(w * .1)}" fill="${DECK.wild.fill}"/><rect x="${n(w * .07)}" y="${n(w * .07)}" width="${n(w * .86)}" height="${n(h - w * .14)}" rx="${n(w * .06)}" fill="url(#ptkLat)" stroke="${CARD.face}" stroke-opacity=".85" stroke-width="${n(Math.max(1, w * .03))}"/><circle cx="${n(cx)}" cy="${n(cy + e)}" r="${n(w * .24)}" fill="${DECK.wild.deep}"/>${pie(cx, cy, w * .24)}<circle cx="${n(cx)}" cy="${n(cy)}" r="${n(w * .1)}" fill="${CARD.face}"/>`;
      let o = `<rect width="${w}" height="${n(h)}" rx="${n(w * .1)}" fill="${k.fill}"/><rect x="${n(w * .05)}" y="${n(w * .05)}" width="${n(w * .9)}" height="${n(h - w * .1)}" rx="${n(w * .07)}" fill="none" stroke="${CARD.face}" stroke-opacity=".35" stroke-width="${n(Math.max(.8, w * .012))}"/>`;
      o += `<circle cx="${n(cx)}" cy="${n(cy + e)}" r="${n(r)}" fill="${k.deep}"/>` + (c === 'wild' ? pie(cx, cy, r - e * .2) : `<circle cx="${n(cx)}" cy="${n(cy)}" r="${n(r - e * .2)}" fill="${CARD.face}"/>`);
      for (let i = 0; i < 8; i++) { const a = i * Math.PI / 4; o += `<rect x="${n(-r * .09)}" y="${n(-r * .06)}" width="${n(r * .18)}" height="${n(r * .12)}" rx="${n(r * .03)}" transform="translate(${n(cx + Math.cos(a) * r * .86)} ${n(cy + Math.sin(a) * r * .86)}) rotate(${i * 45 + 90})" fill="${c === 'wild' ? CARD.face : k.fill}" fill-opacity="${c === 'wild' ? .85 : .55}"/>`; }
      o += symbol(c, v, cx, cy, r * .62);
      const tri = k.shape === 'triangleDown', bx = w * CC.badgeX, by = w * (CC.badgeY + (tri ? CC.triLift : 0));
      const bz = w * CC.badgeSize * (tri ? CC.triScale : k.shape === 'star' ? CC.starScale : 1), be = Math.max(.8, w * .02), iy = by + (tri ? w * CC.triDrop : 0);
      const lab = /^\d$|^\+/.test(v) ? v : '';
      o += c === 'wild' && v === 'wild' ? `<circle cx="${n(bx)}" cy="${n(by + be)}" r="${n(bz * .46)}" fill="${k.deep}"/>${pie(bx, by, bz * .46)}`
        : c === 'wild' ? `<circle cx="${n(bx)}" cy="${n(by + be)}" r="${n(bz * .46)}" fill="${k.deep}"/><circle cx="${n(bx)}" cy="${n(by)}" r="${n(bz * .46)}" fill="${CARD.face}"/>`
        : kit.colorShape(c, bx, by + be, bz, k.deep) + kit.colorShape(c, bx, by, bz, CARD.face);
      const ic = c === 'wild' ? CARD.black : k.deep;
      o += lab ? `<text x="${n(bx)}" y="${n(iy + w * (lab.length > 1 ? .055 : .068))}" text-anchor="middle" font-family="${F}" font-weight="800" font-size="${n(w * (lab.length > 1 ? CC.plusSize : CC.numSize))}" fill="${ic}">${lab}</text>` : (v === 'skip' || v === 'rev') ? symbol(c, v, bx, iy, w * CC.symSize) : '';
      return o;
    }
    /**
     * A card at (x, y), w wide (height is w × cardAspect).
     * o: { rank:'A'..'K', suit:'S'|'H'|'D'|'C' } | { back: hex } | { color:'coral'|'gold'|'cobalt'|'plum'|'wild', value:'0'..'9'|'skip'|'rev'|'+2'|'wild'|'+4'|'back' }
     *    plus rot (degrees, pivots far below like a held fan), sel (gold ring), shadow (default true).
     */
    kit.card = (x, y, w, o = {}) => {
      const h = w * P.cardAspect, led = Math.max(CF.minLedge, w * CF.ledge);
      let t = `translate(${n(x)} ${n(y)})`; if (o.rot) t += ` rotate(${n(o.rot)} ${n(w / 2)} ${n(h * 3)})`;
      let g = `<g transform="${t}">`;
      if (o.shadow !== false) g += `<rect x="${n(w * .03)}" y="${n(led + w * .04)}" width="${w}" height="${n(h)}" rx="${n(w * .1)}" fill="#000" fill-opacity=".28"/>`;
      const lc = o.back ? kit.shift(o.back, -0.15) : o.color ? kit.shift(DECK[o.color].fill, -0.15) : CARD.ledge;
      g += `<rect y="${n(led)}" width="${w}" height="${n(h)}" rx="${n(w * .1)}" fill="${lc}"/>`;
      g += o.back ? back(w, h, o.back) : o.color ? colorFace(w, h, o.color, o.value) : face52(w, h, o.rank, o.suit);
      if (o.sel) g += `<rect x="-3" y="-3" width="${w + 6}" height="${n(h + 6)}" rx="${n(w * .1 + 3)}" fill="none" stroke="${kit.c('win')}" stroke-width="3"/>`;
      return g + '</g>';
    };
    /** Parses 'AS', '10H' into { rank, suit }. A trailing ^ lifts the card, * selects it. */
    kit.parse = s => ({ rank: s.replace(/[\^*]/g, '').slice(0, -1), suit: s.replace(/[\^*]/g, '').slice(-1), up: /[\^*]/.test(s), sel: s.includes('*') });
    /** A held hand: cards fanned around cx, `step` apart (at least 45% of w keeps each index visible). */
    kit.fan = (cards, cx, y, w, step, ang = 1.4) => {
      const k = cards.length, x0 = cx - ((k - 1) * step + w) / 2;
      return cards.map((c, i) => { c = typeof c === 'string' ? kit.parse(c) : c; return kit.card(x0 + i * step, y - (c.up ? 12 : 0), w, { ...c, rot: (i - (k - 1) / 2) * ang }); }).join('');
    };
    /** An empty card spot: dashed outline. */
    kit.slot = (x, y, w, color, alpha = .28) => `<rect x="${n(x)}" y="${n(y)}" width="${n(w)}" height="${n(w * P.cardAspect)}" rx="${n(w * .1)}" fill="none" stroke="${color || kit.c('ink')}" stroke-opacity="${alpha}" stroke-width="1.5" stroke-dasharray="4 3"/>`;
    /** A poker chip (stack of k) worth `value` (1, 5, 25, 100, 500). */
    kit.pokerChip = (x, y, r, value, k = 1) => {
      const col = X.pokerChips[value], e = Math.max(1.5, r * .16);
      let o = `<ellipse cx="${n(x)}" cy="${n(y + e * 1.5)}" rx="${n(r)}" ry="${n(r * .9)}" fill="#000" fill-opacity=".28"/>`;
      for (let i = 0; i < k; i++) { const yy = y - i * e * 1.3; o += `<circle cx="${n(x)}" cy="${n(yy + e)}" r="${n(r)}" fill="${kit.shift(col, -0.12)}"/><circle cx="${n(x)}" cy="${n(yy)}" r="${n(r)}" fill="${col}"/>`; }
      const yy = y - (k - 1) * e * 1.3, sp = value == 1 ? X.pokerChips[25] : CARD.face;
      for (let i = 0; i < 6; i++) o += `<rect x="${n(-r * .12)}" y="${n(-r * .09)}" width="${n(r * .24)}" height="${n(r * .18)}" rx="${n(r * .04)}" transform="translate(${n(x + Math.cos(i * Math.PI / 3) * r * .82)} ${n(yy + Math.sin(i * Math.PI / 3) * r * .82)}) rotate(${i * 60 + 90})" fill="${sp}" fill-opacity=".85"/>`;
      return o + `<circle cx="${n(x)}" cy="${n(yy)}" r="${n(r * .56)}" fill="none" stroke="#fff" stroke-opacity=".38" stroke-width="${n(Math.max(1, r * .1))}"/>`;
    };

    // ---------- chrome ----------
    /** A header pill: surface (surfaceActive when on), a 2 pt ring in the seat color, a chip avatar, a name and an optional score. */
    kit.pill = (x, y, w, name, color, o = {}) => `<g transform="translate(${n(x)} ${n(y)})"><rect width="${w}" height="30" rx="15" fill="${kit.c(o.on ? 'surfaceActive' : 'surface')}"/><rect x="1" y="1" width="${w - 2}" height="28" rx="14" fill="none" stroke="${color}" stroke-width="2" stroke-opacity="${o.on ? 1 : .55}"/>${kit.chip(15, 16, 8, color, { ring: false })}${kit.text(28, 19.5, name, { anchor: 'start', ramp: 'caption', size: 12, color: kit.c('ink') })}${o.sub ? kit.text(w - 11, 19.5, o.sub, { anchor: 'end', ramp: 'score', size: 12, alpha: .8 }) : ''}</g>`;
    /** A button on its ledge. kind: 'primary' (brand), 'win' (gold, ink text), 'quiet' (surface). */
    kit.button = (x, y, w, label, kind = 'quiet', hgt = 40) => {
      const face = kind === 'primary' ? kit.c('brand') : kind === 'win' ? kit.c('win') : '#ffffff';
      const ledge = kind === 'primary' ? kit.c('brandLedge') : kind === 'win' ? kit.c('winLedge') : '#000000';
      const fo = kind === 'quiet' ? .09 : 1, lo = kind === 'quiet' ? .22 : 1;
      const tc = kind === 'win' ? kit.c('markDark') : kind === 'quiet' ? kit.c('ink') : kit.c('onAccent');
      return `<rect x="${n(x)}" y="${n(y + A.metrics.ledge)}" width="${w}" height="${hgt}" rx="14" fill="${ledge}" fill-opacity="${lo}"/><rect x="${n(x)}" y="${n(y)}" width="${w}" height="${hgt}" rx="14" fill="${face}" fill-opacity="${fo}"/>` + kit.text(x + w / 2, y + hgt / 2 + 5.5, label, { ramp: 'button', size: 14, color: tc, alpha: kind === 'quiet' ? .85 : 1 });
    };
    return kit;
  }

  root.PTKit = {
    srgb, oklch, toHex, build,
    /** Fetches tokens.json and returns the kit. */
    load: (url = 'tokens.json') => fetch(url).then(r => { if (!r.ok) throw new Error('tokens.json: ' + r.status); return r.json(); }).then(build)
  };
})(typeof window !== 'undefined' ? window : globalThis);
