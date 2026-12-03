import Darwin
import Foundation
import TinyEngine

/// Reads `ri_energy_nj` for every process the kernel lets us read. It is called only when the popover or window opens
/// or refreshes, never in the background (R9). A full read of about 640 processes took 1.5 ms in the 2026-11-01 probe.
enum ProcessEnergyReader {
    static func snapshot() -> EnergySnapshot {
        let uptime = ProcessInfo.processInfo.systemUptime
        let wall = Date().timeIntervalSince1970
        var readings: [ProcessIdentity: EnergyReading] = [:]
        var unreadable = 0
        for pid in allPIDs() {
            guard let reading = read(pid) else { unreadable += 1; continue }
            readings[reading.identity] = reading.reading
        }
        return EnergySnapshot(uptime: uptime, wall: wall, readings: readings, unreadable: unreadable)
    }

    /// `proc_listallpids` counts processes, not bytes, in what it returns; the buffer size it takes is in bytes.
    static func allPIDs() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        // Room for processes that start between the two calls.
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard filled > 0 else { return [] }
        return pids.prefix(Int(filled)).filter { $0 > 0 }
    }

    /// `nil` when the kernel refuses either read. The identity uses the start time core uses (Unix seconds from
    /// `proc_bsdinfo`), so a row from core's process list joins by `ProcessIdentity`.
    private static func read(_ pid: pid_t) -> (identity: ProcessIdentity, reading: EnergyReading)? {
        var usage = rusage_info_v6()
        let status = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
        }
        guard status == 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return (ProcessIdentity(pid: UInt32(pid), startTime: info.pbi_start_tvsec),
                EnergyReading(startAbstime: usage.ri_proc_start_abstime, nanojoules: usage.ri_energy_nj))
    }
}
