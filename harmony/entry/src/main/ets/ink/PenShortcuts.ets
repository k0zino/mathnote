// Loaded only on devices exposing the Pen Kit interaction service. Keep
// hardware events scoped to the visible editor, including in multi-window.
import { stylusInteraction } from '@kit.Penkit';
import { deviceInfo } from '@kit.BasicServicesKit';

export function listenToPen(toggle: () => void): () => void {
  if (deviceInfo.sdkApiVersion < 19 || !canIUse('SystemCapability.Stylus.StylusService')) {
    return () => {};
  }
  const cleanups: (() => void)[] = [];
  try {
    stylusInteraction.on('doubleTap', toggle);
    cleanups.push(() => { stylusInteraction.off('doubleTap', toggle); });
  } catch (_) {
    // Some models only support squeeze.
  }
  try {
    stylusInteraction.on('squeeze', toggle);
    cleanups.push(() => { stylusInteraction.off('squeeze', toggle); });
  } catch (_) {
    // Double tap remains available on earlier M-Pencils.
  }
  return () => {
    cleanups.forEach((remove: () => void) => {
      try {
        remove();
      } catch (_) {
        // The pen service can disappear when an accessory disconnects.
      }
    });
  };
}
