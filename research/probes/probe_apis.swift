import Foundation
import Metal
import CoreGraphics
import Darwin

print("=== 1. ProcessInfo Thermal & LowPower ===")
let pi = ProcessInfo.processInfo
print("thermalState rawValue: \(pi.thermalState.rawValue) (0=nominal,1=fair,2=serious,3=critical)")
print("isLowPowerModeEnabled: \(pi.isLowPowerModeEnabled)")
print("physicalMemory: \(pi.physicalMemory) bytes (\(Double(pi.physicalMemory) / 1073741824.0) GB)")
print("processorCount: \(pi.processorCount), activeProcessorCount: \(pi.activeProcessorCount)")

print("\n=== 2. Metal Device Capabilities ===")
if let dev = MTLCreateSystemDefaultDevice() {
    print("name: \(dev.name)")
    print("hasUnifiedMemory: \(dev.hasUnifiedMemory)")
    print("recommendedMaxWorkingSetSize: \(dev.recommendedMaxWorkingSetSize) bytes (\(dev.recommendedMaxWorkingSetSize / (1024*1024)) MB)")
    print("currentAllocatedSize: \(dev.currentAllocatedSize)")
    print("supportsRaytracing: \(dev.supportsRaytracing)")
    print("supportsFamily(.apple9): \(dev.supportsFamily(.apple9))")
    print("supportsFamily(.metal3): \(dev.supportsFamily(.metal3))")
    print("supportsFamily(.metal4): \(dev.supportsFamily(.metal4))")
    let counterSets = dev.counterSets ?? []
    print("counterSets count: \(counterSets.count)")
    for cs in counterSets {
        print("  - counterSet: \(cs.name)")
    }
} else {
    print("No Metal device")
}

print("\n=== 3. Display Mode & Refresh Rate ===")
let mainDisplay = CGMainDisplayID()
if let mode = CGDisplayCopyDisplayMode(mainDisplay) {
    print("width: \(mode.width), height: \(mode.height), pixelWidth: \(mode.pixelWidth), pixelHeight: \(mode.pixelHeight)")
    print("refreshRate: \(mode.refreshRate) Hz")
}
if let modes = CGDisplayCopyAllDisplayModes(mainDisplay, nil) as? [CGDisplayMode] {
    let rates = Set(modes.map { $0.refreshRate }).sorted()
    print("available refreshRates: \(rates)")
}

print("\n=== 4. libproc / proc_pidinfo (own PID vs PID 1 launchd) ===")
let myPid = getpid()
var taskInfo = proc_taskinfo()
let size = MemoryLayout<proc_taskinfo>.size
let resSelf = proc_pidinfo(myPid, PROC_PIDTASKINFO, 0, &taskInfo, Int32(size))
print("proc_pidinfo(self) bytes: \(resSelf) (expected \(size)), resident_size: \(taskInfo.pti_resident_size)")
var taskInfo1 = proc_taskinfo()
let resPid1 = proc_pidinfo(1, PROC_PIDTASKINFO, 0, &taskInfo1, Int32(size))
print("proc_pidinfo(pid=1) bytes: \(resPid1) (errno=\(errno))")

print("\n=== 5. Mach host_statistics64 ===")
var vmStat = vm_statistics64()
var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
let kr = withUnsafeMutablePointer(to: &vmStat) {
    $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
    }
}
print("host_statistics64(HOST_VM_INFO64) kr=\(kr), active=\(vmStat.active_count), wired=\(vmStat.wire_count), compressed=\(vmStat.compressor_page_count)")

print("\n=== 6. libIOReport.dylib symbol check ===")
if let handle = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) {
    let syms = ["IOReportCopyChannelsInGroup", "IOReportCreateSubscription", "IOReportCreateSamples", "IOReportSimpleGetIntegerValue", "IOReportChannelGetChannelName", "IOReportChannelGetGroup"]
    for s in syms {
        print("  \(s): \(dlsym(handle, s) != nil ? "FOUND" : "MISSING")")
    }
    dlclose(handle)
} else {
    print("dlopen(/usr/lib/libIOReport.dylib) failed")
}
