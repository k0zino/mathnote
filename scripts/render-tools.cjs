// npm run render:tools — source artwork for the four writing toolbars.
const { Resvg } = require('@resvg/resvg-js')
const fs = require('node:fs')

// The 40 × 66 artboard includes the side bearings. Keep the identifying
// details above y=40: the toolbar clips the lower part of every resting pen.
const defs = `
  <linearGradient id="enamel">
    <stop stop-color="#adb1b3"/><stop offset=".09" stop-color="#dcdddb"/>
    <stop offset=".32" stop-color="#f1f0ec"/><stop offset=".58" stop-color="#e6e6e3"/>
    <stop offset=".91" stop-color="#bec2c4"/><stop offset="1" stop-color="#a4a9ae"/>
  </linearGradient>
  <linearGradient id="steel">
    <stop stop-color="#6e767b"/><stop offset=".23" stop-color="#cbcfd0"/>
    <stop offset=".43" stop-color="#e3e4e2"/><stop offset=".54" stop-color="#b9bec0"/>
    <stop offset=".86" stop-color="#727b80"/><stop offset="1" stop-color="#adb4b5"/>
  </linearGradient>
  <linearGradient id="tine" x1=".05" y1=".2" x2=".9" y2=".85">
    <stop stop-color="#62605a"/><stop offset=".37" stop-color="#c3bcac"/>
    <stop offset=".64" stop-color="#ded8c9"/><stop offset="1" stop-color="#9d998f"/>
  </linearGradient>
  <linearGradient id="rubber" x1="0" y1="0" x2=".35" y2="1">
    <stop stop-color="#efd2c4"/><stop offset=".75" stop-color="#dbaea1"/>
    <stop offset="1" stop-color="#be9388"/>
  </linearGradient>
  <linearGradient id="paper">
    <stop stop-color="#c1c1bb"/><stop offset=".14" stop-color="#e7e6de"/>
    <stop offset=".8" stop-color="#deddd6"/><stop offset=".85" stop-color="#c2c3bc"/>
    <stop offset="1" stop-color="#afb2ad"/>
  </linearGradient>
  <linearGradient id="ink">
    <stop stop-color="white" stop-opacity=".85"/>
    <stop offset=".3" stop-color="white" stop-opacity=".93"/>
    <stop offset=".64" stop-color="white"/>
    <stop offset="1" stop-color="white" stop-opacity=".83"/>
  </linearGradient>`

// The white alpha masks share the exact artboard with their neutral bases.
// Tinting just these regions shows the stored ink even for inactive tools.
const felt = 'M14.6 17v-6.7q0-.8.76-1.27l9.22-5.76q.82-.49.82.44V17Z'
const masks = {
  pen: `<path fill="url(#ink)" d="M17 15Q17 9 19.45 2.7q.55-1.3 1.1 0Q23 9 23 15ZM13.5 29h13v4h-13Z"/>`,
  ballpoint: `<path fill="url(#ink)" d="M14 24.5h12v3H14Z"/>`,
  fountain: `<path fill="url(#ink)" d="M13 32h14v4H13Z"/>`,
  highlighter: `<path fill="url(#ink)" d="${felt}M11.5 28h17v3.5h-17Z"/>`,
}

