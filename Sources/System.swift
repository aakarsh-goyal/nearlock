import AppKit
import CoreAudio
import IOKit.pwr_mgt
import OpenDirectory
import Security

/// Everything that touches macOS: locking, typing, Keychain, media.
enum Mac {
    static var screenLocked: Bool {
        guard let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (d["CGSSessionScreenIsLocked"] as? Int) == 1
    }

    @discardableResult
    static func lockScreen() -> Bool {
        typealias Lock = @convention(c) () -> Int32
        guard let lib = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW),
              let sym = dlsym(lib, "SACLockScreenImmediate") else { return false }
        return unsafeBitCast(sym, to: Lock.self)() == 0
    }

    static func startScreensaver() {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app"),
                                           configuration: .init())
    }

    static func sleepDisplay() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["displaysleepnow"]
        try? p.run()
    }

    private static var wakeAssertion = IOPMAssertionID(0)
    static func wakeDisplay() {
        IOPMAssertionDeclareUserActivity("Nearlock" as CFString, kIOPMUserActiveLocal, &wakeAssertion)
    }

    static var canType: Bool { AXIsProcessTrusted() }

    static func requestAccessibility() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        openSettings("Privacy_Accessibility")
    }

    static func openSettings(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    private static func key(_ code: CGKeyCode, _ source: CGEventSource?) {
        CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)?.post(tap: .cghidEventTap)
    }

    static func pressEscape() { key(0x35, CGEventSource(stateID: .hidSystemState)) }

    /// Types into the lock screen. Re-checks the lock before every chunk so the password never lands in an app.
    static func typeAtLockScreen(_ password: String) -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        let units = Array(password.utf16)
        for start in stride(from: 0, to: units.count, by: 20) {
            guard screenLocked else { return false }
            let chunk = Array(units[start..<min(start + 20, units.count)])
            let down = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: true)
            down?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
            down?.post(tap: .cghidEventTap)
            CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: false)?.post(tap: .cghidEventTap)
        }
        guard screenLocked else { return false }
        key(36, source)
        return true
    }

    // MARK: Media

    private static func audioIDs(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func flag(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private static var processes: [AudioObjectID] {
        audioIDs(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
    }

    /// True when any app is using a microphone, which we treat as a call.
    static var onCall: Bool { processes.contains { flag($0, kAudioProcessPropertyIsRunningInput) } }

    static var mediaPlaying: Bool {
        let players = ["com.apple.Music", "com.apple.TV", "com.apple.podcasts", "com.apple.Safari", "com.apple.WebKit",
                       "com.apple.QuickTimePlayerX", "com.spotify.client", "com.google.Chrome", "org.mozilla.firefox",
                       "org.videolan.vlc", "com.colliderli.iina", "company.thebrowser", "com.brave.Browser", "com.microsoft.edgemac"]
        return !onCall && processes.contains { id in
            guard flag(id, kAudioProcessPropertyIsRunningOutput) else { return false }
            var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            var name: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &name) == noErr,
                  let bundle = name?.takeRetainedValue() as String? else { return false }
            return players.contains { bundle.hasPrefix($0) }
        }
    }

    static func pressPlayPause() {
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            NSEvent.otherEvent(with: .systemDefined, location: .zero,
                               modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)), timestamp: 0,
                               windowNumber: 0, context: nil, subtype: 8, data1: (16 << 16) | (state << 8), data2: -1)?
                .cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

enum Password {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Bundle.main.bundleIdentifier ?? "local.nearlock",
         kSecAttrAccount as String: NSUserName()]
    }

    /// Asks macOS whether this really is the login password, so a typo is never typed at the lock screen.
    static func isCorrect(_ password: String) -> Bool {
        guard let node = try? ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeLocalNodes)),
              let record = try? node.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil)
        else { return false }
        return (try? record.verifyPassword(password)) != nil
    }

    static func save(_ password: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecAttrLabel as String] = "Nearlock login password"
        item[kSecValueData as String] = Data(password.utf8)
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func load() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static var exists: Bool {
        var q = query
        q[kSecReturnAttributes as String] = true
        var out: AnyObject?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}
