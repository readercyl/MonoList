import AppKit
import SwiftUI

struct DesktopMottoManagementView: View {
    @ObservedObject var store: DesktopMottoStore
    let onAddItem: (DesktopMottoStyle) -> Void
    let onMoveItem: (UUID, DesktopMottoPositionPreset) -> Void
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.45)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: SettingsStyle.cardSpacing) {
                    if let saveError = store.lastSaveError {
                        saveErrorBanner(message: saveError)
                    }
                    controlSection
                    itemsSection
                }
                .padding(SettingsStyle.pagePadding)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.always, axes: .vertical)
        }
        .background(Color.white)
        .environment(\.colorScheme, .light)
        .onDisappear {
            store.flushPendingSave()
        }
    }

    private func saveErrorBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if !store.isWritePaused {
                Button("重试") {
                    store.retrySave()
                }
                .buttonStyle(MottoQuietButtonStyle())
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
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

            Text("桌面短句")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)

            Spacer()

            Button {
                onAddItem(.card)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15))
                    .foregroundStyle(.primary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(store.isWritePaused)
            .help("新增桌面短句")
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
    }

    private var controlSection: some View {
        SettingsCard(title: "显示", systemImage: "rectangle.on.rectangle") {
            VStack(spacing: SettingsStyle.rowSpacing) {
                mottoRow(label: "启用桌面短句") {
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
                    .toggleStyle(SettingsSwitchStyle())
                }

                mottoRow(label: "锁定位置") {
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
                    .toggleStyle(SettingsSwitchStyle())
                }

                mottoRow(label: "在所有桌面显示") {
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
                    .toggleStyle(SettingsSwitchStyle())
                }

                if !store.items.isEmpty {
                    mottoRow(label: "桌面布局") {
                        Button(store.isEditingLayout ? "完成调整" : "调整位置") {
                            if !store.preferences.isEnabled && !store.isEditingLayout {
                                store.updatePreferences { $0.isEnabled = true }
                            }
                            if !store.isEditingLayout && !store.items.contains(where: \.isVisible),
                               let firstID = store.items.first?.id {
                                store.mutateItem(id: firstID) { $0.isVisible = true }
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
        SettingsCard(title: "短句", systemImage: "quote.opening") {
            if store.items.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("在桌面放一句话或几个词，随时提醒自己。")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button("新增短句") {
                        onAddItem(.card)
                    }
                    .buttonStyle(MottoQuietButtonStyle())
                    .disabled(store.isWritePaused)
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
                .help(item.isVisible ? "隐藏此短句" : "显示此短句")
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
            TextField(
                "输入一句话或几个词",
                text: textBinding(for: item),
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13.5))
            .lineLimit(1...4)
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
            )

            compactRow(label: "样式") {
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

            compactRow(label: "位置") {
                HStack(spacing: 4) {
                    ForEach(DesktopMottoPositionPreset.allCases) { preset in
                        Button {
                            onMoveItem(item.id, preset)
                        } label: {
                            Text(preset.shortTitle)
                                .font(.system(size: 12, weight: .regular))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 9)
                                .frame(height: 24)
                                .modifier(SettingValueBackground())
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack {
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
        HStack(spacing: SettingsStyle.rowControlSpacing) {
            Text(label)
                .font(.system(size: SettingsStyle.rowLabelSize, weight: .medium))
                .foregroundStyle(.primary)
            Spacer()
            content()
        }
        .frame(minHeight: SettingsStyle.rowHeight)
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
        .frame(minHeight: SettingsStyle.controlHeight)
    }

    private func textBinding(for item: DesktopMottoItem) -> Binding<String> {
        Binding(
            get: { item.text },
            set: { value in
                store.mutateItem(id: item.id, debounced: true) { $0.text = value }
            }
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
            .frame(height: SettingsStyle.controlHeight)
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
