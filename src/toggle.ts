import { getPreferenceValues, showHUD } from "@raycast/api";
import {
  BINARY_PATH,
  checkPermission,
  getDaemonStatus,
  isBinaryInstalled,
  openAccessibilitySettings,
  startDaemon,
  stopDaemon,
  withToggleLock,
} from "./lib/daemon";

interface Preferences {
  reverseHorizontal?: boolean;
}

export default async function Command() {
  try {
    await withToggleLock(async () => {
      if (!isBinaryInstalled()) {
        await showHUD(`Daemon not built yet. Run "npm run build:daemon" (${BINARY_PATH})`);
        return;
      }

      const status = await getDaemonStatus();

      if (status.running || status.loaded) {
        await stopDaemon();
        await showHUD("Mouse Scroll Reversal: OFF");
        return;
      }

      const trusted = await checkPermission(false);
      if (!trusted) {
        await checkPermission(true);
        await openAccessibilitySettings();
        await showHUD("Accessibility Permission Required — Enable mouse-scroll-reverser and retry");
        return;
      }

      const preferences = getPreferenceValues<Preferences>();
      await startDaemon({
        reverseHorizontal: Boolean(preferences.reverseHorizontal),
      });
      await showHUD("Mouse Scroll Reversal: ON");
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    await showHUD(`Mouse Scroll Reversal Error: ${message}`);
  }
}
