// spike.swift — feasibility test for disabling/enabling a display via private CGS/SLS API.
// Usage: spike list | off <id> | on <id>
import CoreGraphics
import Foundation

typealias ConfigureEnabledFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError

func loadConfigureEnabled() -> ConfigureEnabledFn? {
    let paths = [
        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
        "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
    ]
    for path in paths {
        guard let handle = dlopen(path, RTLD_LAZY) else { continue }
        for name in ["SLSConfigureDisplayEnabled", "CGSConfigureDisplayEnabled"] {
            if let sym = dlsym(handle, name) {
                print("using \(name) from \(path)")
                return unsafeBitCast(sym, to: ConfigureEnabledFn.self)
            }
        }
    }
    return nil
}

func onlineDisplays() -> [CGDirectDisplayID] {
    var count: UInt32 = 0
    CGGetOnlineDisplayList(0, nil, &count)
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    CGGetOnlineDisplayList(count, &ids, &count)
    return Array(ids.prefix(Int(count)))
}

func activeDisplays() -> [CGDirectDisplayID] {
    var count: UInt32 = 0
    CGGetActiveDisplayList(0, nil, &count)
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    CGGetActiveDisplayList(count, &ids, &count)
    return Array(ids.prefix(Int(count)))
}

func list() {
    let active = Set(activeDisplays())
    for id in onlineDisplays() {
        let b = CGDisplayBounds(id)
        print(String(format: "id=%u builtin=%@ active=%@ vendor=0x%x model=0x%x bounds=%.0fx%.0f@%.0f,%.0f",
                     id, CGDisplayIsBuiltin(id) != 0 ? "yes" : "no", active.contains(id) ? "yes" : "no",
                     CGDisplayVendorNumber(id), CGDisplayModelNumber(id),
                     b.width, b.height, b.origin.x, b.origin.y))
    }
}

func setEnabled(_ id: CGDirectDisplayID, _ enabled: Bool) -> Int32 {
    if !enabled {
        if CGDisplayIsBuiltin(id) != 0 { print("refusing: built-in display"); return 2 }
        let others = activeDisplays().filter { $0 != id }
        if others.isEmpty { print("refusing: last active display"); return 2 }
    }
    guard let fn = loadConfigureEnabled() else { print("private API not found"); return 1 }
    for option in [CGConfigureOption.permanently, .forSession] {
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success else { print("begin failed"); return 1 }
        let err = fn(cfg, id, enabled)
        if err != .success {
            print("configureEnabled error \(err.rawValue)")
            CGCancelDisplayConfiguration(cfg)
            return 1
        }
        let done = CGCompleteDisplayConfiguration(cfg, option)
        print("complete(\(option.rawValue)) -> \(done.rawValue)")
        if done == .success { return 0 }
    }
    return 1
}

let args = CommandLine.arguments
switch (args.count > 1 ? args[1] : "list") {
case "list": list()
case "off", "on":
    guard args.count > 2, let id = UInt32(args[2]) else { print("need display id"); exit(1) }
    exit(setEnabled(id, args[1] == "on"))
default: print("usage: spike list | off <id> | on <id>")
}
