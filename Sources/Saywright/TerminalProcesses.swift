import Darwin
import SaywrightCore

/// What runs in the terminals of an app. Takes about a millisecond.
func terminalProcesses(of app: pid_t) -> [TerminalProcess] {
    var name = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
    var size = 0
    guard sysctl(&name, 3, nil, &size, nil, 0) == 0 else { return [] }
    // Some more, for those that start meanwhile.
    var all = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 32)
    size = all.count * MemoryLayout<kinfo_proc>.stride
    guard sysctl(&name, 3, &all, &size, nil, 0) == 0 else { return [] }
    all.removeLast(all.count - size / MemoryLayout<kinfo_proc>.stride)

    let none: dev_t = -1
    let terminals = Set(all.filter { $0.kp_eproc.e_ppid == app }.map(\.kp_eproc.e_tdev)).subtracting([none])
    return all.filter { terminals.contains($0.kp_eproc.e_tdev) }.map { process in
        TerminalProcess(terminal: process.kp_eproc.e_tdev,
                        name: withUnsafeBytes(of: process.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) },
                        folder: workingDirectory(of: process.kp_proc.p_pid),
                        isForeground: process.kp_eproc.e_pgid == process.kp_eproc.e_tpgid)
    }
}

private func workingDirectory(of process: pid_t) -> String? {
    var info = proc_vnodepathinfo()
    let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
    guard proc_pidinfo(process, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
    return withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

/// Without symbolic links, which is how the system reports working directories.
func realPath(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
}
