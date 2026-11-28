import ApplicationServices
import CoreGraphics
import Darwin
import Foundation

private let kVersion = "0.1.0"
private let kExitNoPermission: Int32 = 77 // EX_NOPERM

private final class ReverserContext {
    var eventTap: CFMachPort?
    let reverseHorizontal: Bool

    init(reverseHorizontal: Bool) {
        self.reverseHorizontal = reverseHorizontal
    }
}

private func printUsage() {
    let usage = """
    mouse-scroll-reverser v\(kVersion)
    Reverses scroll wheel direction for discrete (non-continuous) mouse wheels
    while leaving macOS trackpad (continuous) scrolling untouched.

    Usage:
      mouse-scroll-reverser [options]

    Options:
      --reverse-horizontal   Also reverse horizontal scroll (Axis 2 / Shift + Wheel)
      --check-permission     Check Accessibility permission without prompting (exit 0 or 77)
      --prompt-permission    Trigger macOS Accessibility permission prompt (exit 0 or 77)
      --version              Print version and exit
      -h, --help             Print this help message and exit
    """
    print(usage)
}

private func writeStderr(_ message: String) {
    if let data = (message + "\n").data(using: .utf8) {
        FileHandle.standardError.write(data)
    }
}

private func checkAccessibilityPermission(prompt: Bool) -> Bool {
    if prompt {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
    return AXIsProcessTrusted()
}

private let scrollEventCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo = userInfo else {
        return Unmanaged.passUnretained(event)
    }
    let context = Unmanaged<ReverserContext>.fromOpaque(userInfo).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = context.eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }

    guard type == .scrollWheel else {
        return Unmanaged.passUnretained(event)
    }

    // Trackpads and Magic Mouse emit continuous scroll events (isContinuous != 0).
    // Standard physical scroll-wheel mice emit discrete scroll events (isContinuous == 0).
    let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous)
    if isContinuous != 0 {
        return Unmanaged.passUnretained(event)
    }

    // Read all vertical delta fields before mutating any of them, because CoreGraphics
    // may recompute derived fields when scrollWheelEventDeltaAxis1 is updated.
    let delta1 = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
    let pointDelta1 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
    let fixedPtDelta1 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)

    event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -delta1)
    event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -pointDelta1)
    event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -fixedPtDelta1)

    if context.reverseHorizontal {
        let delta2 = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        let pointDelta2 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
        let fixedPtDelta2 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)

        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -delta2)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -pointDelta2)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -fixedPtDelta2)
    }

    return Unmanaged.passUnretained(event)
}

func run() -> Never {
    let args = Array(CommandLine.arguments.dropFirst())
    var reverseHorizontal = false
    var modeCheckPermission = false
    var modePromptPermission = false

    for arg in args {
        switch arg {
        case "--reverse-horizontal":
            reverseHorizontal = true
        case "--check-permission":
            modeCheckPermission = true
        case "--prompt-permission":
            modePromptPermission = true
        case "--version":
            print(kVersion)
            exit(0)
        case "-h", "--help":
            printUsage()
            exit(0)
        default:
            writeStderr("Unknown option: \(arg)")
            printUsage()
            exit(64) // EX_USAGE
        }
    }

    if modeCheckPermission || modePromptPermission {
        let trusted = checkAccessibilityPermission(prompt: modePromptPermission)
        if trusted {
            print("trusted")
            exit(0)
        } else {
            if modePromptPermission {
                // Keep process alive briefly so TCC registers the app bundle in Accessibility settings.
                usleep(500_000)
            }
            writeStderr("Accessibility permission not granted.")
            exit(kExitNoPermission)
        }
    }

    guard checkAccessibilityPermission(prompt: false) else {
        writeStderr("Error: Accessibility permission is required. Grant access to this binary in System Settings -> Privacy & Security -> Accessibility.")
        exit(kExitNoPermission)
    }

    let context = ReverserContext(reverseHorizontal: reverseHorizontal)
    let eventMask: CGEventMask = 1 << CGEventType.scrollWheel.rawValue

    guard let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap,
        place: .headInsertEventTap,
        options: .defaultTap,
        eventsOfInterest: eventMask,
        callback: scrollEventCallback,
        userInfo: Unmanaged.passUnretained(context).toOpaque()
    ) else {
        writeStderr("Error: Failed to create CGEventTap. Verify Accessibility permission is granted.")
        exit(kExitNoPermission)
    }

    context.eventTap = tap

    let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    let mainRunLoop = CFRunLoopGetMain()
    CFRunLoopAddSource(mainRunLoop, runLoopSource, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)

    // Handle SIGTERM and SIGINT gracefully via DispatchSource on main queue.
    signal(SIGTERM, SIG_IGN)
    signal(SIGINT, SIG_IGN)

    let shutdown: () -> Void = {
        if let activeTap = context.eventTap {
            CGEvent.tapEnable(tap: activeTap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(mainRunLoop, source, .commonModes)
        }
        CFRunLoopStop(mainRunLoop)
    }

    let sigtermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    sigtermSource.setEventHandler(handler: shutdown)
    sigtermSource.resume()

    let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    sigintSource.setEventHandler(handler: shutdown)
    sigintSource.resume()

    print("mouse-scroll-reverser started (pid=\(getpid()), reverseHorizontal=\(reverseHorizontal))")
    fflush(stdout)

    CFRunLoopRun()

    sigtermSource.cancel()
    sigintSource.cancel()
    print("mouse-scroll-reverser stopped")
    fflush(stdout)
    exit(0)
}

run()
