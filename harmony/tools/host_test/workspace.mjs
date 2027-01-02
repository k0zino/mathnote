// Run the app's actual ArkTS models with an in-memory store. UI components,
// system pickers and PDF Kit require a HarmonyOS build and device/emulator.
import assert from 'node:assert/strict'
import { createServer, transformWithOxc } from 'vite'

const stubs = new Map([
  ['@kit.ArkTS', 'export const util = { generateRandomUUID: () => crypto.randomUUID() }'],
  ['@kit.ArkUI', 'export const LengthMetricsUnit = { PX: 0 }'],
  ['./NotebookStore', `export class NotebookStore {
    constructor(context) { this.context = context }
    loadLibrary() { return this.context.saved ?? null }
    saveLibrary(value) {
      this.context.writes++
      this.context.saved = structuredClone(value)
      return true
    }
  }`],
])

const server = await createServer({
  configFile: false,
  appType: 'custom',
  optimizeDeps: { noDiscovery: true, include: [] },
  server: { middlewareMode: true, ws: false, watch: null },
  resolve: { extensions: ['.ets'] },
  plugins: [{
    name: 'arkts-model-test',
    enforce: 'pre',
    resolveId(id) { if (stubs.has(id)) return '\0' + id },
    load(id) { if (id.startsWith('\0')) return stubs.get(id.slice(1)) },
    async transform(source, id) {
      if (id.endsWith('.ets')) return transformWithOxc(source.replace(/^@Observed\s*$/gm, ''), id, { lang: 'ts' })
    },
  }],
})
const model = file => server.ssrLoadModule(`/harmony/entry/src/main/ets/${file}.ets`)
const near = (a, b) => assert.ok(Math.abs(a - b) < 0.00001, `${a} ≠ ${b}`)

