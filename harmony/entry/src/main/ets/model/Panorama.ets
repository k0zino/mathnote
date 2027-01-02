/** Parse a positive integer page number within 1..total, or return -1. */
export function parsePageNumber(text: string, total: number): number {
  const trimmed = text.trim();
  if (!trimmed || total < 1 || !/^\d+$/.test(trimmed)) {
    return -1;
  }
  const n = Number(trimmed);
  if (Math.floor(n) !== n || n < 1 || n > total) {
    return -1;
  }
  return n;
}

export enum Viewpoint {
  Notes, Reading, Main, MainStart, Side
}

class Dividers {
  first: number;
  second: number;
  extension: number;

  constructor(first: number = 0, second: number = 0, extension: number = 0) {
    this.first = first;
    this.second = second;
    this.extension = extension;
  }
}

// All dimensions are vp. The reading position aligns the page and its answer.
// The same strip continues beyond the viewport in portrait and split screen.
export class PaneLayout {
  viewport: number;
  inset: number;
  width: number;
  fitted: boolean;
  gap: number = 12;
  baseNote: number;
  baseChat: number;
  note: number;
  main: number;
  side: number;
  mainX: number;
  sideX: number;
  total: number;
  extension: number;
  minChat: number;
  minNote: number;
  range: number;
  mainCenter: number;
  offset: number;

  constructor(viewport: number, open: boolean, fit: boolean, shifts: Dividers, focus: Viewpoint, progress: number) {
    this.viewport = viewport;
    this.inset = open ? this.gap : 0;
    const width = Math.max(1, viewport - 2 * this.inset);
    this.width = width;
    this.fitted = fit && viewport >= 920;
    this.minChat = Math.min(280, width);
    this.minNote = Math.min(300, width);
    if (this.fitted) {
      this.baseChat = Math.max(284, (width - this.gap * 2) * 0.285);
      this.baseNote = width - this.gap * 2 - 2 * this.baseChat;
    } else if (viewport >= 740) {
      this.baseChat = Math.min(540, Math.max(320, (width - this.gap) * 0.36));
      this.baseNote = width - this.gap - this.baseChat;
    } else {
      this.baseChat = Math.max(this.minChat, Math.min(width - 24, Math.max(340, width * 0.6)));
      this.baseNote = Math.max(this.minNote, width - Math.min(60, width * 0.08));
    }
    const base = this.baseNote + 2 * this.baseChat;
    const span = this.fitted ? base : Math.min(3 * width, base + shifts.extension * width);
    this.note = open ? Math.max(this.minNote, span - 2 * width,
      Math.min(width, span - 2 * this.minChat, this.baseNote + shifts.first * width)) : width;
    this.side = Math.max(this.minChat, span - this.note - width,
      Math.min(width, span - this.note - this.minChat, this.baseChat - shifts.second * width));
    this.main = open ? span - this.note - this.side : this.baseChat;
    this.mainX = this.note + this.gap;
    this.sideX = this.mainX + this.main + this.gap;
    this.extension = Math.max(0, span - base);
    this.total = this.fitted || !open ? width : span + this.gap * 2;
    this.range = Math.max(0, this.total - width);
    this.mainCenter = Math.min(this.range, Math.max(0, this.mainX + (this.main - width) / 2));
    this.offset = 0;
    if (this.range > 0) {
      if (progress >= 0) {
        this.offset = progress * this.range;
      } else if (focus === Viewpoint.Reading) {
        this.offset = Math.max(0, this.mainX + this.main - width);
      } else if (focus === Viewpoint.Main) {
        this.offset = this.mainCenter;
      } else if (focus === Viewpoint.MainStart) {
        this.offset = Math.min(this.range, this.mainX);
      } else if (focus === Viewpoint.Side) {
        this.offset = this.range;
      }
    }
  }

  limit(first: boolean, delta: number): number {
    if (first && !this.fitted && delta > 0 && this.note + delta >= this.width - 44) {
      return this.width - this.note;
    }
    const low = first ? Math.max(this.minNote - this.note, this.main - this.width - this.extension) :
      Math.max(this.minChat - this.main, this.side - this.width);
    const high = first ? Math.min(this.width - this.note, this.fitted ? this.main - this.minChat : this.width) :
      Math.min(this.width - this.main, this.side - this.minChat);
    return Math.min(Math.max(0, high), Math.max(Math.min(0, low), delta));
  }
}

class SnapPoint {
  target: Viewpoint;
  x: number;

  constructor(target: Viewpoint, x: number) {
    this.target = target;
    this.x = x;
  }
}

@Observed
export class Panorama {
  open: boolean = false;
  fit: boolean = false;
  focus: Viewpoint = Viewpoint.Reading;
  glide: boolean = false;
  private wide: Dividers = new Dividers();
  private fitted: Dividers = new Dividers();
  private progress: number = -1;
  layout: PaneLayout = new PaneLayout(1, false, false, this.wide, this.focus, -1);

