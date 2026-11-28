import { execFile } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { promisify } from "node:util";

const execFileAsync = promisify(execFile);

export const DAEMON_LABEL = "com.local.raycast-reverse-mouse-direction";
export const APP_SUPPORT_DIR = path.join(os.homedir(), "Library", "Application Support", "raycast-reverse-mouse-direction");
export const APP_BUNDLE_PATH = path.join(APP_SUPPORT_DIR, "MouseScrollReverser.app");
export const BINARY_PATH = path.join(APP_BUNDLE_PATH, "Contents", "MacOS", "MouseScrollReverser");
export const LAUNCH_AGENTS_DIR = path.join(os.homedir(), "Library", "LaunchAgents");
export const PLIST_PATH = path.join(LAUNCH_AGENTS_DIR, `${DAEMON_LABEL}.plist`);
export const LOG_OUT_PATH = "/tmp/raycast-reverse-mouse-direction.out.log";
export const LOG_ERR_PATH = "/tmp/raycast-reverse-mouse-direction.err.log";
const LOCK_DIR = "/tmp/raycast-reverse-mouse-direction.lock";
const LOCK_STALE_MS = 10_000;
const EXIT_NO_PERMISSION = 77;

export class PermissionRequiredError extends Error {
  constructor(message = "Accessibility permission is required for MouseScrollReverser.") {
    super(message);
    this.name = "PermissionRequiredError";
  }
}

export interface DaemonStatus {
  loaded: boolean;
  running: boolean;
  pid?: number;
  lastExitCode?: number;
}

export interface StartDaemonOptions {
  reverseHorizontal: boolean;
}

function getGuiDomain(): string {
  const uid = process.getuid ? process.getuid() : 501;
  return `gui/${uid}`;
}

function getServiceTarget(): string {
  return `${getGuiDomain()}/${DAEMON_LABEL}`;
}

function escapeXml(value: string): string {
  return value
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&apos;");
}

