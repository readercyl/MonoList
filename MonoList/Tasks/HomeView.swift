import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

enum HomeSection: String {
    case tasks
    case mottos
    case settings
}

@MainActor
final class HomePresentationState: ObservableObject {
    @Published var section: HomeSection = .tasks
}

struct HomeView: View {
    @ObservedObject var store: TaskStore
    @ObservedObject var presentation: HomePresentationState
    @ObservedObject var settings: AppSettings
    @ObservedObject var reminderScheduler: ReminderScheduler
    @ObservedObject var loginItemController: LoginItemController
    @ObservedObject var updater: AppUpdater
    let mottoStore: DesktopMottoStore?
    let onAddMotto: (DesktopMottoStyle) -> Void
    let onMoveMotto: (UUID, DesktopMottoPositionPreset) -> Void
    let onInstallUpdate: (AppUpdate) -> Void
    let onTestReminder: () -> Void
    let onWindowReady: () -> Void

    @StateObject private var draftState = TaskDraftState()
    @State private var currentDate = Date()
    @State private var showsCLICommands = false
    @StateObject private var expansionState = TaskExpansionState.shared
    private var collapsedTaskIDs: Set<UUID> {
        get { expansionState.collapsedTaskIDs }
        nonmutating set { expansionState.collapsedTaskIDs = newValue }
    }

    @State private var selectedTaskID: UUID?
    @State private var editingTaskID: UUID?
    @State private var draftFocused = false
    @State private var draftRequestID = UUID()
    @State private var errorMessage: String?
    private var showsOlderCompleted: Bool {
        get { expansionState.homeHistory }
        nonmutating set { expansionState.homeHistory = newValue }
    }
    @State private var showsScrollToTop = false
    @State private var clearAction: HomeClearAction?
    @State private var taskRowHeights: [UUID: CGFloat] = [:]
    @StateObject private var dropCoordinator = TaskDropCoordinator()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var todayCompletedRoots: [TaskItem] {
        store.completedDisplayTasks.filter {
            Calendar.current.isDate($0.completedAt ?? $0.updatedAt, inSameDayAs: currentDate)
        }
    }

    private var olderCompletedGroups: [HomeCompletedGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(
            grouping: store.completedDisplayTasks.filter {
                ($0.completedAt ?? $0.updatedAt) < calendar.startOfDay(for: currentDate)
            }
        ) { calendar.startOfDay(for: $0.completedAt ?? $0.updatedAt) }
        return grouped
            .map { HomeCompletedGroup(date: $0.key, tasks: $0.value) }
            .sorted { $0.date > $1.date }
    }

    private var hasOlderCompleted: Bool {
        !olderCompletedGroups.isEmpty
    }