try {
  const { Panorama, Viewpoint, parsePageNumber } = await model('model/Panorama')
  for (const width of [392, 740, 820, 919, 920, 1138, 1600]) {
    const strip = new Panorama()
    strip.reflow(width)
    strip.show(Viewpoint.Notes)
    const start = strip.layout
    near(start.width + 2 * start.inset, width)
    strip.resize(start, true, width)
    near(strip.layout.note, strip.layout.width)
    near(strip.layout.side, start.side)
    assert.ok(strip.layout.main >= 280 - 0.00001)
    strip.show(Viewpoint.Side)
    near(strip.layout.sideX + strip.layout.side - strip.layout.offset, strip.layout.width)
    strip.toggleFit()
    assert.equal(strip.layout.fitted, width >= 920)
    strip.pan(0.327)
    near(strip.position(), 0.327)
    near(strip.layout.note, strip.layout.width)
    // Release near an edge snaps and remembers the edge across window sizes.
    strip.pan(0.002)
    strip.settleSlider()
    near(strip.layout.offset, 0)
    strip.reflow(800)
    near(strip.layout.offset, 0)
    // Free positions away from snap zones stay unchanged.
    strip.reflow(width)
    let freeFraction = 0.43
    const candidates = [0, 1, strip.layout.range ? (strip.layout.mainX + strip.layout.main - strip.layout.width) / strip.layout.range : 0,
      strip.layout.range ? strip.layout.mainX / strip.layout.range : 0].map(v => Math.min(1, Math.max(0, v)))
    const threshold = Math.min(48, Math.max(24, strip.layout.range * 0.07)) / strip.layout.range
    for (const f of [0.43, 0.31, 0.69, 0.19, 0.81]) {
      if (candidates.every(c => Math.abs(c - f) > threshold * 1.4)) { freeFraction = f; break; }
    }
    strip.pan(freeFraction)
    const beforeFree = strip.layout.offset
    strip.settleSlider()
    near(strip.layout.offset, beforeFree)
    strip.reset()
    near(strip.layout.note, start.note)
  }
  assert.equal(parsePageNumber(' 2 ', 500), 2)
  assert.equal(parsePageNumber('500', 500), 500)
  for (const bad of ['0', '501', '-1', '1.5', 'abc', '', '1e2', '+3']) assert.equal(parsePageNumber(bad, 500), -1, bad)
  console.log('ok  HarmonyOS panorama: 12vp inset, release edge snap, sizing, panning and reset')

  const { PaperViewport, viewYToPage, pageYToView } = await model('ink/InkGeometry')
  const view = new PaperViewport()
  view.resize(844, 700, 12, true)
  view.setPages([900, 310, 1200], 0)
  view.begin(300, 600, 0, 0)
  view.move(450, 100, 0, 450)
  near(view.transform.offsetX, 12)
  near(view.sheet(1).offsetY, 424)
  assert.equal(view.hit(350, 411), 0)
  assert.equal(view.hit(350, 419), -1)
  assert.equal(view.hit(350, 425), 1)
  assert.equal(view.appendReady(), false)
  near(view.settle(680), 0)
  view.setPages(Array.from({ length: 2000 }, (_, i) => i % 19 === 18 ? 420.25 : 1159.45), 1998)
  view.reset(false, 1998)
  assert.equal(view.isVisible(1998), true)
  assert.equal(view.isVisible(1999), false)
  view.begin(420, 510, 0, 0)
  view.move(420, 290, 0, 100)
  assert.equal(view.isVisible(1999), true)
  const glide = view.settle(100)
  view.transform.offsetY += glide
  assert.equal(view.appendReady(), false)
  view.zoomBy(20)
  assert.equal(view.zoomPercent(), 800)
  view.reveal(314, 822, 1998)
  near(pageYToView(view.sheet(1998), 822), 350)
  const y = viewYToPage(view.sheet(1998), 12)
  view.resize(630, 910, 12, false)
  near(viewYToPage(view.sheet(1998), 12), y)
  view.reset(false, 1999)
  view.begin(300, 600, 0, 0)
  view.move(300, 510, 0, 120)
  assert.equal(view.appendReady(), false)
  view.move(300, 460, 0, 170)
  assert.equal(view.appendReady(), true)
  view.stop()
  assert.equal(view.appendReady(), false)
  view.begin(300, 600, 250, 0)
  view.move(300, 450, 320, 125)
  view.move(300, 300, 250, 250)
  assert.equal(view.appendReady(), false)
  near(view.pull, 0)
  for (const inset of [2, 6, 10]) {
    view.reset(true, 1999)
    view.transform.offsetY += 455 - view.sheet(1999).offsetY + inset
    view.zoomBy(8)
    near(view.sheet(1999).offsetY, 455 + inset)
    view.begin(300, 455, 500, 0)
    view.move(360, 390, 125, 150)
    near(view.sheet(1999).offsetY, 390 + inset)
    assert.equal(view.hit(360, 390), -1)
    view.stop()
  }
  console.log('ok  HarmonyOS paper: seams, long books, 8× zoom, momentum, pull and cancellation')

  const { isBoxSelection } = await model('ink/QuestionSelection')
  const { InkStroke, NotePage, Notebook, Paper } = await model('model/Types')
  const { NotebookController } = await model('model/NotebookController')
  const disk = { writes: 0 }
  const controller = new NotebookController()
  controller.init(disk)
  const book = new Notebook()
  book.id = 'exercise'
  book.pages = Array.from({ length: 500 }, (_, i) => Object.assign(new NotePage(), { id: `p${i}`, pdfIndex: i }))
  book.currentPageId = 'p0'
  assert.ok(controller.addImportedNotebook(book))
  const writes = disk.writes
  for (let i = 1; i < 500; i++) controller.selectPage(`p${i}`, false)
  assert.equal(disk.writes, writes)
  controller.selectPage('p499')
  assert.equal(disk.writes, writes + 1)
  const previous = book.pages[498], last = book.pages[499]
  const stroke = new InkStroke()
  stroke.id = 'diagonal'
  stroke.points = [4, 8, 1, 0, 44, 48, 1, 10, 84, 88, 1, 20]
  assert.ok(isBoxSelection(stroke.points))
  controller.addStroke(stroke)
  stroke.points.push(4, 88, 1, 30, 4, 8, 1, 40)
  assert.ok(!isBoxSelection(stroke.points))
  const edited = controller.currentPage()
  assert.equal(edited.strokes[0].points.length, 12)
  assert.equal(edited.pdfIndex, 499)
  assert.equal(last.strokes.length, 0)
  controller.selectPage('p498')
  assert.ok(controller.undo())
  assert.equal(controller.currentPage(), last)
  controller.selectPage('p498')
  assert.ok(controller.redo())
  assert.equal(controller.currentPage(), edited)
  controller.setPaper(Paper.Cream)
  assert.ok(controller.eraseStrokes([stroke.id]))
  assert.equal(controller.currentPage().strokes.length, 0)
  controller.undo()
  assert.equal(controller.currentPage(), edited)
  controller.addPage()
  assert.equal(controller.currentPage().pdfIndex, -1)
  assert.equal(book.pages.length, 501)
  controller.undo()
  assert.equal(book.pages.length, 500)
  assert.equal(book.pages[498], previous)
  assert.equal(controller.currentPage(), edited)
  assert.equal(book.paper, Paper.Cream)
  assert.equal(disk.saved.notebooks[0].pages[499].strokes[0].points.length, 12)
  console.log('ok  HarmonyOS model: selection, deferred save, isolated history and PDF restoration')
} finally {
  await server.close()
}
