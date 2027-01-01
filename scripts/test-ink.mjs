import assert from 'node:assert/strict'
import { createServer } from 'vite'

function mockContext() {
  const calls = []
  return {
    calls,
    save() {},
    restore() {},
    clearRect() {},
    setTransform() {},
    beginPath() {},
    closePath() {},
    moveTo(...args) { calls.push(['moveTo', ...args]) },
    lineTo(...args) { calls.push(['lineTo', ...args]) },
    arc(...args) { calls.push(['arc', ...args]) },
    fill() { calls.push(['fill']) },
    fillRect(...args) { calls.push(['fillRect', ...args]) },
  }
}

const server = await createServer({
  appType: 'custom',
  logLevel: 'silent',
  server: { middlewareMode: true, ws: false, watch: null },
})

try {
  const { buildSamples, drawStroke, pressureToWidth, styleFor } = await server.ssrLoadModule(
    '/src/ink/render.ts',
  )
  const points = [
    { x: 0, y: 0, p: 0.1, t: 0 },
    { x: 20, y: 0, p: 1, t: 1 },
  ]

  const ballpointSamples = buildSamples(points, styleFor('ballpoint'))
  assert.ok(ballpointSamples.every((sample) => sample.w === 2))
  console.log('ok  ballpoint keeps a constant width')

  const fountain = styleFor('fountain')
  assert.ok(pressureToWidth(1, fountain) > pressureToWidth(0.1, fountain))
  console.log('ok  fountain pen responds to pressure')

  const highlighterSamples = buildSamples(points, styleFor('highlighter'))
  assert.ok(highlighterSamples.every((sample) => sample.w === 14))
  console.log('ok  highlighter keeps a constant width')

  const dot = mockContext()
  drawStroke(dot, {
    points: [{ x: 50, y: 50, p: 0.5, t: 0 }],
    color: '#ffff00',
    size: 1,
    tool: 'highlighter',
  })
  const rect = dot.calls.find((call) => call[0] === 'fillRect')
  assert.ok(rect)
  assert.ok(rect[4] > rect[3])
  assert.equal(dot.calls.filter((call) => call[0] === 'arc').length, 0)
  console.log('ok  highlighter dot is a vertical rectangle')

  const stroke = mockContext()
  drawStroke(stroke, { points, color: '#ffff00', size: 1, tool: 'highlighter' })
  assert.equal(stroke.calls.filter((call) => call[0] === 'arc').length, 0)
  console.log('ok  highlighter stroke has flat caps')

  const { InkEngine } = await server.ssrLoadModule('/src/ink/engine.ts')
  const canvas = () => ({ getContext: mockContext })
  globalThis.window = { devicePixelRatio: 1 }
  try {
    const engine = new InkEngine({
      page: { style: {} }, committed: canvas(), live: canvas(), overlay: canvas(),
    })
    const original = [{ points, color: '#ffcc55', size: 1, tool: 'highlighter' }]
    engine.loadStrokes(original)
    engine.clear()
    engine.undo()
    assert.deepEqual(engine.getStrokes(), original)
    engine.redo()
    assert.deepEqual(engine.getStrokes(), [])
    engine.undo()
    engine.loadStrokes(original)
    engine.redo()
    assert.deepEqual(engine.getStrokes(), original)
    console.log('ok  undo/redo restores strokes and resets on page changes')
  } finally {
    delete globalThis.window
  }

  console.log('Ink brush tests passed')
} finally {
  await server.close()
}
