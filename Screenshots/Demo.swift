import AppKit
import SwiftUI

/// Sample data and a clean backdrop for README screenshots. Compiled only with -D DEMO.
@MainActor
enum Demo {
    static var backdrop: NSWindow?

    static func load(_ m: Model) {
        let phone = UUID()
        m.deviceID = phone
        m.deviceName = "My iPhone"
        m.unlockRSSI = -62; m.lockRSSI = -75
        m.autoLock = true; m.autoUnlock = true; m.practice = false
        m.pauseMedia = true; m.stayOpenOnCalls = true; m.wakeOnApproach = true
        m.bluetooth = .poweredOn
        m.canType = true; m.hasPassword = true
        m.presence = .near
        m.signal = -52
        let wave = (0..<80).map { i -> Int in
            let x = Double(i)
            let dip = i > 24 && i < 48 ? 30 * sin(Double(i - 24) / 24 * .pi) : 0
            return Int(-52 + 3 * sin(x / 4) + 2 * sin(x / 1.7) - dip)
        }
        m.points = wave.enumerated().map { SignalPoint(id: $0.offset, value: $0.element) }
        m.devices = [("My iPhone", -52), ("My Apple Watch", -55), ("Wireless Headphones", -66), ("Keyboard", -71), ("Living Room TV", -83)]
            .enumerated().map { i, d in FoundDevice(id: i == 0 ? phone : UUID(), name: d.0, rssi: d.1, seen: Date(), named: true) }
        let now = Date()
        m.activity = [("Unlocked for you", "lock.open.fill", 2.0), ("My iPhone is nearby", "figure.walk.arrival", 2.1),
                      ("Locked: My iPhone moved away", "lock.fill", 14), ("Unlocked for you", "lock.open.fill", 58),
                      ("Locked: Lost the signal from My iPhone", "lock.fill", 92), ("Paused automatic lock and unlock", "pause", 180),
                      ("Resumed", "play", 150), ("Now watching My iPhone", "checkmark.circle", 1500)]
            .sorted { $0.2 < $1.2 }
            .map { Activity(date: now.addingTimeInterval(-$0.2 * 60), text: $0.0, symbol: $0.1) }
        showBackdrop()
    }

    private static func showBackdrop() {
        guard let screen = NSScreen.screens.first else { return }
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        // The menu panel is glass, so it is captured over a pale backdrop to keep its text crisp.
        let light = UserDefaults.standard.bool(forKey: "lightBackdrop")
        window.contentView = NSHostingView(rootView: LinearGradient(
            colors: light ? [Color(white: 0.97), Color(white: 0.93)]
                : [Color(red: 0.07, green: 0.11, blue: 0.27), Color(red: 0.16, green: 0.36, blue: 0.62), Color(red: 0.22, green: 0.66, blue: 0.66)],
            startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
        window.appearance = NSAppearance(named: .aqua)
        window.isReleasedWhenClosed = false
        NSApp.appearance = NSAppearance(named: .aqua)
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()
        backdrop = window
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            NSApp.activate()
            guard let main = NSApp.windows.first(where: { $0.styleMask.contains(.titled) }) else { return }
            let area = screen.visibleFrame, size = NSSize(width: 940, height: 840)
            main.setFrame(NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height), display: true)
            if light { main.orderOut(nil) } else { main.makeKeyAndOrderFront(nil) }  // nothing shows through the menu
        }
    }
}