    var body: some View {
        Group {
            if let loadError = store.loadError {
                DataRecoveryView(
                    message: loadError.localizedDescription,
                    onRetry: { store.retryLoad() },
                    onQuit: { NSApp.terminate(nil) }
                )
            } else if presentation.section == .settings {
                settingsContent
            } else if presentation.section == .mottos, let mottoStore {
                DesktopMottoManagementView(
                    store: mottoStore,
                    onAddItem: onAddMotto,
                    onMoveItem: onMoveMotto,
                    onBack: { presentation.section = .tasks }
                )
            } else {
                taskContent
            }
        }
        .alert(
            "操作失败",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("好") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .confirmationDialog(
            clearAction?.title ?? "",
            isPresented: Binding(
                get: { clearAction != nil },
                set: { if !$0 { clearAction = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(clearAction?.buttonTitle ?? "永久删除", role: .destructive) {
                performClear()
            }
            Button("取消", role: .cancel) { clearAction = nil }
        } message: {
            Text(clearAction?.message ?? "")
        }
        .onAppear {
            syncDraftVisibility()
            onWindowReady()
        }
        .onChange(of: store.tasks) { _, _ in
            if !draftState.isPresented {
                syncDraftVisibility()
            }
        }
        .onDisappear {
            commitDraft()
        }
        .onReceive(
            Timer.publish(every: 60, on: .main, in: .common).autoconnect()
        ) { date in
            currentDate = date
        }
    }

    private var taskContent: some View {
        VStack(spacing: 0) {
            toolbar
            Divider().opacity(0.45)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear
                            .frame(height: 1)
                            .id("home-scroll-top")
                        HomeScrollViewObserver { offset in
                            let shouldShow = offset > 160
                            guard shouldShow != showsScrollToTop else { return }
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                                showsScrollToTop = shouldShow
                            }
                        }
                        .frame(width: 0, height: 0)
                        taskList
                            .onTapGesture {
                                clearInteraction()
                            }
                    }
                }
                .onChange(of: draftRequestID) { _, _ in
                    DispatchQueue.main.async {
                        withAnimation(.easeOut(duration: 0.16)) {
                            proxy.scrollTo("home-task-draft-row", anchor: .bottom)
                        }
                        draftFocused = true
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if showsScrollToTop {
                        Button {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                                proxy.scrollTo("home-scroll-top", anchor: .top)
                            }
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(Color.primary.opacity(0.78), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("回到顶部")
                        .help("回到顶部")
                        .padding(.trailing, 14)
                        .padding(.bottom, 14)
                        .transition(.opacity)
                    }
                }
            }
            .scrollBounceBehavior(.always, axes: .vertical)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var settingsContent: some View {
        ZStack {
            ScrollView(.vertical) {
                SettingsView(
                    settings: settings,
                    taskStore: store,
                    reminderScheduler: reminderScheduler,
                    loginItemController: loginItemController,
                    updater: updater,
                    onInstallUpdate: onInstallUpdate,
                    onTestReminder: onTestReminder,
                    onBack: { presentation.section = .tasks },
                    showsCLICommands: $showsCLICommands
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .scrollBounceBehavior(.always, axes: .vertical)

            if showsCLICommands {
                // 点击浮层以外区域关闭
                Color.black.opacity(0.16)
                    .ignoresSafeArea()
                    .onTapGesture { showsCLICommands = false }
                    .transition(.opacity)
                CLICommandsCard { showsCLICommands = false }
                    .transition(.opacity)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(.easeOut(duration: 0.12), value: showsCLICommands)
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("今天")
                    .font(.system(size: 17, weight: .semibold))
                Text(currentDate, format: .dateTime.month().day().weekday())
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            WindowDragArea()
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .simultaneousGesture(
                    TapGesture().onEnded { clearInteraction() }
                )

            Button {
                beginRootDraft()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15))
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HomeHeaderIconButtonStyle())
            .help("新增待办")

            if mottoStore != nil {
                Button {
                    clearInteraction()
                    presentation.section = .mottos
                } label: {
                    Image(systemName: "quote.opening")
                        .font(.system(size: 14))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(HomeHeaderIconButtonStyle())
                .help("桌面短句")
            }

            Menu {
                Button("清空未完成任务") { clearAction = .pending }
                    .disabled(store.pendingTasks.isEmpty)
                Button("清空已完成任务") { clearAction = .completed }
                    .disabled(store.historyTasks.isEmpty)
                Divider()
                Button("清空全部任务", role: .destructive) { clearAction = .all }
                    .disabled(store.tasks.isEmpty)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15))
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .buttonStyle(HomeHeaderIconButtonStyle())
            .help("更多操作")

            Button {
                clearInteraction()
                presentation.section = .settings
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15))
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HomeHeaderIconButtonStyle())
            .help("设置")
        }
        .padding(.horizontal, 14)
        .frame(height: 56)
    }

    private var taskList: some View {
        VStack(alignment: .leading, spacing: 10) {
            pendingSection
            completedSection
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var pendingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            pendingGroup(.shortTerm, title: "短期任务")
            pendingGroup(.longTerm, title: "长期任务")
        }
    }

    private func pendingGroup(_ group: TaskGroup, title: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text("\(store.pendingTasks.filter { $0.group == group }.count)")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary)
                Spacer()
            }.padding(.horizontal, 8)
            let roots = store.topLevelPendingTasks(in: group)
            if roots.isEmpty && !(draftState.isPresented && draftState.parentID == nil && draftState.group == group) {
                Text("还没有任务").font(.system(size: 13)).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .contentShape(Rectangle())
                    .overlay(alignment: .bottom) {
                        if dropCoordinator.target == TaskDropTarget(group: group, beforeID: nil) {
                            HomeTaskDragInsertionIndicator()
                        }
                    }
                    .onDrop(
                        of: [UTType.text],
                        delegate: HomeTaskDropDelegate(
                            group: group,
                            parentID: nil,
                            upperBeforeID: nil,
                            lowerBeforeID: nil,
                            rowHeight: 32,
                            sessionID: dropCoordinator.sessionID,
                            store: store,
                            coordinator: dropCoordinator,
                            errorMessage: $errorMessage
                        )
                    )
            }
            ForEach(roots) { root in
                taskTree(for: root)
                if draftState.isPresented, draftState.parentID == nil, draftState.group == group, draftState.afterID == root.id {
                    draftRow(indentationLevel: 0)
                }
            }
            if draftState.isPresented, draftState.parentID == nil, draftState.group == group, draftState.afterID == nil {
                draftRow(indentationLevel: 0)
            }
        }
    }

