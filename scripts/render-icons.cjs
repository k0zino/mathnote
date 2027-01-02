// Reproducible MathNote app icons — run `npm run render:icons` from mathnote/.
//
// Mark: a pressure-tapered cursive M using the same Catmull-Rom + variable-width
// outline geometry as src/ink/render.ts, paired with a hand-drawn coral lasso
// oval (圈选提问). Deep ink navy backplate, warm white ink, coral accent.
//
// Uses Apple's Icon Composer `ictool` (Xcode 26+) for Liquid Glass renditions
// and native macOS .icns when available; falls back to flat SVG renders elsewhere.
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { execFileSync } = require('node:child_process')
const { Resvg } = require('@resvg/resvg-js')

const ROOT = path.resolve(__dirname, '..')
const NAVY = '#1d315f'
const INK_WHITE = '#fbf9f3'
const CORAL = '#f26b47'
const CORAL_DARK = '#ff7a52'

// ---------------------------------------------------------------- ink geometry

function samplesOf(points, minW, maxW, tilt = 0.35) {
  const cat = (p0, p1, p2, p3, t) => {
    const t2 = t * t, t3 = t2 * t
    return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
  }
  const raw = []
  for (let i = 0; i < points.length - 1; i++) {
    const a = points[Math.max(0, i - 1)], b = points[i]
    const c = points[i + 1], d = points[Math.min(points.length - 1, i + 2)]
    const steps = Math.max(16, Math.round(Math.hypot(c[0] - b[0], c[1] - b[1]) / 2))
    for (let s = 0; s < steps; s++) {
      const t = s / steps
      raw.push([cat(a[0], b[0], c[0], d[0], t), cat(a[1], b[1], c[1], d[1], t), b[2] + (c[2] - b[2]) * t])
    }
  }
  raw.push(points[points.length - 1])
  return raw.map((_, i) => {
    let ws = 0
    for (let k = -4; k <= 4; k++) {
      const j = Math.max(0, Math.min(raw.length - 1, i + k))
      const a = raw[Math.max(0, j - 1)], b = raw[Math.min(raw.length - 1, j + 1)]
      const dx = b[0] - a[0], dy = b[1] - a[1], len = Math.hypot(dx, dy) || 1
      const dir = (dy / len) * Math.cos(tilt) + (dx / len) * Math.sin(tilt)
      ws += minW + (maxW - minW) * Math.min(1, Math.max(0, raw[j][2] * (0.66 + 0.34 * Math.max(-0.4, dir))))
    }
    const prev = raw[Math.max(0, i - 2)], next = raw[Math.min(raw.length - 1, i + 2)]
    const dx = next[0] - prev[0], dy = next[1] - prev[1], len = Math.hypot(dx, dy) || 1
    return { x: raw[i][0], y: raw[i][1], dx: dx / len, dy: dy / len, nx: -dy / len, ny: dx / len, hw: ws / 18 }
  })
}

function simplify(pts, eps) {
  if (pts.length < 3) return pts
  const a = pts[0], b = pts[pts.length - 1]
  const dx = b[0] - a[0], dy = b[1] - a[1], len = Math.hypot(dx, dy) || 1
  let maxD = -1, idx = 0
  for (let i = 1; i < pts.length - 1; i++) {
    const d = Math.abs(dy * pts[i][0] - dx * pts[i][1] + b[0] * a[1] - b[1] * a[0]) / len
    if (d > maxD) { maxD = d; idx = i }
  }
  if (maxD > eps) return [...simplify(pts.slice(0, idx + 1), eps).slice(0, -1), ...simplify(pts.slice(idx), eps)]
  return [a, b]
}

function inkPolygon(points, { minW = 36, maxW = 86, tilt = 0.35 } = {}) {
  const s = samplesOf(points, minW, maxW, tilt)
  const L = [], R = []
  for (const p of s) {
    L.push([p.x + p.nx * p.hw, p.y + p.ny * p.hw])
    R.push([p.x - p.nx * p.hw, p.y - p.ny * p.hw])
  }
  // Drop local loop-backs on tight inner curves so the fill has no pinholes.
  const clean = pts => {
    const out = [pts[0]]
    for (let i = 1; i < pts.length; i++) {
      const prev = out[out.length - 1], t = s[Math.min(s.length - 1, i)]
      if ((pts[i][0] - prev[0]) * t.dx + (pts[i][1] - prev[1]) * t.dy > -0.5) out.push(pts[i])
    }
    return out
  }
  const cap = (p, forward) => {
    const out = []
    for (let k = 1; k < 16; k++) {
      const a = (Math.PI * k) / 16
      const cx = (forward ? 1 : -1) * (p.nx * Math.cos(a) + p.dx * Math.sin(a))
      const cy = (forward ? 1 : -1) * (p.ny * Math.cos(a) + p.dy * Math.sin(a))
      out.push([p.x + cx * p.hw, p.y + cy * p.hw])
    }
    return out
  }
  return simplify([...clean(L), ...cap(s[s.length - 1], true), ...clean(R).reverse(), ...cap(s[0], false)], 0.4)
}

