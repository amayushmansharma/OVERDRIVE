import Foundation
import AppKit
import Darwin

func readSelfUsage() -> (userNs: UInt64, sysNs: UInt64, footprintMB: Double, rssMB: Double, wakeups: UInt64) {
    var ru = rusage_info_v4()
    let res = withUnsafeMutablePointer(to: &ru) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
        }
    }
    var ti = proc_taskinfo()
    proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &ti, Int32(MemoryLayout<proc_taskinfo>.size))
    if res == 0 {
        return (ru.ri_user_time, ru.ri_system_time, Double(ru.ri_phys_footprint) / 1048576.0, Double(ti.pti_resident_size) / 1048576.0, ru.ri_interrupt_wkups)
    }
    return (0, 0, 0, 0, 0)
}

func sampleMachCPUAndVM() {
    var cpuInfo = host_cpu_load_info_data_t()
    var cpuCount = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
    _ = withUnsafeMutablePointer(to: &cpuInfo) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(cpuCount)) {
            host_statistics64(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &cpuCount)
        }
    }
    var numCPUs: natural_t = 0
    var perCore: processor_info_array_t?
    var perCoreCount: mach_msg_type_number_t = 0
    if host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPUs, &perCore, &perCoreCount) == KERN_SUCCESS, let p = perCore {
        vm_deallocate(mach_task_self_, vm_address_t(bitPattern: p), vm_size_t(Int(perCoreCount) * MemoryLayout<integer_t>.stride))
    }
    var vm = vm_statistics64()
    var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
    _ = withUnsafeMutablePointer(to: &vm) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
            host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount)
        }
    }
}

func sampleProcessAndJSON() {
    let apps = NSWorkspace.shared.runningApplications
    var payload: [[String: Any]] = []
    for app in apps.prefix(10) {
        if let bid = app.bundleIdentifier {
            payload.append(["bundle": bid, "pid": app.processIdentifier])
        }
    }
    _ = try? JSONSerialization.data(withJSONObject: payload)
}

// Setup IOReport dynamically using raw pointers + explicit CFRelease (no ARC over-release)
@_silgen_name("CFRelease") func cfRelease(_ cf: UnsafeMutableRawPointer)

let iorHandle = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW)
typealias CopyChannelsFn = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> UnsafeMutableRawPointer?
typealias CreateSubFn = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer, UnsafeMutablePointer<UnsafeMutableRawPointer?>, UInt64, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
typealias CreateSamplesFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
typealias CreateDeltaFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?

var sub: UnsafeMutableRawPointer? = nil
var subbed: UnsafeMutableRawPointer? = nil
var fnSamples: CreateSamplesFn? = nil
var fnDelta: CreateDeltaFn? = nil
var prevSample: UnsafeMutableRawPointer? = nil

if let h = iorHandle,
   let sCopy = dlsym(h, "IOReportCopyChannelsInGroup"),
   let sSub = dlsym(h, "IOReportCreateSubscription"),
   let sSamp = dlsym(h, "IOReportCreateSamples"),
   let sDelta = dlsym(h, "IOReportCreateSamplesDelta") {
    let fnCopy = unsafeBitCast(sCopy, to: CopyChannelsFn.self)
    let fnSub = unsafeBitCast(sSub, to: CreateSubFn.self)
    fnSamples = unsafeBitCast(sSamp, to: CreateSamplesFn.self)
    fnDelta = unsafeBitCast(sDelta, to: CreateDeltaFn.self)
    if let ch = fnCopy("Energy Model" as CFString, nil, 0, 0, 0) {
        sub = fnSub(nil, ch, &subbed, 0, nil)
        cfRelease(ch)
        if let s = sub, let sd = subbed, let fs = fnSamples {
            prevSample = fs(s, sd, nil)
        }
    }
}

func sampleIOReport() {
    guard let s = sub, let sd = subbed, let fs = fnSamples, let fd = fnDelta, let prev = prevSample else { return }
    if let cur = fs(s, sd, nil) {
        if let delta = fd(prev, cur, nil) {
            cfRelease(delta)
        }
        cfRelease(prev)
        prevSample = cur
    }
}

func runStage(name: String, intervalMs: Int, durationMs: Int, work: () -> Void) {
    let iterations = max(2, durationMs / intervalMs)
    let u0 = readSelfUsage()
    let tStart = DispatchTime.now().uptimeNanoseconds
    var latenciesUs: [Double] = []
    var maxFootprint = u0.footprintMB

    for _ in 0..<iterations {
        let s0 = DispatchTime.now().uptimeNanoseconds
        work()
        let s1 = DispatchTime.now().uptimeNanoseconds
        latenciesUs.append(Double(s1 - s0) / 1000.0)
        let curUse = readSelfUsage()
        if curUse.footprintMB > maxFootprint { maxFootprint = curUse.footprintMB }
        usleep(UInt32(intervalMs * 1000))
    }

    let tEnd = DispatchTime.now().uptimeNanoseconds
    let u1 = readSelfUsage()
    let wallNs = Double(tEnd - tStart)
    let cpuNs = Double((u1.userNs - u0.userNs) + (u1.sysNs - u0.sysNs))
    let cpuPctOneCore = (cpuNs / wallNs) * 100.0
    let cpuPctTotal = cpuPctOneCore / Double(ProcessInfo.processInfo.processorCount)
    let sortedLat = latenciesUs.sorted()
    let medLat = sortedLat[sortedLat.count / 2]
    let p95Lat = sortedLat[min(sortedLat.count - 1, Int(Double(sortedLat.count) * 0.95))]
    let maxLat = sortedLat.last ?? 0.0
    let wkDelta = u1.wakeups >= u0.wakeups ? (u1.wakeups - u0.wakeups) : 0

    let line = String(format: "STAGE=%@ interval=%dms iters=%d cpu_1core=%.4f%% cpu_total=%.4f%% footprint_end=%.2fMB footprint_max=%.2fMB rss=%.2fMB lat_med=%.1fus lat_p95=%.1fus lat_max=%.1fus wakeups=%llu",
                 name, intervalMs, iterations, cpuPctOneCore, cpuPctTotal, u1.footprintMB, maxFootprint, u1.rssMB, medLat, p95Lat, maxLat, wkDelta)
    print(line)
    fflush(stdout)
}

// Sustained tests per interval & separated component stages (10s for 1Hz components, 5s for multi-interval sweep)
runStage(name: "baseline_idle", intervalMs: 1000, durationMs: 5000) {}
runStage(name: "mach_cpu_vm", intervalMs: 1000, durationMs: 10000) { sampleMachCPUAndVM() }
runStage(name: "proc_json", intervalMs: 1000, durationMs: 10000) { sampleProcessAndJSON() }
runStage(name: "ioreport_delta", intervalMs: 1000, durationMs: 10000) { sampleIOReport() }
for iv in [250, 500, 1000, 2000, 5000] {
    runStage(name: "combined_\(iv)ms", intervalMs: iv, durationMs: iv == 5000 ? 10000 : 5000) {
        sampleMachCPUAndVM()
        sampleProcessAndJSON()
        sampleIOReport()
    }
}
