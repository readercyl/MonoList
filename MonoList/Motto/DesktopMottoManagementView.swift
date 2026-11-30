import AppKit
import SwiftUI

private enum MottoPanelStyle {
    static let pagePadding: CGFloat = 16
    static let cardSpacing: CGFloat = 10
    static let cardPadding: CGFloat = 14
    static let cardCornerRadius: CGFloat = 11
    static let cardOpacity = 0.035
    static let headingSize: CGFloat = 12
    static let headingIconSpacing: CGFloat = 5
    static let headingContentSpacing: CGFloat = 10
    static let rowHeight: CGFloat = 28
    static let rowLabelSize: CGFloat = 14
    static let controlHeight: CGFloat = 26
}

struct DesktopMottoManagementView: View {
    @ObservedObject var store: DesktopMottoStore
    let onAddItem: (DesktopMottoStyle) -> Void
    let onCenterItem: (UUID) -> Void
    let onBack: () -> Void

    @State private var draftPhrases: [UUID: String] = [:]

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.45)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: MottoPanelStyle.cardSpacing) {
                    controlSection
                    itemsSection
                }
                .padding(MottoPanelStyle.pagePadding)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.always, axes: .vertical)
        }
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                    Text("返回")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 6)
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            Text("桌面提词")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)

            Spacer()

            Menu {
                Button {
                    onAddItem(.plainText)
                } label: {
                    Label("新增纯文字", systemImage: "textformat")
                }
                Button {
                    onAddItem(.card)
                } label: {
                    Label("新增毛玻璃卡片", systemImage: "rectangle.roundedtop")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15))
                    .foregroundStyle(.primary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help("新增桌面提词")
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
    }

    private var controlSection: some View {
        MottoSectionCard(title: "桌面显示", systemImage: "rectangle.on.rectangle") {
            VStack(spacing: 8) {
                mottoRow(label: "在桌面显示提词") {
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { store.preferences.isEnabled },
                            set: { value in
                                store.updatePreferences { $0.isEnabled = value }
                            }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(MottoSwitchStyle())
                }

                mottoRow(label: "锁定位置（点击穿透）") {
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { store.preferences.lockOverlays },
                            set: { value in
                                store.updatePreferences { $0.lockOverlays = value }
                            }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(MottoSwitchStyle())
                }

                mottoRow(label: "在所有桌面空间显示") {
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { store.preferences.showOnAllSpaces },
                            set: { value in
                                store.updatePreferences { $0.showOnAllSpaces = value }
                            }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(MottoSwitchStyle())
                }

                if !store.items.isEmpty {
                    mottoRow(label: "集中排版") {
                        Button(store.isEditingLayout ? "完成调整" : "调整桌面位置") {
                            if !store.preferences.isEnabled && !store.isEditingLayout {
                                store.updatePreferences { $0.isEnabled = true }
                            }
                            store.isEditingLayout.toggle()
                        }
                        .buttonStyle(MottoQuietButtonStyle(highlighted: store.isEditingLayout))
                    }
                }
            }
        }
    }

    private var itemsSection: some View {
        MottoSectionCard(title: "提词卡片", systemImage: "quote.opening") {
            if store.items.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("在桌面壁纸层放一句话或几个关键词，随时提醒自己。")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Button("新增纯文字") {
                            onAddItem(.plainText)
                        }
                        .buttonStyle(MottoQuietButtonStyle())

                        Button("新增卡片") {
                            onAddItem(.card)
                        }
                        .buttonStyle(MottoQuietButtonStyle())
                    }
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(store.items) { item in
                        itemRowCard(for: item)
                    }
                }
            }
        }
    }

    private func itemRowCard(for item: DesktopMottoItem) -> some View {
        let isExpanded = store.selectedItemID == item.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.selectedItemID = isExpanded ? nil : item.id
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 12)

                        Text(item.summaryText)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(item.isVisible ? .primary : .secondary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        Text(item.style.title)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    store.mutateItem(id: item.id) { $0.isVisible.toggle() }
                } label: {
                    Image(systemName: item.isVisible ? "eye" : "eye.slash")
                        .font(.system(size: 12))
                        .foregroundStyle(item.isVisible ? .secondary : .tertiary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.isVisible ? "隐藏此提词" : "显示此提词")
            }

            if isExpanded {
                Divider().opacity(0.5)
                itemEditor(for: item)
            }
        }
        .padding(10)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }

    private func itemEditor(for item: DesktopMottoItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(item.phrases.enumerated()), id: \.offset) { index, _ in
                    HStack(spacing: 6) {
                        Button {
                            store.mutateItem(id: item.id) { copy in
                                copy.currentIndex = index
                                copy.lastRotatedAt = Date()
                            }
                        } label: {
                            Image(systemName: isDisplayedIndex(index, in: item) ? "largecircle.fill.circle" : "circle")
                                .font(.system(size: 12))
                                .foregroundStyle(isDisplayedIndex(index, in: item) ? Color.primary : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help("展示这一条")

                        TextField(
                            "输入提醒词",
                            text: phraseBinding(for: item, index: index),
                            axis: .vertical
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .lineLimit(1...3)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                        )

                        if item.phrases.count > 1 {
                            Button {
                                store.mutateItem(id: item.id) { copy in
                                    copy.phrases.remove(at: index)
                                    copy.normalizeIndex()
                                }
                            } label: {
                                Image(systemName: "minus.circle")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 22, height: 22)
                            }
                            .buttonStyle(.plain)
                            .help("删除此句")
                        }
                    }
                }

                HStack(spacing: 6) {
                    TextField(
                        "新增一条轮播词句，按回车添加",
                        text: draftBinding(for: item.id)
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
                    .onSubmit {
                        appendDraft(for: item.id)
                    }

                    Button("添加") {
                        appendDraft(for: item.id)
                    }
                    .buttonStyle(MottoQuietButtonStyle())
                    .disabled((draftPhrases[item.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Divider().opacity(0.45)

            compactRow(label: "形态") {
                segmentedChoices(
                    DesktopMottoStyle.allCases,
                    selected: item.style,
                    title: \.title
                ) { next in
                    store.mutateItem(id: item.id) { $0.style = next }
                }
            }

            compactRow(label: "字号") {
                segmentedChoices(
                    DesktopMottoTextSize.allCases,
                    selected: item.textSize,
                    title: \.title
                ) { next in
                    store.mutateItem(id: item.id) { $0.textSize = next }
                }
            }

            compactRow(label: "对齐") {
                segmentedChoices(
                    DesktopMottoAlignment.allCases,
                    selected: item.alignment,
                    title: \.title
                ) { next in
                    store.mutateItem(id: item.id) { $0.alignment = next }
                }
            }

            compactRow(label: "轮播") {
                segmentedChoices(
                    DesktopMottoRotationMode.allCases,
                    selected: item.rotationMode,
                    title: \.title
                ) { next in
                    store.mutateItem(id: item.id) { $0.rotationMode = next }
                }
            }

            if item.rotationMode != .off {
                compactRow(label: "间隔") {
                    Picker(
                        "",
                        selection: Binding(
                            get: { item.rotationInterval },
                            set: { value in
                                store.mutateItem(id: item.id) { $0.rotationInterval = value }
                            }
                        )
                    ) {
                        ForEach(DesktopMottoRotationInterval.allCases) { interval in
                            Text(interval.title).tag(interval)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 112)
                }
            }

            HStack(spacing: 8) {
                if item.nonEmptyPhrases.count > 1 {
                    Button("下一句") {
                        store.advancePhrase(id: item.id)
                    }
                    .buttonStyle(MottoQuietButtonStyle())
                }

                Button("居中到桌面") {
                    onCenterItem(item.id)
                }
                .buttonStyle(MottoQuietButtonStyle())

                Spacer()

                Button("删除") {
                    store.deleteItem(id: item.id)
                }
                .buttonStyle(MottoQuietButtonStyle(destructive: true))
            }
            .padding(.top, 2)
        }
    }

    private func segmentedChoices<T: Identifiable & Equatable>(
        _ all: [T],
        selected: T,
        title: KeyPath<T, String>,
        onSelect: @escaping (T) -> Void
    ) -> some View {
        HStack(spacing: 4) {
            ForEach(all) { option in
                let active = option == selected
                Button {
                    onSelect(option)
                } label: {
                    Text(option[keyPath: title])
                        .font(.system(size: 12, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? .primary : .secondary)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(
                            active ? Color.primary.opacity(0.08) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 5)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 7))
    }

    private func mottoRow<Content: View>(
        label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: MottoPanelStyle.rowLabelSize, weight: .medium))
                .foregroundStyle(.primary)
            Spacer()
            content()
        }
        .frame(minHeight: MottoPanelStyle.rowHeight)
    }

    private func compactRow<Content: View>(
        label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer()
            content()
        }
        .frame(minHeight: 26)
    }

    private func isDisplayedIndex(_ rawIndex: Int, in item: DesktopMottoItem) -> Bool {
        guard rawIndex < item.phrases.count else { return false }
        let trimmed = item.phrases[rawIndex].trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed == item.activePhrase
    }

    private func phraseBinding(for item: DesktopMottoItem, index: Int) -> Binding<String> {
        Binding(
            get: {
                guard index < item.phrases.count else { return "" }
                return item.phrases[index]
            },
            set: { value in
                store.mutateItem(id: item.id) { copy in
                    guard index < copy.phrases.count else { return }
                    copy.phrases[index] = value
                }
            }
        )
    }

    private func draftBinding(for id: UUID) -> Binding<String> {
        Binding(
            get: { draftPhrases[id] ?? "" },
            set: { draftPhrases[id] = $0 }
        )
    }

    private func appendDraft(for id: UUID) {
        let trimmed = (draftPhrases[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.mutateItem(id: id) { copy in
            copy.phrases.append(trimmed)
            if copy.phrases.count == 2 && copy.rotationMode == .off {
                copy.rotationMode = .sequential
            }
        }
        draftPhrases[id] = ""
    }
}

private struct MottoSectionCard<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: MottoPanelStyle.headingContentSpacing) {
            HStack(spacing: MottoPanelStyle.headingIconSpacing) {
                Image(systemName: systemImage)
                    .font(.system(size: MottoPanelStyle.headingSize, weight: .semibold))
                Text(title)
                    .font(.system(size: MottoPanelStyle.headingSize, weight: .semibold))
            }
            .foregroundStyle(.secondary)

            content()
        }
        .padding(MottoPanelStyle.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.primary.opacity(MottoPanelStyle.cardOpacity),
            in: RoundedRectangle(cornerRadius: MottoPanelStyle.cardCornerRadius)
        )
    }
}

private struct MottoQuietButtonStyle: ButtonStyle {
    var highlighted = false
    var destructive = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(destructive ? Color.red : (highlighted ? Color.white : Color.primary))
            .padding(.horizontal, 10)
            .frame(height: MottoPanelStyle.controlHeight)
            .background(
                highlighted
                    ? Color.accentColor
                    : (configuration.isPressed ? Color.black.opacity(0.05) : Color.white),
                in: RoundedRectangle(cornerRadius: 6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(
                        highlighted ? Color.clear : Color.primary.opacity(0.10),
                        lineWidth: 0.5
                    )
            )
    }
}

private struct MottoSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Capsule()
                .fill(
                    configuration.isOn
                        ? Color.accentColor
                        : Color.primary.opacity(0.16)
                )
                .frame(width: 40, height: 20)
                .overlay {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 16, height: 16)
                        .shadow(color: Color.black.opacity(0.18), radius: 1.5, x: 0, y: 1)
                        .offset(x: configuration.isOn ? 9 : -9)
                }
                .frame(height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.12), value: configuration.isOn)
    }
}
