import Foundation
import UIKit

/// 启动/崩溃日志：写到 App 自己的 Documents/diag.log，装成正常 App 后可在「文件」App 里看到
enum Diag {
    static let fileName = "diag.log"

    static var url: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return dir.appendingPathComponent(fileName)
    }

    private static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f.string(from: Date())
    }

    static func mark(_ text: String) {
        let line = stamp() + " " + text + "\n"
        guard let data = line.data(using: .utf8) else { return }
        let path = url.path
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: data)
            return
        }
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        }
    }

    static func dump(_ title: String) {
        mark("---- " + title + " ----")
        for line in Thread.callStackSymbols.prefix(40) {
            mark("  " + line)
        }
    }

    static func install() {
        mark("== launch " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") + " ==")

        NSSetUncaughtExceptionHandler { exception in
            Diag.mark("NSException " + exception.name.rawValue + " : " + (exception.reason ?? ""))
            Diag.dump("exception stack")
        }

        signal(SIGABRT, diagSignalHandler)
        signal(SIGSEGV, diagSignalHandler)
        signal(SIGILL, diagSignalHandler)
        signal(SIGTRAP, diagSignalHandler)
        signal(SIGBUS, diagSignalHandler)
        signal(SIGFPE, diagSignalHandler)
    }
}

private func diagSignalHandler(_ sig: Int32) {
    Diag.mark("SIGNAL " + String(sig))
    Diag.dump("signal stack")
    exit(sig)
}