const polyPath = poly => 'M' + poly.map(([x, y]) => `${x.toFixed(1)} ${y.toFixed(1)}`).join('L') + 'Z'

const M_POLY = inkPolygon([
  [176, 642, .22], [198, 698, .36], [236, 686, .74], [282, 548, .96],
  [324, 394, 1], [352, 344, .88], [368, 366, .96], [372, 478, 1],
  [374, 604, .92], [392, 654, .68], [428, 616, .38], [474, 496, .32],
  [524, 374, .3], [552, 340, .4], [566, 376, .84], [568, 512, .98],
  [570, 616, .86], [592, 654, .6], [634, 624, .38], [672, 588, .24],
])

function lassoPoly() {
  const pts = []
  const rot = -0.22, start = -Math.PI * 0.36, sweep = Math.PI * 2.14
  for (let i = 0; i <= 28; i++) {
    const t = i / 28, a = start + sweep * t
    const wobble = 1 + 0.025 * Math.sin(3 * a + 1)
    const x = 94 * Math.cos(a) * wobble, y = 112 * Math.sin(a) * wobble
    const pr = t < 0.06 ? 0.3 + t * 9 : t > 0.94 ? 1 - (t - 0.94) * 8 : 1
    pts.push([x * Math.cos(rot) - y * Math.sin(rot), x * Math.sin(rot) + y * Math.cos(rot), Math.max(0.2, pr)])
  }
  return inkPolygon(pts, { minW: 25, maxW: 40, tilt: 0.4 })
}
const LASSO_RAW = lassoPoly()

function bbox(poly) {
  let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity
  for (const [x, y] of poly) { x0 = Math.min(x0, x); y0 = Math.min(y0, y); x1 = Math.max(x1, x); y1 = Math.max(y1, y) }
  return { x0, y0, x1, y1, cx: (x0 + x1) / 2, cy: (y0 + y1) / 2, w: x1 - x0, h: y1 - y0 }
}

// Place the lasso a fixed 64 units to the right of the M, sharing its vertical
// centre, then centre the combined bounding box at (512, 512).
const M_B0 = bbox(M_POLY), L_B0 = bbox(LASSO_RAW)
const L_SHIFT_X = M_B0.x1 + 64 - L_B0.x0
const L_SHIFT_Y = M_B0.cy - L_B0.cy
const LASSO_PLACED = LASSO_RAW.map(([x, y]) => [x + L_SHIFT_X, y + L_SHIFT_Y])
const ALL_B = bbox([...M_POLY, ...LASSO_PLACED])

function placedPaths(scale, mColor, lColor, dx = 0, dy = 0) {
  const map = poly => poly.map(([x, y]) => [512 + dx + (x - ALL_B.cx) * scale, 512 + dy + (y - ALL_B.cy) * scale])
  return {
    m: polyPath(map(M_POLY)),
    l: polyPath(map(LASSO_PLACED)),
    mColor, lColor,
  }
}

const svgDoc = (inner, w = 1024, h = 1024) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 1024 1024">${inner}</svg>`
const pathsMarkup = (p, overrideM, overrideL) =>
  `<path d="${p.m}" fill="${overrideM || p.mColor}"/><path d="${p.l}" fill="${overrideL || p.lColor}"/>`
const markSvgInner = (scale, m = INK_WHITE, l = CORAL, bg = NAVY, rx = 0) =>
  `${rx ? `<rect width="1024" height="1024" rx="${rx}" fill="${bg}"/>` : `<rect width="1024" height="1024" fill="${bg}"/>`}${pathsMarkup(placedPaths(scale, m, l))}`

function renderPng(svg, size) {
  return new Resvg(svg, { fitTo: { mode: 'width', value: size } }).render().asPng()
}
function write(file, data) {
  const p = path.join(ROOT, file)
  fs.mkdirSync(path.dirname(p), { recursive: true })
  fs.writeFileSync(p, data)
}
function findIctool() {
  if (process.platform !== 'darwin') return null
  const dev = process.env.DEVELOPER_DIR || '/Applications/Xcode.app/Contents/Developer'
  const p = path.join(path.dirname(dev), 'Applications/Icon Composer.app/Contents/Executables/ictool')
  return fs.existsSync(p) ? p : null
}
const ictool = findIctool()
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'mathnote-icons-'))

