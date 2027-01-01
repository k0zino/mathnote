import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { createServer } from 'vite'

// Each native project can be built independently. Keep the upstream GNOME 51.0
// variable font and its required copyright + OFL notice byte-identical.
const sha = path => createHash('sha256').update(readFileSync(new URL('../' + path, import.meta.url))).digest('hex')
for (const [font, notice] of [
  ...['public/fonts', 'ios/MathNote/Fonts', 'harmony/entry/src/main/resources/rawfile/fonts']
    .map(dir => [`${dir}/AdwaitaSans-Regular.ttf`, `${dir}/Adwaita-OFL.txt`]),
  ['android/app/src/main/res/font/adwaita_sans.ttf', 'android/app/src/main/assets/fonts/Adwaita-OFL.txt'],
]) {
  assert.equal(sha(font), '8381c33b9a44f066f2b99dba3d416a2342891e28c956a35dfd8d16ee2987e6d4', font)
  assert.equal(sha(notice), '459687971d21c53923c1d1c9c062ec273a7ea03226b36195b79ec6af7d98dc81', notice)
}

const server = await createServer({
  appType: 'custom',
  logLevel: 'silent',
  server: { middlewareMode: true, ws: false, watch: null },
})
const near = (a, b) => assert.ok(Math.abs(a - b) < 1e-6, `${a} ≠ ${b}`)