    @ViewBuilder
    private func taskTree(for root: TaskItem) -> some View {
        let children = store.children(of: root.id).filter { $0.status == .pending }
        VStack(alignment: .leading, spacing: 1) {
            pendingTaskRow(
                root,
                indentationLevel: 0,
                hasSubtasks: !children.isEmpty,
                dropParentID: nil,
                dropUpperBeforeID: root.id,
                dropLowerBeforeID: store.nextPendingSiblingID(after: root)
            )

            if !collapsedTaskIDs.contains(root.id) {
                ForEach(Array(children.enumerated()), id: \.element.id) { index, child in
                    if child.status == .pending {
                        pendingTaskRow(
                            child,
                            indentationLevel: 1,
                            hasSubtasks: false,
                            dropParentID: root.id,
                            dropUpperBeforeID: child.id,
                            dropLowerBeforeID: children.indices.contains(index + 1)
                                ? children[index + 1].id
                                : nil
                        )
                    }
                    if draftState.isPresented,
                       draftState.parentID == root.id,
                       draftState.afterID == child.id {
                        draftRow(indentationLevel: 1)
                    }
                }
                if draftState.isPresented && draftState.parentID == root.id,
                   draftState.afterID == nil {
                    draftRow(indentationLevel: 1)
                }
            }
        }
    }

