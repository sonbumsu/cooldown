import Darwin
import Foundation

/// 한 순간의 프로세스 상태. 두 번 재서 차이로 CPU 사용률을 구한다.
struct ProcessSnapshot {
    /// 지금까지 쓴 CPU 시간 (사용자 + 시스템, 나노초)
    let cpuNanoseconds: UInt64
    /// 활성 상태 보기의 "메모리"와 같은 값 (바이트)
    let footprint: UInt64
    /// 잰 시각 (부팅 후 나노초)
    let uptime: UInt64
}

enum ProcessReader {
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    /// 같은 사용자의 프로세스라 권한 없이 읽을 수 있다. 프로세스가 없으면 nil.
    static func snapshot(pid: pid_t) -> ProcessSnapshot? {
        var task = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, size) == size else { return nil }

        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }

        let ticks = task.pti_total_user + task.pti_total_system
        return ProcessSnapshot(
            cpuNanoseconds: CPUMath.nanoseconds(ticks: ticks, numer: timebase.numer, denom: timebase.denom),
            footprint: result == 0 ? usage.ri_phys_footprint : task.pti_resident_size,
            uptime: DispatchTime.now().uptimeNanoseconds
        )
    }
}
