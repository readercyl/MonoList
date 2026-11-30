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

        // 新增默认桌面居中
        let item = store1.addItem(style: .plainText, in: screen, initialText: "少即是多")
        let expectedCenterX = screen.midX - CGFloat(item.frame.width) / 2
        let expectedCenterY = screen.midY - CGFloat(item.frame.height) / 2
        expect(abs(CGFloat(item.frame.x) - expectedCenterX) < 1, "新增卡片水平应默认居中")
        expect(abs(CGFloat(item.frame.y) - expectedCenterY) < 1, "新增卡片垂直应默认居中")

        // 样式命名与字号档位校验
        expect(DesktopMottoStyle.allCases.map(\.title) == ["磨砂", "纯白", "透明"], "三档样式命名应为磨砂、纯白、透明")
        expect(DesktopMottoPositionPreset.allCases.map(\.shortTitle) == ["顶部居中", "居中", "右上"], "三档位置命名应为顶部居中、居中、右上")
        expect(DesktopMottoTextSize.small.pointSize == 24, "小字号应为 24pt")
        expect(DesktopMottoTextSize.medium.pointSize == 34, "中字号应为 34pt")
        expect(DesktopMottoTextSize.large.pointSize == 48, "大字号应为 48pt")
        expect(DesktopMottoTextSize.extraLarge.pointSize == 64, "特大字号应为 64pt")

        // 固定预设位置校验
        store1.moveItem(id: item.id, to: .topCenter, in: screen)
        let topCenter = store1.items[0].frame
        expect(abs(topCenter.x - (720 - topCenter.width / 2)) < 1, "顶部居中 X 应水平居中")
        expect(abs(topCenter.y + topCenter.height - (900 - 44)) < 1, "顶部居中顶边应贴上安全边距")

        store1.moveItem(id: item.id, to: .topRight, in: screen)
        let topRight = store1.items[0].frame
        expect(abs(topRight.x + topRight.width - (1440 - 44)) < 1, "右上预设右边应贴右安全边距")
        expect(abs(topRight.y + topRight.height - (900 - 44)) < 1, "右上预设顶边应贴上安全边距")

        // 覆盖全部预设位置均处于屏内
        for preset in DesktopMottoPositionPreset.allCases {
            let f = preset.frame(width: 420, height: 124, in: screen)
            expect(f.x >= 12 && f.x + f.width <= 1440 - 12 + 0.01, "预设 \(preset.rawValue) 水平应在屏内")
            expect(f.y >= 12 && f.y + f.height <= 900 - 12 + 0.01, "预设 \(preset.rawValue) 垂直应在屏内")
        }

        // 单条文本更新与持久化
        store1.mutateItem(id: item.id) { copy in
            copy.text = "保持克制"
            copy.style = .whiteCard
            copy.textSize = .extraLarge
        }
        store1.updatePreferences { $0.lockOverlays = true }

        let store2 = DesktopMottoStore(fileURL: primaryURL, backupFileURL: backupURL)
        expect(store2.loadOutcome == .loadedPrimary, "正常重载应读取主文件")
        expect(store2.items.first?.displayText == "保持克制", "重载后单条内容应保留")
        expect(store2.items.first?.style == .whiteCard, "重载后白底黑字形态应保留")
        expect(store2.items.first?.textSize == .extraLarge, "重载后特大字号应保留")
        expect(store2.preferences.lockOverlays == true, "锁定偏好应持久化")

        // 主文件损坏时从备份恢复
        try! "{ corrupt".data(using: .utf8)!.write(to: primaryURL, options: .atomic)
        let store3 = DesktopMottoStore(fileURL: primaryURL, backupFileURL: backupURL)
        expect(store3.loadOutcome == .recoveredFromBackup, "主文件损坏应自动从备份恢复")
        expect(store3.items.count == 1, "备份恢复后数据不丢失")

        // 兼容旧版 phrases JSON 读取
        let legacyURL = tempDir.appendingPathComponent("legacy.json")
        let legacyJSON = """
        {
          "schemaVersion": 1,
          "items": [
            {
              "id": "\(UUID().uuidString)",
              "phrases": ["  ", "旧版第一条", "旧版第二条"],
              "isVisible": true,
              "style": "card",
              "textSize": "large",
              "alignment": "center",
              "frame": { "x": 100, "y": 100, "width": 300, "height": 100 }
            }
          ],
          "preferences": { "isEnabled": true, "lockOverlays": false, "showOnAllSpaces": true }
        }
        """
        try! legacyJSON.data(using: .utf8)!.write(to: legacyURL, options: .atomic)
        let legacyStore = DesktopMottoStore(fileURL: legacyURL)
        expect(legacyStore.items.first?.displayText == "旧版第一条", "旧版 phrases 数据应无缝迁移取首条非空内容")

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
