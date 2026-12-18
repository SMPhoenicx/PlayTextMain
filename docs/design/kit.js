// Game Night design kit: the shared primitives for HTML style mocks.
//
// A mock includes it with <script src="kit.js"></script> and draws with
// `Kit.*`. The colors are the real `Theme.play` tokens (OKLCH, converted with
// the same math as PlayTextUI/Theme/OKLCH.swift), and the shapes follow
// docs/UIUX.md §11 and GameNight_Mockups.md. Mocks only: the app draws from
// `Theme` and `PieceArt`, and these numbers are where tuning starts.
//
// Pieces in here (each mirrors a PieceArt kind, or proposes one):
//   Kit.die(...)     a matte die with ink pips (proposed: PieceKind.die(face))
//   Kit.slab(...)    a board slab with its ledge
//   Kit.rwell(...)   a rounded-square well (holes are darker than their slab)
(function () {
  // ---------- OKLCH → sRGB ----------
  function oklch(L, C, H, a = 1) {
    const h = H * Math.PI / 180, A = C * Math.cos(h), B = C * Math.sin(h);
    const l_ = L + 0.3963377774 * A + 0.2158037573 * B, m_ = L - 0.1055613458 * A - 0.0638541728 * B,
      s_ = L - 0.0894841775 * A - 1.2914855480 * B;
    const l = l_ ** 3, m = m_ ** 3, s = s_ ** 3;
    const r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
      g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
      b = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s;
    const f = x => { x = Math.min(1, Math.max(0, x)); return Math.round(255 * (x <= 0.0031308 ? 12.92 * x : 1.055 * x ** (1 / 2.4) - 0.055)); };
    return a < 1 ? `rgba(${f(r)},${f(g)},${f(b)},${a})` : '#' + [r, g, b].map(x => f(x).toString(16).padStart(2, '0')).join('');
  }
  const white = a => `rgba(255,255,255,${a})`, black = a => `rgba(0,0,0,${a})`;

  // ---------- Theme.play tokens (PlayTextUI/Theme/Theme+Play.swift) ----------
  const T = {
    feltHi: oklch(.393, .060, 167), felt: oklch(.319, .045, 175), feltLo: oklch(.248, .032, 175),
    surface: white(.07), surfaceActive: white(.12), surfaceSunken: white(.08),
    ink: oklch(.945, .019, 83), inkMuted: oklch(.945, .019, 83, .65), line: white(.12),
    brand: oklch(.681, .170, 34), brandLedge: oklch(.567, .159, 34),
    win: oklch(.853, .152, 89), winLedge: oklch(.711, .138, 85),
    danger: oklch(.60, .20, 25), markP1: oklch(.582, .160, 259.5), markP2: oklch(.681, .170, 34),
    markDark: oklch(.296, .029, 296), markCream: oklch(.959, .018, 86), onAccent: '#ffffff',
    contactShadow: black(.28),
    bone: oklch(.927, .026, 85), boneLedge: oklch(.809, .040, 84),
    well: oklch(.837, .040, 84), wellShadow: oklch(.731, .051, 84), boneSquare: oklch(.945, .023, 85),
  };

  // Theme.Accents for one hue: every game's shades share lightness and chroma.
  function accent(hue) {
    return {
      tile: oklch(.72, .13, hue), tileLedge: oklch(.60, .13, hue), marking: oklch(.74, .07, hue),
      slab: oklch(.60, .072, hue), ledge: oklch(.48, .068, hue),
      well: oklch(.51, .058, hue), wellShadow: oklch(.41, .047, hue),
      selection: oklch(.66, .09, hue), pill: oklch(.58, .12, hue),
    };
  }

  // A color's edge: OKLCH lightness −0.12 (PieceArt.edgeLightness), done in
  // OKLCH by re-deriving from L/C/H, so pass the three numbers.
  const edgeOf = (L, C, H) => oklch(L - .12, C, H);

  // ---------- Primitives ----------
  let uid = 0;
  const id = p => p + (uid++);

  function svg(w, h, body) {
    return `<svg width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" style="display:block;overflow:visible">
      <defs><filter id="drop" x="-20%" y="-20%" width="140%" height="160%"><feDropShadow dx="0" dy="8" stdDeviation="4.5" flood-color="#000" flood-opacity=".35"/></filter></defs>${body}</svg>`;
  }

  function slab(x, y, w, h, fill, ledge, r = 18) {
    return `<rect x="${x}" y="${y + 6}" width="${w}" height="${h}" rx="${r}" fill="${ledge}" filter="url(#drop)"/>
      <rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}" fill="${fill}"/>
      <rect x="${x + .5}" y="${y + .5}" width="${w - 1}" height="${h - 1}" rx="${r - .5}" fill="none" stroke="${white(.35)}"/>`;
  }

  function rwell(x, y, w, h, r, fill, shadow) {
    const c = id('w'), d = Math.max(2, Math.min(w, h) * .07);
    return `<clipPath id="${c}"><rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}"/></clipPath>
      <rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}" fill="${shadow}"/>
      <rect x="${x}" y="${y + d}" width="${w}" height="${h}" rx="${r}" fill="${fill}" clip-path="url(#${c})"/>`;
  }

  // ---------- The die ----------
  // TUNE: every number a die is drawn with, as a fraction of its side.
  const DIE = {
    corner: .20,      // face corner radius (a letter tile is .18; a die reads rounder)
    thickness: .09,   // the edge band below the face (letter tile .08)
    drop: .05,        // contact shadow below the edge
    pip: .095,        // pip radius
    pipInset: .25,    // the outer pips' centers from the face's edges
    pipDepth: .018,   // a pip's dark top crescent: pips are drilled, not printed
    lift: .10,        // a held die rises this much (a held die still sits on the table)
  };
  // Pip positions on a 3×3 grid (0, 1, 2 per axis), per face. Frozen order
  // doesn't matter; the 2, 3 and 6 run top-left to bottom-right.
  const PIPS = {
    1: [[1, 1]],
    2: [[0, 0], [2, 2]],
    3: [[0, 0], [1, 1], [2, 2]],
    4: [[0, 0], [2, 0], [0, 2], [2, 2]],
    5: [[0, 0], [2, 0], [1, 1], [0, 2], [2, 2]],
    6: [[0, 0], [0, 1], [0, 2], [2, 0], [2, 1], [2, 2]],
  };
  // The die's two looks. Cream is the default: a die belongs to the table,
  // not a seat, so it never takes a player color (UIUX: pieces stay neutral
  // unless they're a seat's).
  const DIE_FACES = {
    cream: { face: T.markCream, edge: edgeOf(.959, .018, 86), pip: T.markDark, pipDeep: black(.55) },
    ink: { face: T.markDark, edge: oklch(.20, .025, 296), pip: T.markCream, pipDeep: black(.35) },
  };

  // A die whose stack (face top to shadow bottom) fills the square (x, y, s).
  // opts: look 'cream'|'ink'; held (lifted, with a seat-color underline);
  // ghost (alpha, for a preview); rot (degrees, for a tumbling frame);
  // heldColor (the underline's color).
  function die(x, y, s, value, opts = {}) {
    const look = DIE_FACES[opts.look || 'cream'];
    const th = s * DIE.thickness, dr = s * DIE.drop, h = s - th - dr, r = s * DIE.corner;
    const lift = opts.held ? s * DIE.lift : 0;
    const fx = x, fy = y - lift;
    const cx = fx + s / 2, cy = fy + h / 2;
    let body = '';
    // Contact shadow stays on the table; a lifted die's shadow spreads a little.
    body += `<rect x="${x + (opts.held ? -s * .02 : 0)}" y="${y + th + dr}" width="${s + (opts.held ? s * .04 : 0)}" height="${h}" rx="${r}" fill="${opts.held ? black(.22) : T.contactShadow}"/>`;
    body += `<rect x="${fx}" y="${fy + th}" width="${s}" height="${h}" rx="${r}" fill="${look.edge}"/>`;
    body += `<rect x="${fx}" y="${fy}" width="${s}" height="${h}" rx="${r}" fill="${look.face}"/>`;
    const step = (s - 2 * s * DIE.pipInset) / 2, pr = s * DIE.pip;
    for (const [i, j] of PIPS[value] || []) {
      const px = fx + s * DIE.pipInset + i * step;
      const py = fy + h / 2 + (j - 1) * step * (h / s);
      const c = id('p');
      body += `<clipPath id="${c}"><circle cx="${px}" cy="${py}" r="${pr}"/></clipPath>
        <circle cx="${px}" cy="${py}" r="${pr}" fill="${look.pipDeep}"/>
        <circle cx="${px}" cy="${py + s * DIE.pipDepth}" r="${pr}" fill="${look.pip}" clip-path="url(#${c})"/>`;
    }
    if (opts.held && opts.heldColor) {
      body += `<rect x="${x + s * .18}" y="${y + s + s * .05}" width="${s * .64}" height="${Math.max(3, s * .06)}" rx="${s * .03}" fill="${opts.heldColor}"/>`;
    }
    const tf = opts.rot ? ` transform="rotate(${opts.rot} ${cx} ${cy})"` : '';
    const op = opts.ghost ? ` opacity="${opts.ghost}"` : '';
    return `<g${tf}${op}>${body}</g>`;
  }

  // ---------- Chrome ----------
  function felt(css = '') {
    return `background:radial-gradient(120% 90% at 50% 38%,${T.feltHi},${T.felt} 62%,${T.feltLo});${css}`;
  }
  // Primary (coral with a 4 pt ledge), waiting (white 8%), win (gold, ink text).
  function button(label, kind = 'primary', css = '') {
    const s = {
      primary: `background:${T.brand};color:${T.onAccent};box-shadow:0 4px 0 ${T.brandLedge}`,
      waiting: `background:${white(.08)};color:${T.inkMuted}`,
      win: `background:${T.win};color:${T.markDark};box-shadow:0 4px 0 ${T.winLedge}`,
    }[kind];
    return `<div style="height:54px;border-radius:16px;display:flex;align-items:center;justify-content:center;font-weight:700;font-size:17px;${s};${css}">${label}</div>`;
  }
  // A player pill: white 7% (12% active) with a 2 pt inset ring in the seat color.
  function pill(name, score, color, active) {
    return `<div style="flex:1;height:46px;border-radius:23px;display:flex;align-items:center;gap:8px;padding:0 12px 0 8px;background:${active ? T.surfaceActive : T.surface};box-shadow:inset 0 0 0 2px ${active ? color : 'transparent'}">
      <svg width="30" height="30"><circle cx="15" cy="16" r="13" fill="${black(.28)}"/><circle cx="15" cy="15" r="13" fill="${color}"/><circle cx="15" cy="15" r="8" fill="none" stroke="${white(.38)}" stroke-width="1.6"/></svg>
      <span style="font-weight:600;font-size:15px;color:${T.ink}">${name}</span>
      <span style="margin-left:auto;font-family:'Bricolage Grotesque';font-weight:800;font-size:20px;color:${T.ink}">${score}</span></div>`;
  }

  window.Kit = { oklch, white, black, T, accent, edgeOf, svg, slab, rwell, die, DIE, PIPS, DIE_FACES, felt, button, pill };
})();