// ---------------------------------------------------------------- shared vector + PNG

const flatIconInner = markSvgInner(0.88, INK_WHITE, CORAL, NAVY, 228)
write('packaging/icon.svg', svgDoc(flatIconInner))
write('public/favicon.svg', svgDoc(flatIconInner))
write('packaging/icon.png', renderPng(svgDoc(flatIconInner), 512))

// ---------------------------------------------------------------- Android adaptive icon

// Safe zone: circle of diameter 66dp inside 108dp -> radius 313px on 1024 grid.
const R_SAFE = 295
const fitRadius = Math.max(
  ...M_POLY.map(([x, y]) => Math.hypot(x - ALL_B.cx, y - ALL_B.cy)),
  ...LASSO_PLACED.map(([x, y]) => Math.hypot(x - ALL_B.cx, y - ALL_B.cy)),
)
const androidScale = R_SAFE / fitRadius

function vectorDrawable(inner) {
  return `<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="1024" android:viewportHeight="1024">
${inner}
</vector>
`
}
const AV = placedPaths(androidScale, '#fbf9f3', '#f26b47')
write('android/app/src/main/res/drawable/ic_launcher_foreground.xml', vectorDrawable(
  `    <path android:fillColor="${AV.mColor}" android:pathData="${AV.m}" />\n    <path android:fillColor="${AV.lColor}" android:pathData="${AV.l}" />\n`))
write('android/app/src/main/res/drawable/ic_launcher_monochrome.xml', vectorDrawable(
  `    <path android:fillColor="#000000" android:pathData="${AV.m}" />\n    <path android:fillColor="#000000" android:pathData="${AV.l}" />\n`))
write('android/app/src/main/res/values/colors.xml', `<resources>\n    <color name="ic_launcher_background">${NAVY}</color>\n</resources>\n`)
for (const name of ['ic_launcher', 'ic_launcher_round']) {
  write(`android/app/src/main/res/mipmap-anydpi-v26/${name}.xml`,
    `<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n` +
    `    <background android:drawable="@color/ic_launcher_background" />\n` +
    `    <foreground android:drawable="@drawable/ic_launcher_foreground" />\n` +
    `    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />\n</adaptive-icon>\n`)
}
write('android/app/src/main/res/mipmap-mdpi/ic_launcher.png', renderPng(svgDoc(markSvgInner(0.96)), 108))
write('android/app/src/main/res/drawable-nodpi/mathnote.png', renderPng(svgDoc(flatIconInner), 432))

// ---------------------------------------------------------------- HarmonyOS layered icon

const harmonyBg = renderPng(svgDoc(`<rect width="1024" height="1024" fill="${NAVY}"/>`), 1024)
const harmonyScale = 355 / fitRadius
const harmonyFg = renderPng(svgDoc(`<rect width="1024" height="1024" fill="none"/>${pathsMarkup(placedPaths(harmonyScale, INK_WHITE, CORAL))}`), 1024)
const layeredJson = JSON.stringify({ 'layered-image': { background: '$media:icon_background', foreground: '$media:icon_foreground' } }, null, 2) + '\n'
for (const dir of ['harmony/AppScope/resources/base/media', 'harmony/entry/src/main/resources/base/media']) {
  write(`${dir}/icon_background.png`, harmonyBg)
  write(`${dir}/icon_foreground.png`, harmonyFg)
  write(`${dir}/layered_image.json`, layeredJson)
}
write('harmony/AppScope/app.json5', fs.readFileSync(path.join(ROOT, 'harmony/AppScope/app.json5'), 'utf8').replace('"$media:app_icon"', '"$media:layered_image"'))
write('harmony/entry/src/main/module.json5', fs.readFileSync(path.join(ROOT, 'harmony/entry/src/main/module.json5'), 'utf8').replace('"icon": "$media:icon"', '"icon": "$media:layered_image"'))
write('harmony/entry/src/main/resources/base/media/icon.png', renderPng(svgDoc(flatIconInner), 512))
write('harmony/entry/src/main/resources/base/media/startIcon.png', renderPng(svgDoc(markSvgInner(0.86, INK_WHITE, CORAL, NAVY, 240)), 256))

// ---------------------------------------------------------------- iOS BrandMark + AppIcon.icon

