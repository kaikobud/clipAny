import Darwin
import Foundation

/// This process's CPU time and memory footprint, read from the kernel (NFR-03, NFR-04).
enum ProcessMetrics {
    /// CPU time (user + system) used so far, in seconds, two ways:
    /// - `rusage`: `getrusage(RUSAGE_SELF)`, every thread that ever ran;
    /// - `task`: `task_info(TASK_THREAD_TIMES_INFO)` for the live threads plus
    ///   `MACH_TASK_BASIC_INFO`'s total for threads that already ended.
    struct CPUTime {
        let rusage: Double
        let task: Double
    }

    static func cpuTime() -> CPUTime? {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return nil }
        let fromRusage = seconds(usage.ru_utime) + seconds(usage.ru_stime)

        var live = task_thread_times_info_data_t()
        var liveCount = mach_msg_type_number_t(MemoryLayout<task_thread_times_info_data_t>.size / MemoryLayout<natural_t>.size)
        let liveResult = withUnsafeMutablePointer(to: &live) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(liveCount)) {
                task_info(mach_task_self_, task_flavor_t(TASK_THREAD_TIMES_INFO), $0, &liveCount)
            }
        }
        var basic = mach_task_basic_info_data_t()
        var basicCount = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info_data_t>.size / MemoryLayout<natural_t>.size)
        let basicResult = withUnsafeMutablePointer(to: &basic) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(basicCount)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &basicCount)
            }
        }
        guard liveResult == KERN_SUCCESS, basicResult == KERN_SUCCESS else { return nil }
        let fromTask = seconds(live.user_time) + seconds(live.system_time) + seconds(basic.user_time) + seconds(basic.system_time)
        return CPUTime(rusage: fromRusage, task: fromTask)
    }

    /// `task_vm_info.phys_footprint` in bytes: the figure `footprint` and Xcode's
    /// memory gauge report (dirty and compressed memory this process is charged for).
    static func physicalFootprint() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : nil
    }

    static func megabytes(_ bytes: UInt64) -> Double {
        Double(bytes) / 1_048_576
    }

    private static func seconds(_ value: timeval) -> Double {
        Double(value.tv_sec) + Double(value.tv_usec) / 1_000_000
    }

    private static func seconds(_ value: time_value_t) -> Double {
        Double(value.seconds) + Double(value.microseconds) / 1_000_000
    }
}
