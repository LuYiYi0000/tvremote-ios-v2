import Foundation
import UIKit

/// 运行日志：自动按日期分文件，存 Documents/日志/日志-2026-12-31.log
/// 每次启动会把上一次的日志复制一份到 Documents/导出日志/导出-日期-时间.log，
/// 上次没正常退出（崩溃）会额外存一份 崩溃-日期-时间.log。
/// 装成普通 App 后，可在「文件」App → 我的 iPhone → 电视遥控器 里直接看到这些文件夹。
enum Diag {
    static let logFolderName = "日志"
    static let exportFolderName = "导出日志"
    static let flagName = "运行中.flag"

    private static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
    }

    static var logFolder: URL { documents.appendingPathComponent(logFolderName, isDirectory: true) }
    static var exportFolder: URL { documents.appendingPathComponent(exportFolderName, isDirectory: true) }

    static func dayStamp(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    static func timeStamp(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f.string(from: date)
    }

    static var todayURL: URL { logFolder.appendingPathComponent("日志-" + dayStamp() + ".log") }

    private static func hourMinute() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f.string(from: Date())
    }

    private static func ensureFolders() {
        let fm = FileManager.default
        for folder in [logFolder, exportFolder] {
            if !fm.fileExists(atPath: folder.path) {
                try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            }
        }
    }

    private static func write(_ text: String, to url: URL, append: Bool = true) {
        guard let data = text.data(using: .utf8) else { return }
        let fm = FileManager.default
        if append, fm.fileExists(atPath: url.path), let handle = FileHandle(forWritingAtPath: url.path) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
            return
        }
        try? data.write(to: url, options: .atomic)
    }

    static func mark(_ text: String) {
        ensureFolders()
        write(hourMinute() + " " + text + "\n", to: todayURL)
    }

    static func dump(_ title: String) {
        mark("---- " + title + " ----")
        for line in Thread.callStackSymbols.prefix(40) {
            mark("  " + line)
        }
    }

    /// 手动导出：立刻复制一份到 导出日志/导出-时间.log，返回相对路径
    @discardableResult
    static func exportNow(_ tag: String = "导出") -> String {
        ensureFolders()
        let fm = FileManager.default
        let name = tag + "-" + timeStamp() + ".log"
        let target = exportFolder.appendingPathComponent(name)
        var content = ""
        if let list = try? fm.contentsOfDirectory(at: logFolder, includingPropertiesForKeys: nil) {
            for file in list.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                if let text = try? String(contentsOf: file, encoding: .utf8) {
                    content += "===== " + file.lastPathComponent + " =====\n" + text + "\n"
                }
            }
        }
        if content.isEmpty { content = "（还没有日志）\n" }
        write(content, to: target, append: false)
        return exportFolderName + "/" + name
    }

    /// 启动时：判断上次是否崩溃、自动导出上一次的日志、清理 30 天前的老日志
    static func install() {
        ensureFolders()
        let fm = FileManager.default
        let flag = documents.appendingPathComponent(flagName)

        let crashed = fm.fileExists(atPath: flag.path)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

        mark("===== 启动 v" + version + (crashed ? "（上次未正常退出）" : "") + " =====")

        if crashed {
            exportNow("崩溃前")
        } else if fm.fileExists(atPath: todayURL.path) {
            exportNow("上次运行")
        }

        write("pid \(ProcessInfo.processInfo.processIdentifier) " + timeStamp(), to: flag, append: false)

        // 清理 30 天前的日志
        if let list = try? fm.contentsOfDirectory(at: logFolder, includingPropertiesForKeys: [.contentModificationDateKey]) {
            let limit = Date().addingTimeInterval(-30 * 24 * 3600)
            for file in list {
                if let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, date < limit {
                    try? fm.removeItem(at: file)
                }
            }
        }

        NSSetUncaughtExceptionHandler { exception in
            Diag.mark("NSException " + exception.name.rawValue + " : " + (exception.reason ?? ""))
            Diag.dump("exception stack")
            Diag.exportNow("崩溃")
        }

        signal(SIGABRT, diagSignalHandler)
        signal(SIGSEGV, diagSignalHandler)
        signal(SIGILL, diagSignalHandler)
        signal(SIGTRAP, diagSignalHandler)
        signal(SIGBUS, diagSignalHandler)
        signal(SIGFPE, diagSignalHandler)
    }

    /// 正常退出（进后台太久被系统回收也算）时删掉运行标记
    static func endSession() {
        mark("===== 正常退出 =====")
        try? FileManager.default.removeItem(at: documents.appendingPathComponent(flagName))
    }
}

private func diagSignalHandler(_ sig: Int32) {
    Diag.mark("SIGNAL " + String(sig))
    Diag.dump("signal stack")
    Diag.exportNow("崩溃")
    exit(sig)
}
