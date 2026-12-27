// Thin typed wrapper around libink.so (NAPI bridge in entry/src/main/cpp/ink_napi.cpp).
import ink from 'libink.so';

export function renderStrokeCommands(points: number[], brush: number, size: number): number[] {
  if (points.length < 4) {
    return [];
  }
  return ink.renderStroke(points, brush, size);
}

export function isNativeInkAvailable(): boolean {
  return typeof ink.renderStroke === 'function';
}
