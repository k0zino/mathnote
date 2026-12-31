// Regenerate the shared native toolbar resources with @resvg/resvg-js.
const { Resvg } = require('@resvg/resvg-js')
const fs = require('node:fs')

// Transparent margins keep the barrel narrow without shrinking the hit area.
const finishes = {
  porcelain: ['#afb6bf', '#fafbfc', '#f2f4f7', '#cbd0d7', '#a6acb5'],
  basalt: ['#182029', '#424b56', '#333b46', '#171e28', '#242933'],
  nickel: ['#707986', '#fcfcff', '#cad0d7', '#87909b', '#b4bbc5'],
  ink: ['#264f9e', '#638edb', '#497aca', '#25559f', '#234e94'],
  brass: ['#966a38', '#f6dea0', '#e9c482', '#b58644', '#c69c5e'],
  citron: ['#eeac15', '#ffe76a', '#ffdc3c', '#ffbd12', '#efaa10'],
  coral: ['#dd8987', '#ffbaba', '#f8a5a3', '#eb908d', '#d87b78'],
}
const defs = Object.entries(finishes).map(([id, stops]) =>
  `<linearGradient id="${id}">${stops.map((color, i) =>
    `<stop offset="${[0, .26, .47, .85, 1][i]}" stop-color="${color}"/>`
  ).join('')}</linearGradient>`
).join('')