function buildPlistContent(options: StartDaemonOptions): string {
  const programArgs = [BINARY_PATH];
  if (options.reverseHorizontal) {
    programArgs.push("--reverse-horizontal");
  }

  const argsXml = programArgs.map((arg) => `      <string>${escapeXml(arg)}</string>`).join("\n");

  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${escapeXml(DAEMON_LABEL)}</string>
  <key>ProgramArguments</key>
  <array>
${argsXml}
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <dict>
    <key>SuccessfulExit</key>
    <false/>
  </dict>
  <key>ThrottleInterval</key>
  <integer>10</integer>
  <key>StandardOutPath</key>
  <string>${escapeXml(LOG_OUT_PATH)}</string>
  <key>StandardErrorPath</key>
  <string>${escapeXml(LOG_ERR_PATH)}</string>
</dict>
</plist>
`;
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

export function isBinaryInstalled(): boolean {
  try {
    fs.accessSync(BINARY_PATH, fs.constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

export async function promptAccessibilityPermission(): Promise<void> {
  // Launch via LaunchServices (`open -n -a`) so macOS TCC attributes the prompt
  // to MouseScrollReverser.app itself rather than inheriting Raycast's TCC identity.
  try {
    await execFileAsync("open", ["-n", "-a", APP_BUNDLE_PATH, "--args", "--prompt-permission"]);
  } catch {
    // Ignore non-zero exit or LaunchServices error; still open System Settings below.
  }
  await execFileAsync("open", ["x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]);
}

export async function getDaemonStatus(): Promise<DaemonStatus> {
  try {
    const { stdout } = await execFileAsync("launchctl", ["print", getServiceTarget()]);
    const stateMatch = stdout.match(/state\s*=\s*(\w+)/);
    const pidMatch = stdout.match(/\bpid\s*=\s*(\d+)/);
    const lastExitMatch = stdout.match(/last exit code\s*=\s*(\d+)/);
    const state = stateMatch?.[1];
    const pid = pidMatch ? Number.parseInt(pidMatch[1], 10) : undefined;
    const lastExitCode = lastExitMatch ? Number.parseInt(lastExitMatch[1], 10) : undefined;
    const running = state === "running" && typeof pid === "number" && pid > 0;
    return { loaded: true, running, pid, lastExitCode };
  } catch {
    return { loaded: false, running: false };
  }
}

async function bootoutIfLoaded(): Promise<void> {
  try {
    await execFileAsync("launchctl", ["bootout", getServiceTarget()]);
  } catch {
    // Ignore when service is not loaded or already stopped.
  }
}

export async function stopDaemon(): Promise<void> {
  await bootoutIfLoaded();
  try {
    fs.unlinkSync(PLIST_PATH);
  } catch (error) {
    const err = error as NodeJS.ErrnoException;
    if (err.code !== "ENOENT") {
      throw error;
    }
  }
}

function readStderrTail(): string {
  try {
    const content = fs.readFileSync(LOG_ERR_PATH, "utf8").trim();
    if (!content) return "";
    return content.split("\n").at(-1) ?? "";
  } catch {
    return "";
  }
}

export async function startDaemon(options: StartDaemonOptions): Promise<void> {
  fs.mkdirSync(LAUNCH_AGENTS_DIR, { recursive: true });

  // Always clear any pre-existing loaded job first to guarantee a single instance.
  await bootoutIfLoaded();

  // Clear stale stderr log so we only inspect errors from this launch attempt.
  try {
    fs.writeFileSync(LOG_ERR_PATH, "", "utf8");
  } catch {
    // Ignore if log path cannot be cleared.
  }

  const plistContent = buildPlistContent(options);
  const tmpPlistPath = `${PLIST_PATH}.tmp.${process.pid}`;
  fs.writeFileSync(tmpPlistPath, plistContent, { encoding: "utf8", mode: 0o644 });
  fs.renameSync(tmpPlistPath, PLIST_PATH);

  try {
    await execFileAsync("launchctl", ["bootstrap", getGuiDomain(), PLIST_PATH]);
  } catch (error) {
    await stopDaemon();
    throw error;
  }

  // Verify the daemon stays alive after bootstrap.
  let lastStatus: DaemonStatus = { loaded: true, running: false };
  for (let attempt = 0; attempt < 10; attempt++) {
    await sleep(150);
    lastStatus = await getDaemonStatus();
    if (lastStatus.running) {
      return;
    }
    if (lastStatus.lastExitCode === EXIT_NO_PERMISSION) {
      await stopDaemon();
      throw new PermissionRequiredError();
    }
  }

  const stderrTail = readStderrTail();
  await stopDaemon();

  if (lastStatus.lastExitCode === EXIT_NO_PERMISSION || stderrTail.includes("Accessibility permission")) {
    throw new PermissionRequiredError();
  }

  const stderrHint = stderrTail ? ` (${stderrTail})` : "";
  throw new Error(`Daemon failed to start${stderrHint}`);
}

export async function withToggleLock<T>(fn: () => Promise<T>): Promise<T> {
  let acquired = false;

  for (let attempt = 0; attempt < 20; attempt++) {
    try {
      fs.mkdirSync(LOCK_DIR);
      acquired = true;
      break;
    } catch (error) {
      const err = error as NodeJS.ErrnoException;
      if (err.code !== "EEXIST") {
        throw error;
      }
      try {
        const stat = fs.statSync(LOCK_DIR);
        if (Date.now() - stat.mtimeMs > LOCK_STALE_MS) {
          fs.rmSync(LOCK_DIR, { recursive: true, force: true });
          continue;
        }
      } catch {
        continue;
      }
      await sleep(100);
    }
  }

  if (!acquired) {
    throw new Error("Another toggle operation is already in progress.");
  }

  try {
    return await fn();
  } finally {
    fs.rmSync(LOCK_DIR, { recursive: true, force: true });
  }
}
