import Foundation
var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "PASS" : "FAIL", name); if !ok { failures += 1 } }
let t = Date(timeIntervalSince1970: 0)
func at(_ s: Double) -> Date { t.addingTimeInterval(s) }

var e = ProximityEngine()
check(e.tick(at: at(999)) == nil, "no lock before device is ever seen")
check(e.sample(-90, at: at(0)) == nil && e.presence == .unknown, "weak first signal does nothing")
check(e.sample(-50, at: at(1)) == .arrived, "strong signal arrives")
var ev: ProximityEngine.Event?
for i in 2...6 { ev = e.sample(-90, at: at(Double(i))) ?? ev }
check(ev == nil, "waits for the delay")
for i in 7...12 { ev = e.sample(-90, at: at(Double(i))) ?? ev }
check(ev == .leftFar, "locks after staying far")
check(e.sample(-50, at: at(20)) == .arrived, "returns")
check(e.tick(at: at(79)) == nil, "no timeout early")
check(e.tick(at: at(80)) == .lostSignal, "locks when signal lost")
_ = e.sample(-50, at: at(100)); e.resume(at: at(1000))
check(e.tick(at: at(1001)) == nil, "sleep gap is not a lost signal")
e.lockEnabled = false
check(e.tick(at: at(5000)) == nil, "lock disabled never locks")
exit(failures == 0 ? 0 : 1)
