// Prints "x,y,w,h" of a process's largest normal window, with padding.
import CoreGraphics
import Foundation
let pid = Int(CommandLine.arguments[1])!, pad = Double(CommandLine.arguments[2])!
let panel = CommandLine.arguments.contains("panel")
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
let screen = CGDisplayBounds(CGMainDisplayID())
let rects = list.filter { $0[kCGWindowOwnerPID as String] as? Int == pid && (($0[kCGWindowLayer as String] as? Int ?? 0) == 0) != panel }
    .compactMap { CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! CFDictionary) }
    .filter { $0.width < screen.width && $0.height > 100 }
let r = rects.max { $0.width * $0.height < $1.width * $1.height }!.insetBy(dx: -pad, dy: -pad)
print("\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))")
