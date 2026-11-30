import Foundation
import Darwin

// 1. Dynamic page size
var pageSize: vm_size_t = 0
host_page_size(mach_host_self(), &pageSize)
print("DYNAMIC_PAGE_SIZE=\(pageSize)")

// 2. System-wide CPU ticks
func readSystemCPU() -> (user: UInt64, sys: UInt64, idle: UInt64, nice: UInt64)? {
    var info = host_cpu_load_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics64(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
        }
    }
    guard kr == KERN_SUCCESS else { return nil }
    return (UInt64(info.cpu_ticks.0), UInt64(info.cpu_ticks.1), UInt64(info.cpu_ticks.2), UInt64(info.cpu_ticks.3))
}

// 3. Per-core CPU ticks via host_processor_info
func readPerCoreCPU() -> [(user: UInt64, sys: UInt64, idle: UInt64, nice: UInt64)]? {
    var numCPUs: natural_t = 0
    var cpuInfo: processor_info_array_t?
    var numCPUInfo: mach_msg_type_number_t = 0
    let kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPUs, &cpuInfo, &numCPUInfo)
    guard kr == KERN_SUCCESS, let info = cpuInfo else { return nil }
    defer {
        vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(numCPUInfo) * MemoryLayout<integer_t>.stride))
    }
    var cores: [(UInt64, UInt64, UInt64, UInt64)] = []
    for i in 0..<Int(numCPUs) {
        let base = i * Int(CPU_STATE_MAX)
        let u = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
        let s = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
        let id = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
        let n = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
        cores.append((u, s, id, n))
    }
    return cores
}

// 4. Memory snapshot
func readMemorySnapshot(pageSize: UInt64) {
    var vm = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
    let kr = withUnsafeMutablePointer(to: &vm) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
        }
    }
    if kr == KERN_SUCCESS {
        let toMB = { (pages: UInt64) -> Double in Double(pages * pageSize) / 1048576.0 }
        print(String(format: "VM_MB active=%.1f inactive=%.1f wired=%.1f compressed=%.1f purgeable=%.1f free=%.1f speculative=%.1f",
                     toMB(UInt64(vm.active_count)),
                     toMB(UInt64(vm.inactive_count)),
                     toMB(UInt64(vm.wire_count)),
                     toMB(UInt64(vm.compressor_page_count)),
                     toMB(UInt64(vm.purgeable_count)),
                     toMB(UInt64(vm.free_count)),
                     toMB(UInt64(vm.speculative_count))))
    }
}

// 5. Self rusage_info_v4 (phys_footprint + cpu time)
func readSelfUsage() -> (cpuNs: UInt64, footprintMB: Double, rssMB: Double) {
    var ru = rusage_info_v4()
    let res = withUnsafeMutablePointer(to: &ru) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
        }
    }
    var ti = proc_taskinfo()
    proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &ti, Int32(MemoryLayout<proc_taskinfo>.size))
    if res == 0 {
        return (ru.ri_user_time + ru.ri_system_time, Double(ru.ri_phys_footprint) / 1048576.0, Double(ti.pti_resident_size) / 1048576.0)
    }
    return (0, 0, 0)
}

// Execute CPU & Memory verification
let sys1 = readSystemCPU()!
let cores1 = readPerCoreCPU()!
usleep(500_000) // 500ms
let sys2 = readSystemCPU()!
let cores2 = readPerCoreCPU()!

let dSysUser = sys2.user &- sys1.user
let dSysSys = sys2.sys &- sys1.sys
let dSysIdle = sys2.idle &- sys1.idle
let dSysTotal = dSysUser + dSysSys + dSysIdle + (sys2.nice &- sys1.nice)
print(String(format: "SYS_CPU_PCT=%.2f%% (user=%.2f%% sys=%.2f%%)",
             Double(dSysUser + dSysSys) * 100.0 / Double(max(1, dSysTotal)),
             Double(dSysUser) * 100.0 / Double(max(1, dSysTotal)),
             Double(dSysSys) * 100.0 / Double(max(1, dSysTotal))))

print("PER_CORE_COUNT=\(cores2.count)")
for i in 0..<cores2.count {
    let du = cores2[i].user &- cores1[i].user
    let ds = cores2[i].sys &- cores1[i].sys
    let di = cores2[i].idle &- cores1[i].idle
    let dt = du + ds + di + (cores2[i].nice &- cores1[i].nice)
    let pct = Double(du + ds) * 100.0 / Double(max(1, dt))
    print(String(format: "  CORE_%02d=%.2f%%", i, pct))
}

readMemorySnapshot(pageSize: UInt64(pageSize))

// 6. Overhead benchmark across intervals (250ms, 500ms, 1000ms) for 2s each
for intervalMs in [250, 500, 1000] {
    let iterations = 2000 / intervalMs
    let startWall = DispatchTime.now().uptimeNanoseconds
    let startUse = readSelfUsage()
    var latenciesUs: [Double] = []
    for _ in 0..<iterations {
        let t0 = DispatchTime.now().uptimeNanoseconds
        _ = readSystemCPU()
        _ = readPerCoreCPU()
        var ti = proc_taskinfo()
        proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &ti, Int32(MemoryLayout<proc_taskinfo>.size))
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        _ = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        let t1 = DispatchTime.now().uptimeNanoseconds
        latenciesUs.append(Double(t1 - t0) / 1000.0)
        usleep(UInt32(intervalMs * 1000))
    }
    let endWall = DispatchTime.now().uptimeNanoseconds
    let endUse = readSelfUsage()
    let wallNs = Double(endWall - startWall)
    let cpuPct = Double(endUse.cpuNs - startUse.cpuNs) * 100.0 / wallNs
    let avgLat = latenciesUs.reduce(0, +) / Double(latenciesUs.count)
    print(String(format: "OVERHEAD interval=%dms samples=%d cpu=%.4f%% footprint=%.2fMB rss=%.2fMB avg_sample_latency=%.1fus",
                 intervalMs, iterations, cpuPct, endUse.footprintMB, endUse.rssMB, avgLat))
}
