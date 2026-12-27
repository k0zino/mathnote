// Stylus / input-tool helpers. All pressure and tool-type interpretation is
// isolated here because the underlying ArkUI APIs differ by API version:
//
// - TouchEvent extends BaseEvent: `sourceTool` (API 9+), `pressure` (API 9+, unit
//   range, typical 0..1, "may be greater than 1 on some devices"), `timestamp` (ns).
//   SourceTool.Finger = 1, SourceTool.Pen = 2 (newer enums MOUSE/TOUCHPAD are API 12+).
// - TouchObject.pressure is only declared from API 15 (raw range [0, 65535)), so this
//   API 12-compatible code does not touch it; per-point raw pressure comes from
//   HistoricalPoint.force instead.
// - HistoricalPoint (API 10+): `force` raw range [0, 65535), `timestamp` (ns),
//   `touchObject` (TouchObject). Obtained through TouchEvent.getHistoricalPoints().
// - Native OH_NATIVEXCOMPONENT_SOURCETOOL_RUBBER = 3 (native_interface_xcomponent.h).
//   ArkUI's ArkTS SourceTool enum currently exposes no eraser value, so 3 is mapped
//   defensively to the eraser in case a stylus tail/button reports it.
//
// Docs:
//   https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ts-universal-events-touch
//   https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ts-gesture-settings
//   https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-interaction-development-guide-touch-screen

export const FINGER_PRESSURE: number = 0.5;
export const RAW_PRESSURE_MAX: number = 65535;
const MIN_STYLUS_PRESSURE: number = 0.05;
// OH_NATIVEXCOMPONENT_SOURCETOOL_RUBBER (native_interface_xcomponent.h).
const SOURCE_TOOL_RUBBER: number = 3;

export enum InputKind {
  Stylus = 0,
  Finger = 1,
  Mouse = 2,
  Other = 3,
  StylusEraser = 4,
}

export class StylusTool {
  // Classifies event.sourceTool into the pointer kinds MathNote understands.
  static classify(sourceTool: SourceTool): InputKind {
    if (sourceTool === SourceTool.Pen) {
      return InputKind.Stylus;
    }
    if (sourceTool === SourceTool.Finger) {
      return InputKind.Finger;
    }
    const numeric: number = sourceTool as number;
    if (numeric === SOURCE_TOOL_RUBBER) {
      return InputKind.StylusEraser;
    }
    if (sourceTool === SourceTool.MOUSE || sourceTool === SourceTool.TOUCHPAD) {
      return InputKind.Mouse;
    }
    return InputKind.Other;
  }

  // Finger / mouse are accepted unless "仅手写笔" (stylusOnly) is enabled.
  static acceptsDrawing(kind: InputKind, stylusOnly: boolean): boolean {
    if (kind === InputKind.Stylus || kind === InputKind.StylusEraser) {
      return true;
    }
    if (kind === InputKind.Finger) {
      return !stylusOnly;
    }
    if (kind === InputKind.Mouse) {
      return !stylusOnly;
    }
    return false;
  }

  static isStylus(kind: InputKind): boolean {
    return kind === InputKind.Stylus || kind === InputKind.StylusEraser;
  }

  static hint(kind: InputKind): string {
    if (kind === InputKind.Stylus) {
      return '手写笔 · 压感';
    }
    if (kind === InputKind.StylusEraser) {
      return '手写笔 · 橡皮';
    }
    if (kind === InputKind.Finger) {
      return '手指 · 固定压感';
    }
    if (kind === InputKind.Mouse) {
      return '鼠标 / 触控板';
    }
    return '未知输入';
  }
}

export function clampPressure(value: number): number {
  if (!Number.isFinite(value)) {
    return FINGER_PRESSURE;
  }
  return Math.min(1, Math.max(MIN_STYLUS_PRESSURE, value));
}

// For controllers reporting a unit-range pressure (BaseEvent.pressure, 0..1).
export function normalizeUnitPressure(raw: number | undefined): number {
  if (raw === undefined || !Number.isFinite(raw) || raw <= 0) {
    return FINGER_PRESSURE;
  }
  return clampPressure(raw);
}

// For controllers reporting a raw 0..65535 pressure (HistoricalPoint.force, API 10+).
export function normalizeRawPressure(raw: number | undefined): number {
  if (raw === undefined || !Number.isFinite(raw) || raw <= 0) {
    return FINGER_PRESSURE;
  }
  return clampPressure(raw / RAW_PRESSURE_MAX);
}

// Pressure of the touch that triggered the current onTouch callback.
// BaseEvent.pressure (API 9+): unit range, typical 0..1, may exceed 1 on some devices.
export function pressureForCurrentTouch(event: TouchEvent): number {
  const base: number = event.pressure;
  return normalizeUnitPressure(base);
}

// Pressure of a coalesced historical point (HistoricalPoint.force, API 10+, 0..65535).
export function pressureForHistoricalPoint(point: HistoricalPoint): number {
  return normalizeRawPressure(point.force);
}

// BaseEvent.timestamp / HistoricalPoint.timestamp are nanoseconds since boot.
export function nanosToMillis(ns: number): number {
  if (!Number.isFinite(ns) || ns <= 0) {
    return 0;
  }
  return ns / 1000000;
}