    private func pendingTaskRow(
        _ item: TaskItem,
        indentationLevel: Int,
        hasSubtasks: Bool,
        dropParentID: UUID?,
        dropUpperBeforeID: UUID?,
        dropLowerBeforeID: UUID?
    ) -> some View {
        TaskRowView(
            item: item,
            onSave: { updateText(item, text: $0) },
            onComplete: { text in completeTask(item, finalText: text) },
            onDelete: { deleteTask(item) },
            onMoveUp: { moveTask(item, by: -1) },
            onMoveDown: { moveTask(item, by: 1) },
            onInsertAfter: {
                beginDraft(after: item.id, parentID: item.parentID)
            },
            onUpdateReminder: { updateReminder(item, reminder: $0) },
            isSelected: selectedTaskID == item.id,
            onSelect: { selectedTaskID = item.id },
            onEditingChanged: { editing in
                editingTaskID = editing ? item.id : nil
            },
            indentationLevel: indentationLevel,
            hasSubtasks: hasSubtasks,
            isExpanded: !collapsedTaskIDs.contains(item.id),
            onToggleSubtasks: { toggleExpanded(item.id) },
            onAddSubtask: indentationLevel == 0
                ? { beginSubtaskDraft(for: item) }
                : nil,
            canAddSubtask: indentationLevel == 0,
            onIndent: {
                performHierarchyChange {
                    try store.indent(id: item.id)
                    return item.parentID == nil
                }
            },
            onOutdent: {
                performHierarchyChange {
                    guard item.parentID != nil else { return false }
                    try store.outdent(id: item.id)
                    return true
                }
            },
            onMoveGroup: indentationLevel == 0 ? {
                performAction { try store.move(id: item.id, to: item.group == .shortTerm ? .longTerm : .shortTerm, before: nil) }
            } : nil,
            subtaskCompletionStates: store.children(of: item.id).map { $0.status == .history }
        )
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear { taskRowHeights[item.id] = geometry.size.height }
                    .onChange(of: geometry.size.height) { _, height in
                        taskRowHeights[item.id] = height
                    }
            }
        }
        .overlay(alignment: .top) {
            if dropCoordinator.target == TaskDropTarget(
                group: item.group,
                beforeID: item.id,
                parentID: dropParentID
            ) {
                HomeTaskDragInsertionIndicator()
            }
        }
        .overlay(alignment: .bottom) {
            if dropLowerBeforeID == nil,
               dropCoordinator.target == TaskDropTarget(
                   group: item.group,
                   beforeID: nil,
                   parentID: dropParentID
               ) {
                HomeTaskDragInsertionIndicator()
            }
        }
        .onDrag {
            dropCoordinator.beginDragging(task: item)
            return NSItemProvider(object: item.id.uuidString as NSString)
        } preview: {
            HomeTaskDragPreview(text: item.text, hasSubtasks: hasSubtasks)
        }
        .onDrop(
            of: [UTType.text],
            delegate: HomeTaskDropDelegate(
                group: item.group,
                parentID: dropParentID,
                upperBeforeID: dropUpperBeforeID,
                lowerBeforeID: dropLowerBeforeID,
                rowHeight: taskRowHeights[item.id] ?? 40,
                sessionID: dropCoordinator.sessionID,
                store: store,
                coordinator: dropCoordinator,
                errorMessage: $errorMessage
            )
        )
    }

    private var completedSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text("已完成")
                    .font(.system(size: 12, weight: .semibold))
                Text("\(store.historyTasks.count)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                Spacer()
                if hasOlderCompleted {
                    Button(showsOlderCompleted ? "隐藏较早记录" : "显示较早记录") {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                            showsOlderCompleted.toggle()
                        }
                    }
                    .buttonStyle(HomeInlineButtonStyle())
                }
            }
            .padding(.horizontal, 8)

            if todayCompletedRoots.isEmpty && olderCompletedGroups.isEmpty {
                Text("完成的任务会显示在这里")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
            } else {
                if !todayCompletedRoots.isEmpty {
                    completedDateHeader(currentDate, isToday: true)
                    ForEach(todayCompletedRoots) { root in
                        completedTree(for: root)
                    }
                }
                if showsOlderCompleted {
                    ForEach(olderCompletedGroups, id: \.date) { group in
                        completedDateHeader(group.date, isToday: false)
                        ForEach(group.tasks) { root in
                            completedTree(for: root)
                        }
                    }
                }
            }
        }
    }

    private func completedDateHeader(_ date: Date, isToday: Bool) -> some View {
        Text(isToday ? "今天" : date.formatted(.dateTime.year().month().day()))
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 8)
            .padding(.top, 5)
            .padding(.bottom, 1)
    }

    @ViewBuilder
    private func completedTree(for root: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HomeCompletedTaskRow(
                item: root,
                onRestore: { restoreTask(root) },
                onDelete: { deleteTask(root) },
                indentationLevel: 0,
                hasSubtasks: !store.children(of: root.id).isEmpty,
                isExpanded: !collapsedTaskIDs.contains(root.id),
                onToggleSubtasks: { toggleExpanded(root.id) }
            )
            if !collapsedTaskIDs.contains(root.id) {
                ForEach(store.children(of: root.id)) { child in
                    HomeCompletedTaskRow(
                        item: child,
                        onRestore: { restoreTask(child) },
                        onDelete: { deleteTask(child) },
                        indentationLevel: 1
                    )
                }
            }
        }
    }

    private func toggleExpanded(_ id: UUID) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
            if collapsedTaskIDs.contains(id) {
                collapsedTaskIDs.remove(id)
            } else {
                collapsedTaskIDs.insert(id)
            }
        }
    }

    private func beginRootDraft() {
        commitDraft()
        beginDraft(after: store.topLevelPendingTasks(in: .shortTerm).last?.id, parentID: nil)
    }

    private func beginSubtaskDraft(for parent: TaskItem) {
        commitDraft()
        collapsedTaskIDs.remove(parent.id)
        beginDraft(after: store.children(of: parent.id).last?.id, parentID: parent.id)
    }

    private func beginDraft(after id: UUID?, parentID: UUID?) {
        selectedTaskID = nil
        editingTaskID = nil
        draftState.present(after: id, in: store.pendingTasks.first(where: { $0.id == (parentID ?? id) })?.group ?? .shortTerm, parentID: parentID)
        draftRequestID = UUID()
        DispatchQueue.main.async { draftFocused = true }
    }

    private func draftRow(indentationLevel: Int) -> some View {
        HStack(alignment: .center, spacing: 9) {
            Color.clear.frame(
                width: indentationLevel == 0 ? 0 : 20,
                height: 28
            )
            Image(systemName: "circle")
                .font(.system(size: 17))
                .foregroundStyle(.tertiary)
                .frame(width: 28, height: 28)
            TaskTextEditor(
                text: $draftState.text,
                isFocused: $draftFocused,
                onSubmit: continueDraft,
                onIndent: { indentDraft() },
                onOutdent: { outdentDraft() }
            )
            .onAppear {
                DispatchQueue.main.async { draftFocused = true }
            }
            .onChange(of: draftFocused) { oldValue, newValue in
                if oldValue && !newValue {
                    commitDraft()
                }
            }
            .padding(.vertical, 5)
            Color.clear.frame(width: 28, height: 28)
        }
        .padding(.leading, CGFloat(indentationLevel) * 21 + 8)
        .padding(.trailing, 8)
        .padding(.vertical, 3)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
        .id("home-task-draft-row")
    }

    private func indentDraft() -> Bool {
        guard draftState.parentID == nil else { return false }
        let roots = store.topLevelPendingTasks(in: draftState.group)
        guard let afterID = draftState.afterID,
              let index = roots.firstIndex(where: { $0.id == afterID }),
              index > 0 else {
            return false
        }
        let parent = roots[index - 1]
        draftState.parentID = parent.id
        draftState.afterID = store.children(of: parent.id).last?.id
        collapsedTaskIDs.remove(parent.id)
        return true
    }

    private func outdentDraft() -> Bool {
        guard let parentID = draftState.parentID else { return false }
        draftState.parentID = nil
        draftState.afterID = parentID
        return true
    }

    private func syncDraftVisibility() {
        draftState.syncVisibility(hasPendingTasks: !store.pendingTasks.isEmpty)
    }

    private func commitDraft() {
        guard draftState.isPresented else { return }
        do {
            try draftState.commitOrDismiss(to: store)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func continueDraft() {
        guard draftState.isPresented else { return }
        do {
            _ = try draftState.submitAndContinue(to: store)
            draftRequestID = UUID()
            DispatchQueue.main.async { draftFocused = true }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func clearInteraction() {
        commitDraft()
        selectedTaskID = nil
        editingTaskID = nil
        draftFocused = false
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    private func updateText(_ item: TaskItem, text: String) {
        performAction { try store.updateText(id: item.id, text: text) }
    }

    @discardableResult
    private func completeTask(_ item: TaskItem, finalText: String) -> Bool {
        performAction { try store.complete(id: item.id, finalText: finalText) }
    }

    private func deleteTask(_ item: TaskItem) {
        performAction { try store.delete(id: item.id) }
        selectedTaskID = nil
    }

    private func restoreTask(_ item: TaskItem) {
        performAction { try store.restore(id: item.id) }
    }

    private func moveTask(_ item: TaskItem, by offset: Int) {
        performAction { try store.move(id: item.id, by: offset) }
    }

    private func updateReminder(_ item: TaskItem, reminder: TaskReminder?) {
        performAction { try store.updateReminder(id: item.id, reminder: reminder) }
    }

    private func performClear() {
        guard let clearAction else { return }
        performAction {
            switch clearAction {
            case .pending: try store.clearPending()
            case .completed: try store.clearHistory()
            case .all: try store.clearAll()
            }
        }
        selectedTaskID = nil
        self.clearAction = nil
    }

    @discardableResult
    private func performAction(_ action: () throws -> Void) -> Bool {
        do {
            try action()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func performHierarchyChange(_ action: () throws -> Bool) -> Bool {
        do {
            return try action()
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

private enum HomeClearAction {
    case pending
    case completed
    case all

    var title: String {
        switch self {
        case .pending: return "清空未完成任务？"
        case .completed: return "清空已完成任务？"
        case .all: return "清空全部任务？"
        }
    }

    var buttonTitle: String {
        switch self {
        case .pending: return "删除所有未完成任务"
        case .completed: return "删除所有已完成任务"
        case .all: return "删除全部任务"
        }
    }

    var message: String { "此操作会立即永久删除对应任务，且无法撤销。" }
}

private struct HomeCompletedGroup {
    let date: Date
    let tasks: [TaskItem]
}

private struct HomeHeaderIconButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(configuration.isPressed ? Color.primary.opacity(0.08) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(.primary)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.08),
                value: configuration.isPressed
            )
    }
}

private struct HomeInlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(configuration.isPressed ? Color.primary : Color.secondary)
            .padding(.horizontal, 8)
            .frame(minHeight: 26)
            .background(
                configuration.isPressed ? Color.primary.opacity(0.08) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7)
            )
    }
}

private struct HomeCompletedTaskRow: View {
    let item: TaskItem
    let onRestore: () -> Void
    let onDelete: () -> Void
    let indentationLevel: Int
    let hasSubtasks: Bool
    let isExpanded: Bool
    let onToggleSubtasks: () -> Void

    @State private var isHovered = false

    init(
        item: TaskItem,
        onRestore: @escaping () -> Void,
        onDelete: @escaping () -> Void,
        indentationLevel: Int,
        hasSubtasks: Bool = false,
        isExpanded: Bool = true,
        onToggleSubtasks: @escaping () -> Void = {}
    ) {
        self.item = item
        self.onRestore = onRestore
        self.onDelete = onDelete
        self.indentationLevel = indentationLevel
        self.hasSubtasks = hasSubtasks
        self.isExpanded = isExpanded
        self.onToggleSubtasks = onToggleSubtasks
    }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Color.clear.frame(width: indentationLevel == 0 ? 0 : 20, height: 28)

            Button(action: onRestore) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TaskIconButtonStyle())
            .help("恢复为未完成")
            .offset(y: -3)

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(item.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
                .font(.system(size: hasSubtasks ? 15 : 14, weight: hasSubtasks ? .semibold : .regular))
                .strikethrough()
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
                .onTapGesture {
                    if hasSubtasks {
                        onToggleSubtasks()
                    }
                }

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.tertiary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
                    .opacity(isHovered ? 1 : 0)
            }
            .buttonStyle(TaskIconButtonStyle())
            .help("删除")
        }
        .padding(.leading, CGFloat(indentationLevel) * 21 + 8)
        .padding(.trailing, 8)
        .padding(.vertical, 1)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("恢复为未完成", action: onRestore)
            Button("删除", role: .destructive, action: onDelete)
        }
    }
}

