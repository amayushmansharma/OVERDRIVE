import AppKit
import Foundation
import OverdriveCore
import OverdriveNativeBridge

public protocol UniversalDiscoveryEnvironmentSource: Sendable {
    func runningProcesses() -> [RunningProcessRecord]
    func installedApplicationPath(bundleIdentifier: String) -> String?
    func shallowAppBundles(in directory: String) -> [String]
    func fileExists(_ path: String) -> Bool
    func directoryExists(_ path: String) -> Bool
    func readSmallUTF8File(_ path: String, maxBytes: Int) -> String?
    func shallowDirectoryNames(in directory: String) -> [String]
    func readBundleInfo(_ appPath: String) -> (bundleId: String?, displayName: String?, executablePath: String?, isMAS: Bool)
    func bundleCategoryType(_ appPath: String) -> String?
}

public extension UniversalDiscoveryEnvironmentSource {
    func bundleCategoryType(_ appPath: String) -> String? { nil }
}

/// Bounded read-only macOS discovery source. Never performs full-disk recursive traversal and never requires Full Disk Access.
public struct MacOSUniversalDiscoverySource: UniversalDiscoveryEnvironmentSource {
    private let homeDirectory: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory
    }

    public func runningProcesses() -> [RunningProcessRecord] {
        var byPid: [Int32: RunningProcessRecord] = [:]

        // 1. High-metadata NSWorkspace running GUI apps
        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            let exePath = readProcessPath(pid) ?? app.executableURL?.path
            let bsd = readBSDInfo(pid)
            byPid[pid] = RunningProcessRecord(
                pid: pid,
                ppid: bsd?.ppid,
                startTimeSec: bsd?.startSec,
                startTimeUsec: bsd?.startUsec,
                bundleIdentifier: app.bundleIdentifier,
                bundleURLPath: app.bundleURL?.path,
                executablePath: exePath,
                localizedName: app.localizedName,
                isActive: app.isActive
            )
        }

        // 2. Bounded libproc PID listing so Wine/Steam/headless runtime helpers also resolve cleanly
        var pids = [Int32](repeating: 0, count: 4096)
        var count: Int32 = 0
        let listRC = pids.withUnsafeMutableBufferPointer { buf in
            od_list_all_pids(buf.baseAddress, Int32(buf.count), &count)
        }
        if listRC == 0 && count > 0 {
            let limit = min(Int(count), pids.count)
            for idx in 0..<limit {
                let pid = pids[idx]
                if pid <= 0 || byPid[pid] != nil { continue }
                guard let exePath = readProcessPath(pid) else { continue }
                let bsd = readBSDInfo(pid)
                let exeName = URL(fileURLWithPath: exePath).lastPathComponent
                byPid[pid] = RunningProcessRecord(
                    pid: pid,
                    ppid: bsd?.ppid,
                    startTimeSec: bsd?.startSec,
                    startTimeUsec: bsd?.startUsec,
                    bundleIdentifier: nil,
                    bundleURLPath: nil,
                    executablePath: exePath,
                    localizedName: exeName,
                    isActive: false
                )
            }
        }

        return Array(byPid.values).sorted { $0.pid < $1.pid }
    }

    public func installedApplicationPath(bundleIdentifier: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)?.path
    }

    public func shallowAppBundles(in directory: String) -> [String] {
        guard directoryExists(directory) else { return [] }
        let items = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        return items
            .filter { $0.hasSuffix(".app") && !$0.hasPrefix(".") }
            .sorted()
            .map { URL(fileURLWithPath: directory).appendingPathComponent($0, isDirectory: true).path }
    }

    public func fileExists(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && !isDir.boolValue
    }

    public func directoryExists(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    public func readSmallUTF8File(_ path: String, maxBytes: Int = 512 * 1024) -> String? {
        var st = stat()
        guard lstat(path, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG,
              st.st_size >= 0 && st.st_size <= Int64(maxBytes) else {
            return nil
        }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: [.mappedIfSafe]),
              data.count <= maxBytes else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public func shallowDirectoryNames(in directory: String) -> [String] {
        guard directoryExists(directory) else { return [] }
        let items = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        return items.filter { !$0.hasPrefix(".") }.sorted().filter {
            directoryExists(URL(fileURLWithPath: directory).appendingPathComponent($0, isDirectory: true).path)
        }
    }

    public func readBundleInfo(_ appPath: String) -> (bundleId: String?, displayName: String?, executablePath: String?, isMAS: Bool) {
        let bundle = Bundle(path: appPath)
        let info = bundle?.infoDictionary
        let display = (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent
        let receiptPath = URL(fileURLWithPath: appPath).appendingPathComponent("Contents/_MASReceipt/receipt").path
        let isMAS = fileExists(receiptPath)
        return (bundle?.bundleIdentifier, display, bundle?.executablePath, isMAS)
    }

    public func bundleCategoryType(_ appPath: String) -> String? {
        Bundle(path: appPath)?.infoDictionary?["LSApplicationCategoryType"] as? String
    }

    private func readProcessPath(_ pid: Int32) -> String? {
        var pathBuf = [UInt8](repeating: 0, count: Int(MAXPATHLEN))
        let ok = pathBuf.withUnsafeMutableBufferPointer { ptr in
            ptr.baseAddress!.withMemoryRebound(to: CChar.self, capacity: ptr.count) { cPtr in
                od_read_process_path(pid, cPtr, ptr.count) == 0
            }
        }
        guard ok else { return nil }
        let len = pathBuf.firstIndex(of: 0) ?? pathBuf.count
        return String(decoding: pathBuf[..<len], as: UTF8.self)
    }

    private func readBSDInfo(_ pid: Int32) -> (ppid: Int32, startSec: UInt64, startUsec: UInt64)? {
        var ppid: Int32 = 0
        var sec: UInt64 = 0
        var usec: UInt64 = 0
        var err: Int32 = 0
        guard od_read_process_bsdinfo(pid, &ppid, &sec, &usec, &err) == 0 else { return nil }
        return (ppid, sec, usec)
    }
}