try {
  const { initialView, showPane, paneLayout, resizePanes, slide, resetWidths, limits } =
    await server.ssrLoadModule('/src/panorama.ts')
  const initial = showPane(initialView, 'notes')
  for (const width of [280, 392, 565, 740, 820, 919, 920, 1000, 1138, 1430, 2000]) {
    const start = paneLayout(width, initial)
    const wide = resizePanes(initial, start, true, width)
    const page = paneLayout(width, wide)
    near(page.note, width)
    near(page.side, start.side)
    near(page.offset, 0)
    assert.ok(page.main >= page.minChat - 1e-6)
    const reset = paneLayout(width, resizePanes(wide, page, true, start.note - width))
    near(reset.note, start.note)
    near(reset.main, start.main)
    near(reset.extension, 0)

    const right = paneLayout(width, showPane(wide, 'side'))
    near(right.sideX + right.side - right.offset, width)
    const reading = paneLayout(width, showPane(wide, 'reading'))
    near(reading.mainX + reading.main - reading.offset, width)
    const fit = { ...wide, fit: true }
    const all = paneLayout(width, fit)
    assert.equal(all.fitted, width >= 920)
    if (all.fitted) {
      near(all.range, 0)
      near(all.sideX + all.side, width)
      const changed = resizePanes(fit, all, false, -42)
      near(paneLayout(width, changed).note, all.note)
      near(paneLayout(width, slide(changed, width, 0)).note, page.note)
      assert.deepEqual(resetWidths(changed, true).wide, wide.wide)
    }
    for (const fraction of [0, 0.037, 0.5, 0.846, 1]) {
      const moved = slide(fit, width, fraction)
      const frame = paneLayout(width, moved)
      assert.ok(!frame.fitted && frame.range > 0)
      near(frame.offset, fraction * frame.range)
      near(frame.note, page.note)
      for (const first of [false, true]) {
        const { min, max } = limits(frame, first)
        for (const delta of [min, -10, 0, 10, max]) {
          const next = paneLayout(width, resizePanes(moved, frame, first, delta))
          near(next.offset, Math.min(next.range, frame.offset))
          near(next.sideX + next.side, width + next.range)
          if (first) near(next.side, frame.side)
          else near(next.note, frame.note)
          for (const w of [next.note, next.main, next.side]) {
            assert.ok(w >= next.minChat - 1e-6 && w <= width + 1e-6)
          }
        }
      }
    }
  }
  const frame = paneLayout(1138, initial)
  near(paneLayout(1138, resizePanes(initial, frame, true, 1138 - 22 - frame.note)).note, 1138)
  console.log('ok  panorama: full width, divider limits, fit, reset and continuous panning')

  const { clampZoom, contains, documentRect, nearbyPages, nearestPage, PaperScroll, rasterScale, remapY, visibleRect, zoomAnchor } =
    await server.ssrLoadModule('/src/ink/viewport.ts')
  assert.equal(clampZoom(10), 8)
  assert.equal(clampZoom(0), 0.2)
  assert.equal(zoomAnchor(200, 820, 300, 180), 390)
  assert.equal(zoomAnchor(200, 820, 360, 700), 610)
  const sheet = { x: -805.5, y: -1792.2, w: 6560, h: 9280 }
  const visible = visibleRect(sheet, 930, 690)
  assert.deepEqual(visible, { x: 805, y: 1792, w: 931, h: 691 })
  assert.ok(contains(visibleRect(sheet, 930, 690, 96), visible))
  assert.deepEqual(documentRect(visible, 8), { x: 100.625, y: 224, w: 116.375, h: 86.375 })
  assert.equal(visibleRect({ ...sheet, x: 932 }, 930, 690), undefined)
  assert.deepEqual(visibleRect({ ...sheet, x: -6500, y: 560 }, 930, 690, 10),
    { x: 6490, y: 0, w: 70, h: 140 })
  for (const { w, h } of [sheet, visible, { w: 8000, h: 15 }, { w: 123.45, h: 4087.1 }]) {
    const scale = rasterScale({ w, h }, 3)
    assert.ok(scale <= 3 && Math.max(w, h) * scale <= 4000.001 && w * h * scale ** 2 <= 4800000.01)
  }
  console.log('ok  viewport: fractional clipping, 8× coordinates, displaced anchors and raster budget')

  const position = new PaperScroll()
  const view = {
    scrollWidth: 3600, scrollHeight: 5500, clientWidth: 800, clientHeight: 500,
    get scrollLeft() { return this.left ?? 0 }, set scrollLeft(x) { this.left = Math.round(x) },
    get scrollTop() { return this.top ?? 0 }, set scrollTop(y) { this.top = Math.round(y) },
  }
  for (let i = 0; i < 120; i++) {
    const { x, y } = position.read(view)
    near(position.move(view, x + 0.16, y + 0.24), 0)
  }
  near(position.read(view).x, 19.2)
  near(position.read(view).y, 28.8)
  view.scrollTop = 811
  near(position.read(view).y, 811)
  near(position.read(view).x, 19)
  near(position.move(view, 4000, 5027.5), 27.5)
  assert.deepEqual(position.read(view), { x: 2800, y: 5000 })
  near(position.move(view, -80, -29.5), -29.5)
  assert.deepEqual(position.read(view), { x: 0, y: 0 })
  const book = Array.from({ length: 2000 }, (_, i) => ({ top: 250 * i, height: 225 }))
  assert.deepEqual(nearbyPages(book, 0, 900), { first: 0, last: 4 })
  assert.deepEqual(nearbyPages(book, 1204, 900), { first: 1200, last: 1208 })
  assert.deepEqual(nearbyPages(book, 1999, 900), { first: 1995, last: 1999 })
  assert.equal(nearestPage(book, -12), 0)
  assert.equal(nearestPage(book, 237.49), 0)
  assert.equal(nearestPage(book, 237.5), 1)
  assert.equal(nearestPage(book, 499998), 1999)
  const layout = zoom => {
    let top = 24
    return book.map((_, index) => {
      const height = zoom * (index % 19 === 18 ? 580 : 1159.32)
      const sheet = { top, height }
      top += height + 12
      return sheet
    })
  }
  const small = layout(.317), large = layout(8)
  for (const index of [0, 1, 18, 19, 499, 1999]) {
    const a = small[index], b = large[index]
    for (const offset of [-6, -1, 0, 2, a.height / 2, a.height, a.height + 5]) {
      const mapped = remapY(small, large, a.top + offset)
      near(mapped, b.top + (offset < 0 ? offset : offset > a.height ? b.height + offset - a.height : offset * 8 / .317))
      near(remapY(large, small, mapped), a.top + offset)
    }
  }
  console.log('ok  scrolling: subpixel accumulation, scrollbar override, overscroll and nearby sheets')

  const { isBoxSelection } = await server.ssrLoadModule('/src/ink/engine.ts')
  const { resistance } = await server.ssrLoadModule('/src/ink/navigation.ts')
  assert.ok(isBoxSelection([{ x: 160, y: 240 }, { x: 115, y: 201 }, { x: 70, y: 160 }]))
  assert.ok(!isBoxSelection([{ x: 10, y: 20 }, { x: 20, y: 80 }, { x: 80, y: 20 }, { x: 11, y: 20 }]))
  near(resistance(-210), -resistance(210))
  assert.ok(resistance(60) < 52 && resistance(150) > 52)
  assert.ok(resistance(200) - resistance(100) < resistance(100) && resistance(10000) < 100)
  console.log('ok  input: diagonal box, freehand loop and progressive page resistance')

  const { studyMessages, questionSource } = await server.ssrLoadModule('/src/study.ts')
  const clip = { id: 'clip', dataUrl: 'data:image/png;base64,AAAA', label: 'PDF 第 2 页',
    pageId: 'local-id', rect: { x: 80, y: 200, w: 33, h: 40 } }
  const source = questionSource(clip)
  assert.deepEqual(source, { pageId: clip.pageId, label: clip.label, rect: clip.rect })
  const turns = ['a', 'b', 'c', 'd'].map(id => ({ id, question: id, answer: id.toUpperCase(), source }))
  const main = studyMessages(turns, undefined, 'e', clip)
  assert.deepEqual(main.map(m => m.content), ['b', 'B', 'c', 'C', 'd', 'D', '【PDF 第 2 页 选区】\ne'])
  assert.deepEqual(main.filter(m => m.images).map(m => m.images), [[clip.dataUrl]])
  const side = studyMessages(turns, { ...turns[0], question: 'ref', answer: 'REF' }, 'next')
  assert.deepEqual(side.map(m => m.content), ['ref', 'REF', 'c', 'C', 'd', 'D', 'next'])
  assert.ok(side.every(m => !m.images))
  assert.ok(!JSON.stringify([main, side]).includes(clip.pageId))
  assert.ok(!JSON.stringify(turns).includes(clip.dataUrl))
  const long = studyMessages([{ question: 'q'.repeat(5000), answer: 'a'.repeat(9000) }], undefined, 'next')
  assert.deepEqual(long.map(m => m.content.length), [4000, 6000, 4])
  console.log('ok  AI: bounded text context, independent reference, local-only links and one current image')

  const { default: Markdown } = await server.ssrLoadModule('/src/ui/Markdown.tsx')
  const render = (text, excerpt) => renderToStaticMarkup(createElement(Markdown, { excerpt }, text))
  const reply = '**求交点。** 令 \\(x^2=2x\\)。\n\n接下来求面积。'
  const quote = render(reply, true)
  assert.match(quote, /<strong>求交点。<\/strong>/)
  assert.match(quote, /class="katex"/)
  assert.doesNotMatch(quote, /接下来|<p>|<div/)
  assert.match(render(reply, false), /接下来/)
  for (const excerpt of [true, false]) {
    const links = render('![图](https://example.org/image) [链接](https://example.org/)', excerpt)
    assert.match(links, /图.*链接/)
    assert.doesNotMatch(links, /<(img|a|link)\b/)
  }
  console.log('ok  replies and excerpts: inline math, bounded quote and inert external links')
} finally {
  await server.close()
}