private struct HomeTaskDragPreview: View {
    let text: String
    let hasSubtasks: Bool

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "circle")
                .font(.system(size: 17))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
            Text(text)
                .font(.system(size: fontSize, weight: fontWeight))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(width: 360)
        .background(
            Color(nsColor: .windowBackgroundColor),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
    }

    private var fontSize: CGFloat { hasSubtasks ? 15 : 14 }

    private var fontWeight: Font.Weight {
        hasSubtasks ? .semibold : .regular
    }
}

private struct HomeTaskDragInsertionIndicator: View {
    var body: some View {
        Capsule()
            .fill(Color.accentColor.opacity(0.72))
            .frame(height: 2)
            .padding(.horizontal, 8)
            .allowsHitTesting(false)
    }
}

private struct HomeTaskDropDelegate: DropDelegate {
    let group: TaskGroup
    let parentID: UUID?
    let upperBeforeID: UUID?
    let lowerBeforeID: UUID?
    let rowHeight: CGFloat
    let sessionID: UUID?
    let store: TaskStore
    let coordinator: TaskDropCoordinator
    @Binding var errorMessage: String?

    func dropEntered(info: DropInfo) {
        updateTarget(info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        updateTarget(info)
        return DropProposal(operation: acceptsDrop ? .move : .forbidden)
    }

    func dropExited(info: DropInfo) {
        guard let sessionID else { return }
        coordinator.clearTarget(sessionID: sessionID)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let sessionID,
              let sourceTask = coordinator.sourceTask,
              accepts(sourceTask: sourceTask) else {
            return false
        }
        updateTarget(info)
        guard let target = coordinator.finishDrop(sessionID: sessionID),
              let provider = info.itemProviders(for: [UTType.text]).first else {
            coordinator.clearTarget(sessionID: sessionID)
            return false
        }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            Task { @MainActor in
                guard let value = object as? NSString,
                      let sourceID = UUID(uuidString: value as String) else {
                    return
                }
                do {
                    try store.move(
                        id: sourceID,
                        to: target.group,
                        before: target.beforeID,
                        parentID: target.parentID
                    )
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
        return true
    }

    private var acceptsDrop: Bool {
        guard let sourceTask = coordinator.sourceTask else { return true }
        return accepts(sourceTask: sourceTask)
    }

    private func accepts(sourceTask: TaskItem) -> Bool {
        if let parentID {
            return sourceTask.parentID == parentID
        }
        return sourceTask.parentID == nil
    }

    private func updateTarget(_ info: DropInfo) {
        guard let sessionID else { return }
        let target = coordinator.dropTarget(
            group: group,
            upperBeforeID: upperBeforeID,
            lowerBeforeID: lowerBeforeID,
            locationY: info.location.y,
            rowHeight: rowHeight,
            parentID: parentID
        )
        guard coordinator.target != target else { return }
        coordinator.hover(
            group: target.group,
            before: target.beforeID,
            parentID: target.parentID,
            sessionID: sessionID
        )
    }
}

private struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { HomeDraggingNSView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

private struct HomeScrollViewObserver: NSViewRepresentable {
    let onScroll: (CGFloat) -> Void

    func makeNSView(context: Context) -> HomeScrollObserverNSView {
        HomeScrollObserverNSView(onScroll: onScroll)
    }

    func updateNSView(_ nsView: HomeScrollObserverNSView, context: Context) {
        nsView.onScroll = onScroll
        nsView.attachIfNeeded()
    }
}

private final class HomeScrollObserverNSView: NSView {
    var onScroll: (CGFloat) -> Void
    private weak var scrollView: NSScrollView?
    private var boundsObserver: NSObjectProtocol?

    init(onScroll: @escaping (CGFloat) -> Void) {
        self.onScroll = onScroll
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        attachIfNeeded()
    }

    override func layout() {
        super.layout()
        attachIfNeeded()
    }

    func attachIfNeeded() {
        guard let scrollView = ancestorScrollView else { return }
        if self.scrollView === scrollView {
            reportOffset()
            return
        }
        detach()
        self.scrollView = scrollView
        scrollView.contentView.postsBoundsChangedNotifications = true
        boundsObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView,
            queue: .main
        ) { [weak self] _ in
            self?.reportOffset()
        }
        reportOffset()
    }

    private var ancestorScrollView: NSScrollView? {
        var candidate = superview
        while let view = candidate {
            if let scrollView = view as? NSScrollView {
                return scrollView
            }
            candidate = view.superview
        }
        return nil
    }

    private func reportOffset() {
        guard let scrollView else { return }
        onScroll(max(0, scrollView.contentView.bounds.origin.y))
    }

    private func detach() {
        if let boundsObserver {
            NotificationCenter.default.removeObserver(boundsObserver)
            self.boundsObserver = nil
        }
        scrollView = nil
    }

    deinit {
        detach()
    }
}

private final class HomeDraggingNSView: NSView {
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}