const toolArt = {
  pen: `
    <path fill="#474b4d" d="M17 15Q17 9 19.45 2.7q.55-1.3 1.1 0Q23 9 23 15Z"/>
    <path fill="url(#enamel)" stroke="#919698" stroke-width=".45"
      d="M13.5 67V30q0-4.5 3.2-15h6.6q3.2 10.5 3.2 15v37"/>
    <path fill="#656868" d="M16.7 15h6.6l.36 1.25h-7.32Z"/>
    <path fill="#676b6e" opacity=".35" d="M13.5 29h13v4.3h-13Z"/>`,
  ballpoint: `
    <circle cx="20" cy="3" r="1.05" fill="#424749"/>
    <path fill="url(#steel)" stroke="#767d80" stroke-width=".5"
      d="M18.86 3.8h2.28V10L26 23v4H14v-4l4.86-13Z"/>
    <path fill="#525b60" d="M18.6 9.7h2.8l.45 1.2h-3.7Z"/>
    <path fill="url(#enamel)" stroke="#959a9c" stroke-width=".5" d="M14 67V23.6h12V67"/>
    <path fill="none" stroke="#888f92" opacity=".6" stroke-width=".55"
      d="M14.2 31h11.6m-11.6 2h11.6m-11.6 2h11.6m-11.6 2h11.6"/>`,
  fountain: `
    <path fill="url(#tine)" stroke="#6e6b63" stroke-width=".65" stroke-linejoin="round"
      d="M19.55 2h.9c.8 5.2 3.7 11.1 7.25 15.8L25 30H15l-2.7-12.2C15.85 13.1 18.75 7.2 19.55 2Z"/>
    <path fill="#5e5b57" opacity=".52" d="M20.5 4.4c2 8.1 4 12.1 5.35 13.7L24 29h1l2.6-11.2Q23 12 20.5 4.4Z"/>
    <path stroke="#f7f3e7" stroke-width=".75" fill="none" d="M17.4 11.5 14 18l1.9 9"/>
    <path stroke="#454445" stroke-width=".9" d="M20 2v16"/>
    <circle cx="20" cy="18" r="1.48" fill="#424141"/>
    <path fill="url(#enamel)" stroke="#969a9a" stroke-width=".45" d="M13 67V30h14v37"/>
    <rect x="12.25" y="28.5" width="15.5" height="3.5" rx=".9" fill="url(#steel)"/>
    <path fill="#656768" d="M13 31h14v1.3H13Z"/>`,
  highlighter: `
    <path fill="#aaa8a0" stroke="#77746e" stroke-width=".36" d="${felt}"/>
    <path fill="#433e36" d="m14.6 10 10.8-6.75V6L14.6 12.7Z"/>
    <path fill="url(#enamel)" stroke="#9e9f9c" stroke-width=".45"
      d="M11.5 67V27q0-1.7 1.7-3.6V17q0-.85.85-.85h11.9q.85 0 .85.85v6.4q1.7 1.9 1.7 3.6v40"/>
    <path fill="#828585" opacity=".5" d="M13.2 23h13.6l.5.75H12.7Z"/>`,
  eraser: `
    <path fill="url(#rubber)" stroke="#b89086" stroke-width=".43"
      d="M12.3 33V11q0-2.6 2.5-3.4L24 4.8q3.7-1 3.7 2.7V33Z"/>
    <path fill="#f5dcd0" d="M12.6 11q0-2.4 2.4-3.2L24 5q2.8-.8 3.3 1.6L15 10.5Z"/>
    <path fill="#ab776c" opacity=".33" d="m24.7 7.6 2.7-.9v20h-2.7Z"/>
    <path fill="url(#paper)" stroke="#95968e" stroke-width=".45" d="M11.5 67V26h17v41"/>
    <path fill="#878982" d="M11.5 26h17v1.3h-17Z"/>
    <path fill="none" stroke="#a7a79f" stroke-width=".75" d="M15 33h7m-7 2h7"/>`,
}
const symbols = {
  nav_back: 'M15 5l-7 7 7 7',
  nav_pages: 'M5 4h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V6q0-2 2-2ZM9 4v16M5.7 8h.6m-.6 4h.6',
  nav_add: 'M14 21H6q-2 0-2-2V5q0-2 2-2h8l5 5v4M14 3v5h5M18 14v7m-3.5-3.5h7',
  nav_lasso: 'M9 16.5Q19 19 21 11.5C23 3 7 1 3.5 8.5Q2 12 5.5 14.5M10 15.5a2.6 2.6 0 1 1-5.2 0 2.6 2.6 0 0 1 5.2 0ZM8.5 18Q10 22 16 20',
  nav_ai: 'M10.5 3.5Q11.7 11.9 19 13Q11.7 14.1 10.5 22Q9.3 14.1 2 13Q9.3 11.9 10.5 3.5ZM19 2v6M16 5h6',
  nav_undo: 'M9 5l-6 6 6 6M4 11h9q7 0 7 7v1',
  nav_redo: 'M15 5l6 6-6 6m5-6h-9q-7 0-7 7v1',
  nav_paper: 'M5 3h14q2 0 2 2v14q0 2-2 2H5q-2 0-2-2V5q0-2 2-2ZM9 3v18m6-18v18M3 9h18M3 15h18',
  nav_finger: 'M8.5 14V4a1.8 1.8 0 0 1 3.6 0v6.1l5.7 1.6q2.8.8 2.2 3.3l-1 4q-.5 2.5-3.1 2.5h-4q-2 0-3.2-1.4L3.8 14q-.8-1.3.5-2 1-.6 2.1.2Z',
  nav_penonly: 'M4 20l.9-4.5L16.7 3.7q1-1 2 0l1.6 1.6q1 1 0 2L8.5 19.1ZM14.8 5.6l3.6 3.6M5 15.5L8.5 19M13 20h8',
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
for (const [name, art] of Object.entries(toolArt)) {
  save(`nib_${name}`, 40, 66, `<defs>${defs}</defs>${art}`)
  if (masks[name]) save(`nib_${name}_ink`, 40, 66, `<defs>${defs}</defs>${masks[name]}`)
}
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
