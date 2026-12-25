import SwiftUI

// MARK: - Shared bits

enum TodoFilter: String, CaseIterable, Identifiable {
    case open, done, all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .open: return L10n("待办中")
        case .done: return L10n("已完成")
        case .all: return L10n("全部")
        }
    }
}

enum TodoDuePreset: String, CaseIterable, Identifiable {
    case none, today, tomorrow, threeDays, nextWeek

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return L10n("不设日期")
        case .today: return L10n("今天")
        case .tomorrow: return L10n("明天")
        case .threeDays: return L10n("三天后")
        case .nextWeek: return L10n("下周")
        }
    }

    func date(from now: Date) -> Date? {
        let calendar = LumiLogic.calendar
        let today = calendar.startOfDay(for: now)
        switch self {
        case .none: return nil
        case .today: return today
        case .tomorrow: return calendar.date(byAdding: .day, value: 1, to: today)
        case .threeDays: return calendar.date(byAdding: .day, value: 3, to: today)
        case .nextWeek: return calendar.date(byAdding: .day, value: 7, to: today)
        }
    }
}

enum TodoDateText {
    static func dueLine(_ date: Date, now: Date = Date()) -> String {
        let calendar = LumiLogic.calendar
        if calendar.isDate(date, inSameDayAs: now) { return L10n("今天") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return L10n("明天")
        }
        if date < calendar.startOfDay(for: now) {
            return L10nFormat("已逾期 · %@", LumiLogic.cnDate(date, includeYear: false))
        }
        return LumiLogic.cnDate(date, includeYear: false)
    }

    static func isOverdue(_ date: Date, now: Date = Date()) -> Bool {
        date < LumiLogic.calendar.startOfDay(for: now)
    }
}

struct TodoCheckButton: View {
    let completed: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(completed ? LumiTheme.accentSolid : LumiTheme.raised.opacity(0.9))
                Circle()
                    .strokeBorder(completed ? Color.clear : LumiTheme.strokeStrong, lineWidth: 1.2)
                if completed {
                    Image(systemName: "checkmark")
                        .font(LumiTheme.font(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                }
            }
            .frame(width: 28, height: 28)
            .contentShape(Circle())
        }
        .buttonStyle(LumiPressStyle(scale: 0.86))
        .animation(reduceMotion ? nil : LumiMotion.quick, value: completed)
        .accessibilityLabel(completed ? L10n("标记为未完成") : L10n("标记为已完成"))
        .accessibilityAddTraits(completed ? .isSelected : [])
    }
}