write('ios/MathNote/Assets.xcassets/BrandMark.imageset/BrandMark.png', renderPng(svgDoc(flatIconInner), 216))

const iconDocDir = path.join(tmp, 'AppIcon.icon')
fs.mkdirSync(path.join(iconDocDir, 'Assets'), { recursive: true })
const layerScale = 0.88
const LAY = placedPaths(layerScale)
fs.writeFileSync(path.join(iconDocDir, 'Assets/m.svg'), svgDoc(`<path d="${LAY.m}" fill="#ffffff"/>`))
fs.writeFileSync(path.join(iconDocDir, 'Assets/lasso.svg'), svgDoc(`<path d="${LAY.l}" fill="#ffffff"/>`))
const srgb = hex => {
  const n = parseInt(hex.slice(1), 16)
  return `srgb:${(((n >> 16) & 255) / 255).toFixed(4)},${(((n >> 8) & 255) / 255).toFixed(4)},${((n & 255) / 255).toFixed(4)},1.0`
}
const iconJson = {
  fill: { solid: srgb(NAVY) },
  groups: [
    {
      name: 'ink',
      layers: [{
        name: 'ink-m', 'image-name': 'm.svg', glass: true,
        'fill-specializations': [
          { value: { solid: srgb(INK_WHITE) } },
          { appearance: 'dark', value: { solid: srgb(INK_WHITE) } },
        ],
        position: { scale: 1, 'translation-in-points': [0, 0] },
      }],
      shadow: { kind: 'neutral', opacity: 0.24 },
      translucency: { enabled: false, value: 0 },
    },
    {
      name: 'lasso',
      layers: [{
        name: 'lasso-oval', 'image-name': 'lasso.svg', glass: true,
        'fill-specializations': [
          { value: { solid: srgb(CORAL) } },
          { appearance: 'dark', value: { solid: srgb(CORAL_DARK) } },
        ],
        position: { scale: 1, 'translation-in-points': [0, 0] },
      }],
      shadow: { kind: 'neutral', opacity: 0.18 },
      translucency: { enabled: false, value: 0 },
    },
  ],
  'supported-platforms': { squares: 'shared' },
}
fs.writeFileSync(path.join(iconDocDir, 'icon.json'), JSON.stringify(iconJson, null, 2) + '\n')

fs.rmSync(path.join(ROOT, 'ios/MathNote/AppIcon.icon'), { recursive: true, force: true })
fs.cpSync(iconDocDir, path.join(ROOT, 'ios/MathNote/AppIcon.icon'), { recursive: true })
fs.rmSync(path.join(ROOT, 'ios/MathNote/Assets.xcassets/AppIcon.appiconset'), { recursive: true, force: true })

if (ictool) {
  const ict = (platform, rendition, out, width, height, extra = []) =>
    execFileSync(ictool, [iconDocDir, '--export-image', '--output-file', out, '--platform', platform,
      '--rendition', rendition, '--width', String(width), '--height', String(height), '--scale', '1', ...extra], { stdio: 'pipe' })
  const iconset = path.join(tmp, 'icon.iconset')
  fs.mkdirSync(iconset, { recursive: true })
  for (const [size, name] of [[16, 'icon_16x16.png'], [32, 'icon_16x16@2x.png'], [32, 'icon_32x32.png'], [64, 'icon_32x32@2x.png'],
    [128, 'icon_128x128.png'], [256, 'icon_128x128@2x.png'], [256, 'icon_256x256.png'], [512, 'icon_256x256@2x.png'],
    [512, 'icon_512x512.png'], [1024, 'icon_512x512@2x.png']]) {
    ict('macOS', 'Default', path.join(iconset, name), size, size, size <= 32 ? ['--design-generation', '26'] : [])
  }
  execFileSync('iconutil', ['-c', 'icns', iconset, '-o', path.join(ROOT, 'packaging/icon.icns')], { stdio: 'pipe' })
  fs.copyFileSync(path.join(iconset, 'icon_256x256@2x.png'), path.join(ROOT, 'packaging/icon.png'))


}

const stale = path.join(ROOT, 'harmony/AppScope/resources/base/media/app_icon.png')
if (fs.existsSync(stale)) fs.unlinkSync(stale)
fs.rmSync(tmp, { recursive: true, force: true })
console.log('Icons rendered. ictool:', ictool ? 'used (Liquid Glass .icns + AppIcon.icon)' : 'unavailable (SVG/PNG only)')
console.log('Android safe radius:', (R_SAFE / 1024 * 108).toFixed(2), 'dp (limit 33.0dp); lockup bbox:', JSON.stringify(ALL_B))
