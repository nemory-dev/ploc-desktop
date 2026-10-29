import Darwin

/// A PID can be reused; the kernel's process start time identifies the recorded instance.
public struct ProcessIdentity: Codable, Equatable, Sendable {
    public let startSeconds: UInt64
    public let startMicroseconds: UInt64

    public static func capture(_ pid: Int32) -> ProcessIdentity? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = MemoryLayout<proc_bsdinfo>.size
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(size)) == size,
              info.pbi_pid == UInt32(pid), info.pbi_start_tvsec > 0, info.pbi_start_tvusec < 1_000_000 else { return nil }
        return ProcessIdentity(startSeconds: info.pbi_start_tvsec, startMicroseconds: info.pbi_start_tvusec)
    }

    enum Observation { case absent, present(ProcessIdentity), unverified }

    static func observe(_ pid: Int32,
                        check: (Int32) -> Int32? = { kill($0, 0) == 0 ? nil : errno },
                        identify: (Int32) -> ProcessIdentity? = { capture($0) }) -> Observation {
        // Never interpret corrupt records as a request to probe a process group.
        guard pid > 0 else { return .unverified }
        if let error = check(pid) { return error == ESRCH ? .absent : .unverified }
        guard let identity = identify(pid) else { return .unverified }
        return .present(identity)
    }

    static func blocksExecution(expected: ProcessIdentity?, observation: Observation) -> Bool {
        switch observation {
        case .absent: return false
        case .unverified: return true
        case .present(let current):
            guard let expected, expected.startSeconds > 0, expected.startMicroseconds < 1_000_000 else { return true }
            return expected == current
        }
    }
}