private struct TodoTextRow: View {
    let todo: LumiTodo
    var showDue = true

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(todo.title)
                .font(LumiTheme.font(size: 14.5, weight: .semibold))
                .foregroundStyle(todo.isCompleted ? LumiTheme.secondaryLabel : Color.primary)
                .strikethrough(todo.isCompleted, color: LumiTheme.tertiaryLabel)
                .lineLimit(2)
            if !todo.note.isEmpty {
                Text(todo.note)
                    .font(LumiTheme.font(size: 11))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineLimit(2)
            }
            if showDue, todo.dueDate != nil || todo.priority > 0 {
                HStack(spacing: 8) {
                    if let due = todo.dueDate {
                        let overdue = !todo.isCompleted && TodoDateText.isOverdue(due)
                        Label(TodoDateText.dueLine(due), systemImage: "calendar")
                            .foregroundStyle(overdue ? Color.red : LumiTheme.secondaryLabel)
                    }
                    if todo.priority > 0 {
                        Label("重要", systemImage: "star.fill")
                            .foregroundStyle(Color(red: 0.82, green: 0.58, blue: 0.19))
                    }
                }
                .font(LumiTheme.font(size: 10.5, weight: .semibold, design: .rounded))
                .labelStyle(.titleAndIcon)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Today summary

struct TodoSummaryCard: View {
    @EnvironmentObject private var store: LumiStore
    let onOpen: () -> Void

    var body: some View {
        let pending = store.pendingTodos
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Image(systemName: "checklist")
                    .font(LumiTheme.font(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(LumiTheme.accentSolid))
                VStack(alignment: .leading, spacing: 1) {
                    Text("待办事项")
                        .font(LumiTheme.font(size: 16, weight: .bold, design: .rounded))
                    Text(pending.isEmpty ? L10n("把一件小事，放在今天。") : L10nFormat("%lld 件待完成", pending.count))
                        .font(LumiTheme.font(size: 10.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                Spacer(minLength: 4)
                Button(action: onOpen) {
                    Label("查看全部", systemImage: "arrow.up.right")
                        .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(LumiTheme.accentForeground)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 34)
                        .background(Capsule().fill(LumiTheme.accent.opacity(0.10)))
                }
                .buttonStyle(LumiPressStyle(scale: 0.94))
                .accessibilityLabel("查看全部待办")
            }

            if pending.isEmpty {
                Button(action: onOpen) {
                    HStack(spacing: 9) {
                        Image(systemName: "plus.circle.fill")
                            .font(LumiTheme.font(size: 18, weight: .semibold))
                            .foregroundStyle(LumiTheme.accentForeground)
                        Text("添加第一件待办")
                            .font(LumiTheme.font(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(LumiTheme.font(size: 10, weight: .bold))
                            .foregroundStyle(LumiTheme.tertiaryLabel)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumiTheme.raised.opacity(0.6)))
                }
                .buttonStyle(LumiPressStyle(scale: 0.98))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(pending.prefix(3))) { todo in
                        HStack(alignment: .top, spacing: 10) {
                            TodoCheckButton(completed: todo.isCompleted) {
                                withAnimation(.snappy(duration: 0.24, extraBounce: 0)) {
                                    store.toggleTodo(todo.id)
                                }
                            }
                            TodoTextRow(todo: todo)
                                .padding(.top, 2)
                        }
                        .padding(.vertical, 7)
                        if todo.id != pending.prefix(3).last?.id {
                            Divider().opacity(0.45)
                        }
                    }
                }
                if pending.count > 3 {
                    Text(L10nFormat("还有 %lld 件小事，点「查看全部」慢慢来。", pending.count - 3))
                        .font(LumiTheme.font(size: 10.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .padding(.top, 1)
                }
            }
        }
        .lumiCard(corner: 24, padding: 16)
    }
}

// MARK: - Full list

struct TodoListView: View {
    @EnvironmentObject private var store: LumiStore
    var autofocusComposer = false
    @State private var draft = ""
    @State private var duePreset: TodoDuePreset = .none
    @State private var filter: TodoFilter = .open
    @State private var editingTodo: LumiTodo?
    @State private var pendingDelete: LumiTodo?
    @FocusState private var composerFocused: Bool

    private var rows: [LumiTodo] {
        switch filter {
        case .open: return store.pendingTodos
        case .done: return store.completedTodos
        case .all: return store.pendingTodos + store.completedTodos
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                overview
                composer
                filterBar
                if rows.isEmpty {
                    emptyState
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(rows) { todo in
                            row(todo)
                        }
                    }
                }
                Text("待办只保存在这台 iPhone 上，也会出现在小光的本地问答里。完成一件，就替自己轻轻记一笔。")
                    .font(LumiTheme.font(size: 10.5))
                    .foregroundStyle(LumiTheme.tertiaryLabel)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle("待办事项")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard autofocusComposer else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                composerFocused = true
            }
        }
        .sheet(item: $editingTodo) { todo in
            NavigationStack {
                TodoEditorSheet(todo: todo)
                    .environmentObject(store)
            }
        }
        .confirmationDialog(
            "删除这件待办？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let todo = pendingDelete {
                    withAnimation(.snappy(duration: 0.22)) { store.deleteTodo(todo.id) }
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("删除后无法恢复。")
        }
    }

    private var overview: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(LumiTheme.ringTrack, lineWidth: 7)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(LumiTheme.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int((progress * 100).rounded()))%")
                    .font(LumiTheme.font(size: 10, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(store.pendingTodoCount == 0 ? L10n("今天的事，都轻轻放下了。") : L10n("一件一件来，不用着急。"))
                    .font(LumiTheme.font(size: 17, weight: .bold, design: .rounded))
                Text(L10nFormat("待完成 %lld · 已完成 %lld", store.pendingTodoCount, store.completedTodos.count))
                    .font(LumiTheme.font(size: 11.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            Spacer(minLength: 0)
        }
        .padding(15)
        .lumiTintedCard([LumiTheme.accent, LumiTheme.accentWarm], corner: 22, padding: 0)
    }

    private var progress: Double {
        let total = store.todos.count
        guard total > 0 else { return 0 }
        return Double(store.completedTodos.count) / Double(total)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("添加一件想做的小事…", text: $draft, axis: .vertical)
                    .font(LumiTheme.font(size: 14))
                    .lineLimit(1...3)
                    .focused($composerFocused)
                    .submitLabel(.done)
                    .onSubmit { addTodo() }
                Button(action: addTodo) {
                    Image(systemName: "plus")
                        .font(LumiTheme.font(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(LumiTheme.accentSolid.opacity(canAdd ? 1 : 0.35)))
                }
                .buttonStyle(LumiPressStyle(scale: 0.9))
                .disabled(!canAdd)
                .accessibilityLabel("添加待办")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(TodoDuePreset.allCases) { preset in
                        let selected = duePreset == preset
                        Button {
                            duePreset = preset
                            if store.state.settings.haptics { LumiFeedback.selection() }
                        } label: {
                            Label(preset.title, systemImage: preset == .none ? "minus.circle" : "calendar")
                                .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(selected ? Color.white : LumiTheme.secondaryLabel)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 30)
                                .background(Capsule().fill(selected ? LumiTheme.accentSolid : LumiTheme.raised.opacity(0.8)))
                        }
                        .buttonStyle(LumiPressStyle(scale: 0.94))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
        .padding(14)
        .lumiCard(corner: 22, padding: 0)
    }

    private var canAdd: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var filterBar: some View {
        HStack(spacing: 4) {
            ForEach(TodoFilter.allCases) { item in
                let selected = filter == item
                Button {
                    filter = item
                    if store.state.settings.haptics { LumiFeedback.selection() }
                } label: {
                    Text(item.title + " " + String(count(for: item)))
                        .font(LumiTheme.font(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(selected ? LumiTheme.accentForeground : LumiTheme.secondaryLabel)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(Capsule().fill(selected ? LumiTheme.card : Color.clear))
                        .overlay(Capsule().strokeBorder(selected ? LumiTheme.stroke : Color.clear, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(LumiTheme.raised.opacity(0.78)))
    }

    private func count(for item: TodoFilter) -> Int {
        switch item {
        case .open: return store.pendingTodoCount
        case .done: return store.completedTodos.count
        case .all: return store.todos.count
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: filter == .done ? "checkmark.seal" : "checklist")
                .font(LumiTheme.font(size: 27, weight: .medium))
                .foregroundStyle(LumiTheme.accentForeground)
            Text(filter == .done ? L10n("还没有完成的待办") : L10n("这里很清净"))
                .font(LumiTheme.font(size: 16, weight: .bold, design: .rounded))
            Text(filter == .done ? L10n("完成一件后，它会安静地住在这里。") : L10n("在上面的输入框写下下一件想完成的小事。"))
                .font(LumiTheme.font(size: 12))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .lumiCard(corner: 22, padding: 0)
    }

    private func row(_ todo: LumiTodo) -> some View {
        HStack(alignment: .top, spacing: 10) {
            TodoCheckButton(completed: todo.isCompleted) {
                withAnimation(.snappy(duration: 0.24, extraBounce: 0)) {
                    store.toggleTodo(todo.id)
                }
            }
            .padding(.top, 2)
            Button {
                editingTodo = todo
            } label: {
                TodoTextRow(todo: todo)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10nFormat("编辑待办：%@", todo.title))
            Menu {
                Button {
                    editingTodo = todo
                } label: {
                    Label("编辑", systemImage: "square.and.pencil")
                }
                Button {
                    withAnimation(.snappy(duration: 0.24, extraBounce: 0)) { store.toggleTodo(todo.id) }
                } label: {
                    Label(todo.isCompleted ? L10n("恢复为待办") : L10n("标记为已完成"), systemImage: todo.isCompleted ? "arrow.uturn.backward" : "checkmark")
                }
                Button(role: .destructive) {
                    pendingDelete = todo
                } label: {
                    Label("删除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(LumiTheme.font(size: 12, weight: .bold))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L10nFormat("「%@」的更多操作", todo.title))
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LumiTheme.card))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
        .opacity(todo.isCompleted && filter == .open ? 0.6 : 1)
    }

    private func addTodo() {
        guard canAdd else { return }
        _ = store.addTodo(title: draft, dueDate: duePreset.date(from: Date()))
        draft = ""
        duePreset = .none
        if filter == .done { filter = .open }
        composerFocused = true
    }
}

// MARK: - Editor

struct TodoEditorSheet: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    let todo: LumiTodo
    @State private var title = ""
    @State private var note = ""
    @State private var hasDueDate = false
    @State private var dueDate = Date()
    @State private var important = false
    @State private var completed = false

    init(todo: LumiTodo) {
        self.todo = todo
        _title = State(initialValue: todo.title)
        _note = State(initialValue: todo.note)
        _hasDueDate = State(initialValue: todo.dueDate != nil)
        _dueDate = State(initialValue: todo.dueDate ?? Date())
        _important = State(initialValue: todo.priority > 0)
        _completed = State(initialValue: todo.isCompleted)
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("待办内容")
                        .font(LumiTheme.font(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                    TextField("要完成什么？", text: $title, axis: .vertical)
                        .font(LumiTheme.font(size: 18, weight: .semibold))
                        .lineLimit(1...3)
                        .padding(13)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.card))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                    TextField("补充一点说明（可选）", text: $note, axis: .vertical)
                        .font(LumiTheme.font(size: 13.5))
                        .lineLimit(2...6)
                        .padding(13)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.card))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                }

                VStack(alignment: .leading, spacing: 0) {
                    Toggle(isOn: $hasDueDate) {
                        Label("设置截止日", systemImage: "calendar")
                            .font(LumiTheme.font(size: 14, weight: .medium))
                    }
                    .tint(LumiTheme.accent)
                    .padding(.vertical, 6)
                    if hasDueDate {
                        DatePicker("哪一天", selection: $dueDate, displayedComponents: .date)
                            .font(LumiTheme.font(size: 13))
                            .datePickerStyle(.compact)
                            .environment(\.locale, Locale(identifier: store.language.localeIdentifier))
                            .padding(.top, 6)
                    }
                    Divider().overlay(LumiTheme.stroke).padding(.vertical, 8)
                    Toggle(isOn: $important) {
                        Label("标为重要", systemImage: "star.fill")
                            .font(LumiTheme.font(size: 14, weight: .medium))
                    }
                    .tint(LumiTheme.accent)
                    .padding(.vertical, 6)
                    Divider().overlay(LumiTheme.stroke).padding(.vertical, 8)
                    Toggle(isOn: $completed) {
                        Label("已完成", systemImage: "checkmark.circle.fill")
                            .font(LumiTheme.font(size: 14, weight: .medium))
                    }
                    .tint(LumiTheme.accent)
                    .padding(.vertical, 6)
                }
                .padding(14)
                .lumiCard(corner: 22, padding: 0)

                Button(action: save) {
                    Label("保存修改", systemImage: "checkmark")
                }
                .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.55)
            }
            .padding(20)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle("编辑待办")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                LumiToolbarAction(title: "取消", symbol: "xmark", kind: .neutral) { dismiss() }
            }
        }
    }

    private func save() {
        guard canSave else { return }
        var updated = todo
        updated.title = title
        updated.note = note
        updated.dueDate = hasDueDate ? dueDate : nil
        updated.priority = important ? 1 : 0
        updated.isCompleted = completed
        updated.completedAt = completed ? (todo.completedAt ?? Date()) : nil
        store.updateTodo(updated)
        dismiss()
    }
}
