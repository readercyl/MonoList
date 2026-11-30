import CoreGraphics
import Foundation

@main
enum DesktopMottoSmoke {
    private static var failures: [String] = []
    private static var passed = 0

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passed += 1
        } else {
            failures.append(message)
            fputs("FAIL: \(message)\n", stderr)
        }
    }

    @MainActor
    static func main() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MonoListMottoSmoke-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let primaryURL = tempDir.appendingPathComponent("desktop-mottos.json")
        let backupURL = tempDir.appendingPathComponent("desktop-mottos.backup.json")
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

        let store1 = DesktopMottoStore(fileURL: primaryURL, backupFileURL: backupURL)
        expect(store1.loadOutcome == .initializedEmpty, "首次无文件应安静初始化为空")
        expect(store1.items.isEmpty, "首次不应擅自在用户桌面创建示例挂件")
        expect(store1.preferences.lockOverlays == false, "默认应为未锁定直操态")

        let item = store1.addItem(style: .plainText, in: screen, initialPhrase: "少即是多")
        store1.mutateItem(id: item.id) { copy in
            copy.phrases = ["少即是多", "专注当下", "保持克制"]
            copy.rotationMode = .sequential
            copy.rotationInterval = .fifteenMinutes
            copy.lastRotatedAt = Date(timeIntervalSince1970: 1_700_000_000)
        }
        store1.updatePreferences { $0.lockOverlays = true }

        let store2 = DesktopMottoStore(fileURL: primaryURL, backupFileURL: backupURL)
        expect(store2.loadOutcome == .loadedPrimary, "正常重载应读取主文件")
        expect(store2.items.count == 1, "重载后应保留提词项")
        expect(store2.preferences.lockOverlays == true, "锁定偏好应持久化")

        let rotated = store2.tickRotations(now: Date(timeIntervalSince1970: 1_700_000_901))
        expect(rotated, "到达轮播间隔应推进下一句")
        expect(store2.items.first?.activePhrase == "专注当下", "顺序轮播应切到第二句")

        // 随机轮播避免原地重复
        store2.mutateItem(id: item.id) { $0.rotationMode = .random }
        store2.advancePhrase(id: item.id, now: Date(timeIntervalSince1970: 1_700_002_000)) { _ in 1 }
        expect(store2.items.first?.activePhrase != "专注当下", "随机轮播命中当前句时应避开原地重复")

        // 坐标钳制
        let clamped = DesktopMottoFrame(x: -400, y: 2000, width: 30, height: 20).clamped(to: screen)
        expect(clamped.width == DesktopMottoFrame.minWidth, "极小宽度应钳制到最小值")
        expect(clamped.x >= 12 && clamped.y + clamped.height <= 900 - 12 + 0.01, "越界坐标应钳制回屏内")

        // 主文件损坏时从备份恢复
        try! "{ corrupt".data(using: .utf8)!.write(to: primaryURL, options: .atomic)
        let store3 = DesktopMottoStore(fileURL: primaryURL, backupFileURL: backupURL)
        expect(store3.loadOutcome == .recoveredFromBackup, "主文件损坏应自动从备份恢复")
        expect(store3.items.count == 1, "备份恢复后数据不丢失")

        store3.deleteItem(id: item.id)
        expect(store3.items.isEmpty, "删除提词后列表应清空")

        if failures.isEmpty {
            print("Desktop motto smoke passed (\(passed) assertions).")
            exit(0)
        } else {
            fputs("Desktop motto smoke failed: \(failures.count)\n", stderr)
            exit(1)
        }
    }
}