const toolArt = {
  nib_pen: `
    <path fill="#2e343e" d="M17.8 10 19 3a1.05 1.05 0 0 1 2 0l1.2 7z"/>
    <path fill="url(#porcelain)" stroke="#a4abb6" stroke-width=".5"
      d="M13 68V32c0-4 3.2-18 4.8-24h4.4C23.8 14 27 28 27 32v36"/>
    <path fill="url(#basalt)" d="M13 30h14v6H13z"/>
    <path fill="url(#nickel)" d="M13 36h14v1H13z"/>`,
  nib_ballpoint: `
    <circle cx="20" cy="3" r="1.15" fill="#274881"/>
    <path fill="url(#nickel)" stroke="#747d87" stroke-width=".45"
      d="M13.8 27 18 13l.7-9h2.6l.7 9 4.2 14v4H13.8z"/>
    <path fill="url(#ink)" d="M13.5 68V27q0-2 2-2h9q2 0 2 2v41"/>
    <path fill="#193f7b" d="M13.5 27h13v1h-13z"/>
    <path fill="url(#nickel)" d="M13.5 39h13v1.3h-13z"/>`,
  nib_fountain: `
    <path fill="url(#brass)" stroke="#916633" stroke-width=".65" stroke-linejoin="round"
      d="M19.5 2h1C22 8 24 13 28 19L25.4 32H14.6L12 19C16 13 18 8 19.5 2Z"/>
    <path stroke="#fff2c4" stroke-width=".85" fill="none" d="M18 11 14 19l2.5 10m5.5-18 4 8-2.5 10"/>
    <path stroke="#4e3b29" stroke-width="1.1" d="M20 2v17"/>
    <circle cx="20" cy="19" r="1.65" fill="#382f24"/>
    <path fill="url(#basalt)" d="M12 68q2-30 0-33-1-4 1-4h14q2 0 1 4-2 3 0 33z"/>
    <path fill="url(#brass)" d="M12 34h16v1.6H12z"/>`,
  nib_highlighter: `
    <path fill="#ffbc0e" d="M14 21V11l12-8v18z"/>
    <path fill="#ed9711" d="m14 11 12-8v3l-12 8z"/>
    <rect x="12.5" y="17" width="15" height="21" rx="2" fill="url(#citron)"/>
    <path fill="url(#citron)" stroke="#e5a60b" stroke-width=".5"
      d="M10.5 68V32q0-5 3-5h13q3 0 3 5v36"/>
    <path fill="url(#porcelain)" d="M10.5 36h19v32h-19z"/>
    <path fill="url(#citron)" d="M10.5 39h19v2h-19z"/>`,
  nib_eraser: `
    <path fill="url(#coral)" d="M11 35V13q0-3 3-3l12-3q3-.6 3 3v25z"/>
    <path fill="#ffcec5" d="M11 13q0-3 3-3l12-3q3-.6 3 3l-16 4q-2 .5-2-1"/>
    <rect x="10" y="28" width="20" height="40" rx="1.5" fill="url(#porcelain)"/>
    <path fill="url(#basalt)" d="M10 31h20v7H10z"/>`,
}
const symbols = {
  nav_back: 'M15 5l-7 7 7 7',
  nav_pages: 'M5 4h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V6q0-2 2-2ZM9 4v16M5.7 8h.6m-.6 4h.6',
  nav_add: 'M14 21H6q-2 0-2-2V5q0-2 2-2h8l5 5v4M14 3v5h5M18 14v7m-3.5-3.5h7',
  nav_undo: 'M9 5l-6 6 6 6M4 11h9q7 0 7 7v1',
  nav_redo: 'M15 5l6 6-6 6m5-6h-9q-7 0-7 7v1',
  nav_more: 'M5 12h.1M12 12h.1M19 12h.1',
  nav_settings: 'M4 7h5m4 0h7M4 17h9m4 0h3M9 7a2 2 0 1 1 4 0 2 2 0 0 1-4 0M13 17a2 2 0 1 1 4 0 2 2 0 0 1-4 0',
}
function save(name, width, height, svg) {
  const src = `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}">${svg}</svg>`
  const png = new Resvg(src, { fitTo: { mode: 'zoom', value: 3 } }).render().asPng()
  fs.writeFileSync(`android/app/src/main/res/drawable-nodpi/${name}.png`, png)
  if (name.startsWith('nav_')) return
  fs.writeFileSync(`harmony/entry/src/main/resources/base/media/${name}.png`, png)
  if (name.startsWith('nib_')) fs.writeFileSync(`public/${name}.png`, png)
  const dir = `ios/MathNote/Assets.xcassets/${name}.imageset`
  fs.mkdirSync(dir, { recursive: true })
  fs.writeFileSync(`${dir}/${name}.png`, png)
  fs.writeFileSync(`${dir}/Contents.json`, JSON.stringify({
    images: [{ idiom: 'universal', filename: `${name}.png`, scale: '3x' }],
    info: { author: 'xcode', version: 1 },
  }, null, 2) + '\n')
}
for (const [name, art] of Object.entries(toolArt)) save(name, 40, 66, `<defs>${defs}</defs>${art}`)
save('cover_orbit', 148, 210, `
  <defs>
    <linearGradient id="cloth">
      <stop stop-color="#102239"/><stop offset=".025" stop-color="#35577b"/>
      <stop offset=".06" stop-color="#102745"/><stop offset=".08" stop-color="#28486f"/>
      <stop offset="1" stop-color="#173355"/>
    </linearGradient>
  </defs>
  <rect x="1" y="6" width="146" height="202" rx="6" fill="#152a41"/>
  <rect x="3" y="4" width="142" height="201" rx="5" fill="#ebebdf"/>
  <rect x="1" y="1" width="146" height="200" rx="6" fill="url(#cloth)"/>
  <g stroke="#e6c88d" stroke-width=".65" fill="none">
    ${Array.from({length:30}, (_, i) =>
      `<ellipse cx="79" cy="103" rx="53" ry="21" transform="rotate(${6*i} 79 103)"/>`).join('')}
    <path d="M79 28v150M23 103h112"/>
    <circle cx="79" cy="103" r="12" fill="#e6c88d"/>
  </g>
  <path d="M119 198h10v12l-5-4-5 4z" fill="#cf8849"/>`)
for (const [name, d] of Object.entries(symbols)) {
  save(name, 24, 24, `<path d="${d}" stroke="#26354a" stroke-width="${name === 'nav_more' ? 3.3 : 1.8}"
    fill="none" stroke-linecap="round" stroke-linejoin="round"/>`)
}
