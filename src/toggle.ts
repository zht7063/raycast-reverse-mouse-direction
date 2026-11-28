import { getPreferenceValues, showHUD } from "@raycast/api";
import {
  APP_BUNDLE_PATH,
  getDaemonStatus,
  isBinaryInstalled,
  PermissionRequiredError,
  promptAccessibilityPermission,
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
        await showHUD(`Daemon not built yet. Run "npm run build:daemon" (${APP_BUNDLE_PATH})`);
        return;
      }

      const status = await getDaemonStatus();

      if (status.running || status.loaded) {
        await stopDaemon();
        await showHUD("Mouse Scroll Reversal: OFF");
        return;
      }

      const preferences = getPreferenceValues<Preferences>();
      try {
        await startDaemon({
          reverseHorizontal: Boolean(preferences.reverseHorizontal),
        });
        await showHUD("Mouse Scroll Reversal: ON");
      } catch (error) {
        if (error instanceof PermissionRequiredError) {
          await promptAccessibilityPermission();
          await showHUD("Accessibility Permission Required — Enable MouseScrollReverser in System Settings and retry");
          return;
        }
        throw error;
      }
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    await showHUD(`Mouse Scroll Reversal Error: ${message}`);
  }
}
