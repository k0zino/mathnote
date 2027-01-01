import type { InkEngine } from './engine'

export interface Position {
  x: number
  y: number
}

interface Contact extends Position {
  span: number
}

interface Navigation {
  activate(index: number, event: PointerEvent): void
  /** Move a document point from one screen coordinate to another. Returns unconsumed vertical scroll. */
  move(from: Position, to: Position, zoom: number): number
  append(): void
}

export function resistance(excess: number): number {
  return 100 * excess / (110 + Math.abs(excess))
}

const TURN_DISTANCE = 52

/** Observe the entire scroll surface, including gutters. The first contact can
 * draw immediately; a second contact rolls back that provisional edit. */
export function installNavigation(scroll: HTMLElement, engine: InkEngine, nav: Navigation) {
  const touches = new Map<number, Position>()
  const stack = scroll.querySelector<HTMLElement>('.pages-stack')
  const hint = scroll.parentElement?.querySelector<HTMLElement>('.pull-hint')
  let start: Contact | null = null
  let previous: Contact | null = null
  let initialZoom = 1
  let pinching = false
  let excess = 0
  let lastTime = 0
  let velocity = 0
  let coast = 0
  let bounce: Animation | undefined

  function contact(): Contact {
    const [a, b] = touches.values()
    return b ? {
      x: (a.x + b.x) / 2, y: (a.y + b.y) / 2,
      span: Math.max(1, Math.hypot(a.x - b.x, a.y - b.y)),
    } : { ...a, span: 0 }
  }

  function pull(distance: number) {
    if (!stack || !hint) return
    const shift = resistance(distance)
    stack.style.transform = shift ? `translateY(${-shift}px)` : ''
    hint.hidden = shift < 8
    hint.textContent = shift >= TURN_DISTANCE ? '松手新建一页' : '继续上拉'
    hint.classList.toggle('armed', shift >= TURN_DISTANCE)
  }

  function reset() {
    cancelAnimationFrame(coast)
    bounce?.cancel()
    touches.clear()
    previous = start = null
    excess = velocity = 0
    pinching = false
    pull(0)
  }

  function down(event: PointerEvent) {
    cancelAnimationFrame(coast)
    bounce?.cancel()
    const target = event.target as Element
    if (target.closest('button,input')) return
    if (event.pointerType === 'pen' || event.pointerType === 'eraser') reset()
    if (event.pointerType === 'touch') {
      const mode = engine.touchMode()
      if (mode === 'ignore') {
        event.stopPropagation()
        return
      }
      touches.set(event.pointerId, { x: event.clientX, y: event.clientY })
      if (touches.size > 2) {
        reset()
        event.stopPropagation()
        return
      }
      if (mode === 'navigate' || touches.size === 2 || !target.closest('#page,.page-sheet')) {
        engine.cancelGesture()
        event.stopPropagation()
        scroll.setPointerCapture(event.pointerId)
        start = previous = contact()
        initialZoom = engine.getZoom()
        lastTime = event.timeStamp
        excess = velocity = 0
        pull(0)
        return
      }
    }
    // A second page can already be visible before its centre becomes current.
    const sheet = target.closest<HTMLElement>('[data-page-index]')
    if (sheet && !engine.isInteracting()) nav.activate(Number(sheet.dataset.pageIndex), event)
  }

  function move(event: PointerEvent) {
    if (!touches.has(event.pointerId)) return
    touches.set(event.pointerId, { x: event.clientX, y: event.clientY })
    if (!previous || !start) return
    const next = contact()
    if (!start.span) next.x = start.x
    else if (Math.abs(next.span - start.span) > 5) pinching = true
    const scale = pinching ? initialZoom * next.span / start.span : initialZoom
    const vertical = Math.abs(next.y - start.y) > Math.abs(next.x - start.x)
    const remaining = nav.move({ x: previous.x, y: previous.y + excess }, next, scale)
    excess = !pinching && vertical ? remaining : 0
    pull(excess)
    const elapsed = event.timeStamp - lastTime
    if (elapsed > 0) {
      velocity = elapsed > 100 ? 0 : 0.65 * velocity + 0.35 * (previous.y - next.y) / elapsed
      lastTime = event.timeStamp
    }
    previous = next
  }

  function up(event: PointerEvent) {
    if (!touches.delete(event.pointerId) || !start) return
    const distance = resistance(excess)
    const speed = distance || pinching || event.timeStamp - lastTime > 90 ? 0 :
      Math.max(-3, Math.min(3, velocity))
    reset()
    if (distance >= TURN_DISTANCE) {
      nav.append()
    } else if (distance && stack) {
      bounce = stack.animate([{ transform: `translateY(${-distance}px)` }, { transform: 'none' }],
        { duration: 200, easing: 'ease-out' })
    } else if (Math.abs(speed) > 0.08) {
      const started = performance.now()
      let travelled = 0
      const step = (now: number) => {
        const t = Math.min(1, (now - started) / 340)
        const total = speed * 170 * (2 * t - t * t)
        // Momentum can reach the last sheet but cannot create one.
        const remainder = nav.move({ x: 0, y: total - travelled }, { x: 0, y: 0 }, engine.getZoom())
        travelled = total
        if (t < 1 && Math.abs(remainder) < 1) coast = requestAnimationFrame(step)
      }
      coast = requestAnimationFrame(step)
    }
  }

  function cancel(event: PointerEvent) {
    if (touches.has(event.pointerId)) reset()
  }

  const listeners = { pointerdown: down, pointermove: move, pointerup: up, pointercancel: cancel, lostpointercapture: cancel }
  const controller = new AbortController()
  for (const [name, fn] of Object.entries(listeners)) {
    scroll.addEventListener(name, fn as EventListener, { capture: true, signal: controller.signal })
  }
  window.addEventListener('blur', reset, { signal: controller.signal })
  scroll.addEventListener('wheel', reset, { signal: controller.signal, passive: true })
  return () => {
    controller.abort()
    reset()
  }
}
