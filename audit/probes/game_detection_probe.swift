import Foundation
import AppKit
import Darwin

let apps = NSWorkspace.shared.runningApplications
print("NSWORKSPACE_RUNNING_APPS=\(apps.count)")
var sampleCount = 0
for app in apps {
    guard let bid = app.bundleIdentifier else { continue }
    if app.activationPolicy == .regular || bid.contains("steam") || bid.contains("cyberpunk") {
        let pid = app.processIdentifier
        var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let plen = proc_pidpath(pid, &pathBuf, UInt32(MAXPATHLEN))
        let exePath = plen > 0 ? String(cString: pathBuf) : "<unavailable>"
        var bsd = proc_bsdinfo()
        let blen = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, Int32(MemoryLayout<proc_bsdinfo>.size))
        let ppid = blen > 0 ? bsd.pbi_ppid : 0
        let startSec = blen > 0 ? bsd.pbi_start_tvsec : 0
        print("  APP bundle=\(bid) pid=\(pid) ppid=\(ppid) start_tvsec=\(startSec) active=\(app.isActive) path=\(exePath)")
        sampleCount += 1
        if sampleCount >= 8 { break }
    }
}
