// Draws the flat command stream produced by the shared C++ ink core
// (mathnote::ink::buildStrokeCommands) onto an ArkUI CanvasRenderingContext2D.
//
// Command layout: [type, v0, v1, v2, v3] (5 numbers per command)
//   1 MoveTo(x, y)          2 LineTo(x, y)        3 Close()
//   4 Circle(cx, cy, r)     5 Rect(x, y, w, h)

import { HIGHLIGHTER_ALPHA } from '../model/Types';
import { PageTransform } from './InkGeometry';

export const CMD_MOVE_TO: number = 1;
export const CMD_LINE_TO: number = 2;
export const CMD_CLOSE: number = 3;
export const CMD_CIRCLE: number = 4;
export const CMD_RECT: number = 5;
export const COMMAND_STRIDE: number = 5;

export function alphaForBrush(brush: number): number {
  return brush === 3 ? HIGHLIGHTER_ALPHA : 1.0;
}

export function drawInkCommands(ctx: CanvasRenderingContext2D, commands: number[], color: string,
  transform: PageTransform, alpha: number): void {
  if (commands.length < COMMAND_STRIDE) {
    return;
  }
  const scale = transform.scale;
  ctx.save();
  ctx.globalAlpha = alpha;
  ctx.fillStyle = color;

  for (let i = 0; i + COMMAND_STRIDE - 1 < commands.length; i += COMMAND_STRIDE) {
    const type = commands[i];
    if (type === CMD_MOVE_TO) {
      const x = transform.offsetX + commands[i + 1] * scale;
      const y = transform.offsetY + commands[i + 2] * scale;
      ctx.beginPath();
      ctx.moveTo(x, y);
    } else if (type === CMD_LINE_TO) {
      const x = transform.offsetX + commands[i + 1] * scale;
      const y = transform.offsetY + commands[i + 2] * scale;
      ctx.lineTo(x, y);
    } else if (type === CMD_CLOSE) {
      ctx.closePath();
      ctx.fill();
    } else if (type === CMD_CIRCLE) {
      const cx = transform.offsetX + commands[i + 1] * scale;
      const cy = transform.offsetY + commands[i + 2] * scale;
      const r = Math.max(0.2, commands[i + 3]) * scale;
      ctx.beginPath();
      ctx.arc(cx, cy, r, 0, Math.PI * 2);
      ctx.fill();
    } else if (type === CMD_RECT) {
      ctx.fillRect(transform.offsetX + commands[i + 1] * scale,
        transform.offsetY + commands[i + 2] * scale,
        commands[i + 3] * scale,
        commands[i + 4] * scale);
    }
  }
  ctx.restore();
}
