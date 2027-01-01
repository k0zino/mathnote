export type Viewpoint = 'notes' | 'reading' | 'main' | 'side'
export type ChatPane = 'main' | 'side'
type Shifts = { first: number; second: number; extension: number }

export interface Panorama {
  open: boolean
  focus: Viewpoint
  /** Free scrolling keeps a relative position; shortcuts align to a pane. */
  progress?: number
  fit: boolean
  wide: Shifts
  fitted: Shifts
}

export const initialView: Panorama = {
  open: false, focus: 'reading', fit: false,
  wide: { first: 0, second: 0, extension: 0 }, fitted: { first: 0, second: 0, extension: 0 },
}

const clamp = (n: number, min: number, max: number) => Math.max(min, Math.min(max, n))
const gap = 12

export function showPane(state: Panorama, focus: Viewpoint): Panorama {
  return { ...state, open: true, focus, progress: undefined }
}

/** Three-column mode shares a fixed width. In scrolling mode, the notebook
 * may grow to the full viewport, pushing the AI panes along the strip. */
export function paneLayout(width: number, state: Panorama) {
  width = Math.max(1, width)
  const fitted = state.fit && width >= 920
  const minChat = Math.min(width, 280)
  const minNote = Math.min(width, 300)
  const baseChat = fitted
    ? Math.max(284, (width - gap * 2) * 0.285)
    : width >= 740 ? clamp((width - gap) * 0.36, 320, 540)
      : clamp(Math.max(340, width * 0.6), minChat, width - 24)
  const baseNote = fitted ? width - 2 * (baseChat + gap)
    : width >= 740 ? width - baseChat - gap : Math.max(minNote, width * 0.92)
  const shifts = fitted ? state.fitted : state.wide
  const base = baseNote + 2 * baseChat
  const span = fitted ? base : Math.min(width * 3, base + shifts.extension * width)
  const extension = Math.max(0, span - base)
  const note = state.open ? clamp(baseNote + shifts.first * width,
    Math.max(minNote, span - 2 * width), Math.min(width, span - 2 * minChat)) : width
  const side = clamp(baseChat - shifts.second * width,
    Math.max(minChat, span - note - width), Math.min(width, span - note - minChat))
  const main = state.open ? span - note - side : baseChat
  const mainX = note + gap
  const sideX = mainX + main + gap
  const range = fitted || !state.open ? 0 : Math.max(0, span + gap * 2 - width)
  const mainCenter = clamp(mainX + (main - width) / 2, 0, range)
  const aligned = { notes: 0, reading: mainX + main - width, main: mainCenter, side: range }
  const offset = clamp(state.progress == null ? aligned[state.focus] : state.progress * range, 0, range)
  const fraction = range ? offset / range : state.focus === 'side' ? 1 : state.focus === 'main' ? 0.5 : 0
  return { width, gap, fitted, baseChat, baseNote, minNote, minChat, note, main, side, mainX, sideX,
    range, mainCenter, offset, fraction, extension }
}

export type PaneLayout = ReturnType<typeof paneLayout>

export function slide(state: Panorama, width: number, value: number): Panorama {
  const moving = { ...state, fit: state.fit && width < 920 }
  const { mainCenter, range } = paneLayout(width, moving)
  const progress = clamp(value, 0, 1)
  const x = progress * range
  const focus = x < mainCenter / 2 ? 'notes' : x > (mainCenter + range) / 2 ? 'side' : 'main'
  return { ...moving, progress, focus }
}

export function limits(frame: PaneLayout, first: boolean) {
  const { note, main, side, minNote, minChat, width } = frame
  return first
    ? { min: Math.max(minNote - note, main - width - frame.extension),
        max: Math.min(width - note, frame.fitted ? main - minChat : width) }
    : { min: Math.max(minChat - main, side - width), max: Math.min(width - main, side - minChat) }
}

export function resizePanes(state: Panorama, frame: PaneLayout, first: boolean, delta: number): Panorama {
  const { min, max } = limits(frame, first)
  const amount = first && !frame.fitted && delta > 0 && frame.note + delta >= frame.width - 24
    ? frame.width - frame.note : clamp(delta, min, max)
  const extension = first ? Math.max(0, frame.extension + Math.min(0, amount) +
    Math.max(0, amount - (frame.main - frame.minChat))) : frame.extension
  const shifts = {
    first: (frame.note - frame.baseNote + (first ? amount : 0)) / frame.width,
    second: (frame.baseChat - frame.side + (first ? 0 : amount)) / frame.width,
    extension: extension / frame.width,
  }
  const range = frame.range + extension - frame.extension
  const progress = range > 0 ? Math.min(1, frame.offset / range) : undefined
  return frame.fitted ? { ...state, fitted: shifts } : { ...state, wide: shifts, progress }
}

export function resetWidths(state: Panorama, fitted: boolean): Panorama {
  return showPane({ ...state, [fitted ? 'fitted' : 'wide']: initialView.wide }, 'reading')
}
