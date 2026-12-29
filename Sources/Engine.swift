import Foundation

/// Pure proximity logic (no system calls), so it can be tested.
struct ProximityEngine {
    enum Presence: Equatable { case unknown, near, away }
    enum Event: Equatable { case arrived, leftFar, lostSignal }

    var unlockRSSI = -60
    var lockRSSI = -80
    var unlockEnabled = true
    var lockEnabled = true
    var lockDelay: TimeInterval = 5
    var signalTimeout: TimeInterval = 60

    private(set) var presence: Presence = .unknown
    private(set) var smoothed: Int?
    private(set) var weakSince: Date?
    private var history: [Int] = []
    private var lastSeen: Date?

    mutating func reset() {
        presence = .unknown; smoothed = nil; weakSince = nil; history = []; lastSeen = nil
    }

    /// Called after sleep so the gap is not counted as "signal lost".
    mutating func resume(at now: Date) {
        if lastSeen != nil { lastSeen = now }
        weakSince = nil; history = []
    }

    mutating func sample(_ raw: Int, at now: Date) -> Event? {
        let rssi = min(raw, 0)
        lastSeen = now
        let nearLine = unlockEnabled ? unlockRSSI : lockRSSI
        if presence != .near && rssi >= nearLine {
            presence = .near; history = [rssi]; smoothed = rssi; weakSince = nil
            return .arrived
        }
        history.append(rssi)
        if history.count > 5 { history.removeFirst() }
        smoothed = history.reduce(0, +) / history.count
        if lockEnabled && presence == .near && smoothed! < lockRSSI {
            if weakSince == nil { weakSince = now }
        } else {
            weakSince = nil
        }
        return tick(at: now)
    }

    /// Only ever reports leaving after the device was seen near, so a fresh start never locks by surprise.
    mutating func tick(at now: Date) -> Event? {
        guard presence == .near, lockEnabled else { return nil }
        if let since = weakSince, now.timeIntervalSince(since) >= lockDelay {
            presence = .away; weakSince = nil
            return .leftFar
        }
        if let seen = lastSeen, now.timeIntervalSince(seen) >= signalTimeout {
            presence = .away; weakSince = nil; smoothed = nil; history = []
            return .lostSignal
        }
        return nil
    }
}