  reflow(width: number, animate: boolean = false): void {
    if (width <= 0) {
      return;
    }
    this.glide = animate;
    const shifts = this.fit && width >= 920 ? this.fitted : this.wide;
    this.layout = new PaneLayout(width, this.open, this.fit, shifts, this.focus, this.progress);
  }

  show(target: Viewpoint): void {
    const animate = this.open && !this.layout.fitted;
    this.focus = target;
    this.progress = -1;
    this.open = true;
    this.reflow(this.layout.viewport, animate);
  }

  hide(): void {
    this.open = false;
    this.progress = -1;
    this.reflow(this.layout.viewport);
  }

  toggleFit(): void {
    this.fit = !this.fit;
    this.progress = -1;
    this.reflow(this.layout.viewport);
  }

  reset(): void {
    if (this.layout.fitted) {
      this.fitted = new Dividers();
    } else {
      this.wide = new Dividers();
    }
    this.show(Viewpoint.Reading);
  }

  // When all three panes fit, touching the slider restores their stored
  // scrolling widths and starts moving the viewport in the same gesture.
  position(): number {
    if (this.layout.range > 0) {
      return this.layout.offset / this.layout.range;
    }
    return this.focus === Viewpoint.Side ? 1 :
      (this.focus === Viewpoint.Main || this.focus === Viewpoint.MainStart ? 0.5 : 0);
  }

  pan(fraction: number): void {
    if (this.layout.fitted) {
      this.toggleFit();
    }
    const frame = this.layout;
    if (!frame.range) {
      return;
    }
    const value = Math.min(frame.range, Math.max(0, fraction * frame.range));
    this.progress = value / frame.range;
    this.focus = value < frame.mainCenter / 2 ? Viewpoint.Notes :
      (value > (frame.mainCenter + frame.range) / 2 ? Viewpoint.Side : Viewpoint.Main);
    this.reflow(frame.viewport);
  }

  private snapCandidates(): SnapPoint[] {
    const frame = this.layout;
    if (frame.range <= 0) {
      return [];
    }
    const threshold = Math.min(48, Math.max(24, frame.range * 0.07));
    const raw: SnapPoint[] = [
      new SnapPoint(Viewpoint.Notes, 0),
      new SnapPoint(Viewpoint.Side, frame.range),
      new SnapPoint(Viewpoint.Reading, Math.min(frame.range, Math.max(0, frame.mainX + frame.main - frame.width))),
      new SnapPoint(Viewpoint.MainStart, Math.min(frame.range, Math.max(0, frame.mainX))),
    ];
    const points: SnapPoint[] = [];
    for (const item of raw) {
      if (points.every(p => Math.abs(p.x - item.x) >= threshold * 2.4)) {
        points.push(item);
      }
    }
    return points;
  }

  // Track freely until release. Save an aligned edge across window resizes.
  settleSlider(): void {
    const frame = this.layout;
    if (!this.open || this.progress < 0 || frame.range <= 0) {
      return;
    }
    const threshold = Math.min(48, Math.max(24, frame.range * 0.07));
    let distance = threshold;
    let target: Viewpoint | undefined = undefined;
    for (const item of this.snapCandidates()) {
      const delta = Math.abs(frame.offset - item.x);
      if (delta < distance) {
        distance = delta;
        target = item.target;
      }
    }
    if (target !== undefined) {
      this.show(target);
    }
  }

  currentFocus(): Viewpoint { return this.focus; }

  nearSnapPoint(): boolean {
    const frame = this.layout;
    if (frame.range <= 0) {
      return false;
    }
    const threshold = Math.min(48, Math.max(24, frame.range * 0.07));
    return this.snapCandidates().some(item => Math.abs(item.x - frame.offset) < threshold);
  }

  // After the answer reaches its readable minimum, the note can keep growing
  // to a full screen. Move the chats down the strip instead of crushing them.
  resize(frame: PaneLayout, first: boolean, delta: number): void {
    if (frame.viewport !== this.layout.viewport || frame.fitted !== this.layout.fitted) {
      return;
    }
    const d = frame.limit(first, delta);
    const extension = first ? Math.max(0, frame.extension + Math.min(0, d) +
      Math.max(0, d - (frame.main - frame.minChat))) : frame.extension;
    const shifts = new Dividers((frame.note - frame.baseNote + (first ? d : 0)) / frame.width,
      (frame.baseChat - frame.side + (first ? 0 : d)) / frame.width, extension / frame.width);
    if (frame.fitted) {
      this.fitted = shifts;
    } else {
      this.wide = shifts;
      const range = frame.range + extension - frame.extension;
      this.progress = range > 0 ? Math.min(1, frame.offset / range) : 0;
    }
    this.reflow(frame.viewport);
  }
}
