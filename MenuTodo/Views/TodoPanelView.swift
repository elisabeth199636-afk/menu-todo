import SwiftUI

struct TodoPanelView: View {
    @ObservedObject var store: TaskStore
    @ObservedObject var session: TaskSession
    let showMore: () -> Void

    var body: some View {
        Group {
            if session.isManagingGroups {
                GroupManagementView(store: store, session: session)
            } else { panelContents }
        }
        .frame(width: 320, height: 400)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var panelContents: some View {
        VStack(spacing: 0) {
            HStack {
                Text("待办").font(.headline)
                Text("\(session.pendingTasks.count)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(action: showMore) {
                    Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle())
                }.buttonStyle(.borderless).help("更多").accessibilityLabel("更多").accessibilityIdentifier("moreMenu")
            }.padding(.horizontal, 16).padding(.vertical, 10)
            HStack {
                Button { session.navigate(days: -1) } label: {
                    Image(systemName: "chevron.left").frame(width: 28, height: 28).contentShape(Rectangle())
                }.accessibilityLabel("前一天").accessibilityIdentifier("previousDay")
                Spacer(minLength: 0)
                Button(action: session.returnToToday) {
                    Text(session.dateTitle).font(.system(size: 13)).frame(height: 28).contentShape(Rectangle())
                }.accessibilityLabel(session.dateTitle + "，点击返回今天").accessibilityIdentifier("selectedDate")
                Spacer(minLength: 0)
                Button { session.navigate(days: 1) } label: {
                    Image(systemName: "chevron.right").frame(width: 28, height: 28).contentShape(Rectangle())
                }.accessibilityLabel("后一天").accessibilityIdentifier("nextDay")
            }.buttonStyle(.plain).padding(.horizontal, 12).padding(.bottom, 5)
            Divider()
            if let message = store.storageError {
                VStack(alignment: .leading, spacing: 5) {
                    Text(message).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                    if store.isReadOnly { Button("重试读取", action: store.reload).font(.caption) }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if !session.pinnedTasks.isEmpty {
                            HStack {
                                Image(systemName: "pin.fill").foregroundStyle(Color.taskAccent)
                                Text("当前专注 · \(session.pinnedTasks.count)")
                                Spacer()
                            }.font(.caption).padding(.horizontal, 12).padding(.vertical, 8)
                                .accessibilityElement(children: .combine).accessibilityIdentifier("focusSection")
                            ForEach(session.pinnedTasks) { task in
                                TaskRow(taskID: task.id, store: store, session: session).id(task.id)
                            }
                        }
                        if session.pendingTasks.isEmpty && session.completedTasks.isEmpty && session.unknownCompletedTasks.isEmpty {
                            Text(session.selectedDate == session.today ? "今天还没有待办" : "这一天没有任务")
                                .font(.caption).foregroundStyle(.secondary).padding(.vertical, 12)
                        }
                        ForEach(store.orderedGroups) { group in
                            groupHeader(group)
                            if !store.collapsedGroupIDs.contains(group.id) {
                                let tasks = session.tasks(in: group.id)
                                if tasks.isEmpty {
                                    Text("暂无待办").font(.caption2).foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 27).padding(.bottom, 6)
                                }
                                ForEach(tasks) { task in
                                    TaskRow(taskID: task.id, store: store, session: session).id(task.id)
                                }
                            }
                        }
                        if !session.completedTasks.isEmpty {
                            foldHeader("已完成 · \(session.completedTasks.count)", expanded: $session.completedExpanded, id: "completedSection")
                            if session.completedExpanded {
                                ForEach(session.completedTasks) { task in
                                    TaskRow(taskID: task.id, store: store, session: session).id(task.id)
                                }
                            }
                        }
                        if !session.unknownCompletedTasks.isEmpty {
                            foldHeader("旧记录 · 日期未知（\(session.unknownCompletedTasks.count)）", expanded: $session.unknownExpanded, id: "unknownSection")
                            if session.unknownExpanded {
                                ForEach(session.unknownCompletedTasks) { task in
                                    TaskRow(taskID: task.id, store: store, session: session).id(task.id)
                                }
                            }
                        }
                    }.padding(.vertical, 4)
                }
                .onChange(of: session.draft?.id) { _, _ in
                    if case .existing(let id) = session.draft?.target {
                        DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
                    }
                }
                .onChange(of: session.selectedDate) { _, _ in proxy.scrollTo(session.pendingTasks.first?.id, anchor: .top) }
            }
            if session.canAdd {
                Divider()
                if let draft = session.draft, draft.target == .new {
                    TaskDraftView(session: session).id(draft.id).padding(12)
                } else {
                    Button(action: session.beginNew) {
                        Label("添加任务", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).padding(.vertical, 13).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(store.isReadOnly)
                        .accessibilityIdentifier("addTask").accessibilityLabel("添加任务")
                }
            }
        }
    }
    private func groupHeader(_ group: TaskGroup) -> some View {
        let expanded = !store.collapsedGroupIDs.contains(group.id)
        return Button {
            guard session.finishForClose() else { return }
            store.setGroupExpanded(group.id, expanded: !expanded)
        } label: {
            HStack(spacing: 6) {
                Circle().fill(Color(groupHex: group.color)).frame(width: 8, height: 8)
                Text(group.name).lineLimit(1)
                Text("· \(session.tasks(in: group.id).count)").foregroundStyle(.secondary)
                Spacer()
                Image(systemName: expanded ? "chevron.up" : "chevron.down").foregroundStyle(.secondary)
            }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 8).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("\(group.name)，剩余 \(session.tasks(in: group.id).count) 项，\(expanded ? "展开" : "收起")")
            .accessibilityIdentifier("groupSection-\(group.id)")
    }
    private func foldHeader(_ title: String, expanded: Binding<Bool>, id: String) -> some View {
        Button { expanded.wrappedValue.toggle() } label: {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Image(systemName: expanded.wrappedValue ? "chevron.up" : "chevron.down").font(.caption2)
            }.foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 9).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityIdentifier(id)
    }
}

private struct TaskRow: View {
    let taskID: UUID
    @ObservedObject var store: TaskStore
    @ObservedObject var session: TaskSession
    @State private var isHovered = false

    var body: some View {
        // Lazy rows can retain their identity when moving between sections.
        // Resolve the current record instead of keeping the pre-toggle value.
        if let task = store.tasks.first(where: { $0.id == taskID }) {
            row(task)
        }
    }

    private func row(_ task: TodoTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if session.draft?.target == .existing(task.id), let draft = session.draft {
                TaskDraftView(session: session).id(draft.id)
            } else {
                HStack(alignment: .top, spacing: 6) {
                    Button { session.toggle(task) } label: {
                        Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18)).foregroundStyle(task.isCompleted ? Color.taskAccent : Color.secondary)
                    }
                    .buttonStyle(.plain).padding(.top, 1).disabled(!session.canToggle(task))
                    .accessibilityLabel(task.isCompleted ? "恢复任务：\(task.title)" : "完成任务：\(task.title)")
                    .accessibilityIdentifier("toggle-\(task.id)")
                    if task.isPinned && session.selectedDate == session.today {
                        Circle().fill(Color(groupHex: store.group(for: task.groupID).color)).frame(width: 6, height: 6)
                            .padding(.top, 6).help(store.group(for: task.groupID).name)
                    }
                    Button { session.beginEditing(task) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(task.title).font(.system(size: 13)).multilineTextAlignment(.leading)
                                .strikethrough(task.isCompleted).foregroundStyle(task.isCompleted ? .secondary : .primary)
                                .fixedSize(horizontal: false, vertical: true)

                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(!session.canEdit(task)).accessibilityLabel("编辑任务：\(task.title)")
                    .accessibilityIdentifier("title-\(task.id)")
                    if let note = session.annotation(task) {
                        Text(note).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                            .frame(maxWidth: 82, alignment: .trailing).help(note).padding(.top, 3)
                    }
                    HStack(spacing: 3) {
                        Button { session.togglePin(task) } label: {
                            Image(systemName: task.isPinned ? "pin.fill" : "pin").frame(width: 18, height: 20).contentShape(Rectangle())
                        }.foregroundStyle(task.isPinned ? Color.taskAccent : Color.secondary)
                            .opacity(session.canPin(task) && (isHovered || task.isPinned) ? 1 : 0)
                            .allowsHitTesting(session.canPin(task)).disabled(!session.canPin(task))
                            .accessibilityHidden(!session.canPin(task))
                            .help(task.isPinned ? "取消置顶" : "置顶到当前专注")
                            .accessibilityLabel(task.isPinned ? "取消置顶：\(task.title)" : "置顶：\(task.title)")
                            .accessibilityIdentifier("pin-\(task.id)")
                        Button { session.requestDeletion(task) } label: {
                            Image(systemName: "trash").frame(width: 18, height: 20).contentShape(Rectangle())
                        }.foregroundStyle(.secondary)
                            .opacity(session.canEdit(task) && (isHovered || session.pendingDeletion == task.id) ? 1 : 0)
                            .allowsHitTesting(session.canEdit(task)).disabled(!session.canEdit(task))
                            .accessibilityHidden(!session.canEdit(task))
                            .help("删除任务").accessibilityLabel("删除任务：\(task.title)")
                            .accessibilityIdentifier("delete-\(task.id)")
                    }.buttonStyle(.borderless)

                }
            }
            if session.pendingDeletion == task.id {
                HStack {
                    Text("删除此任务？").font(.caption)
                    Spacer()
                    Button("取消", action: session.cancelDeletion)
                    Button("删除", role: .destructive, action: session.confirmDeletion)
                        .accessibilityIdentifier("confirmDelete")
                }.controlSize(.small)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .contentShape(Rectangle())
        .background(RowHoverObserver { isHovered = $0 }.id(taskID))
        .disabled(session.store.isReadOnly)
    }
}

private struct TaskDraftView: View {
    @ObservedObject var session: TaskSession

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            InlineTaskEditor(text: Binding(get: { session.draft?.text ?? "" }, set: session.updateText),
                             onCommit: { session.commit() }, onCancel: session.cancel)
                .frame(height: 48)
            HStack {
                Picker("分类", selection: Binding(get: { session.draft?.groupID ?? TaskGroup.uncategorizedID }, set: session.updateGroup)) {
                    ForEach(session.store.orderedGroups) { group in
                        Label { Text(group.name) } icon: { Circle().fill(Color(groupHex: group.color)).frame(width: 6, height: 6) }.tag(group.id)
                    }
                }.labelsHidden().pickerStyle(.menu).frame(maxWidth: 145).accessibilityIdentifier("taskGroupPicker")
                Spacer()
            }.controlSize(.small)
            HStack {
                Text(session.validationMessage ?? "Enter 保存 · Esc 取消")
                    .font(.caption2).foregroundStyle(session.validationMessage == nil ? Color.secondary : Color.red)
                Spacer()
                Button("取消", action: session.cancel).accessibilityIdentifier("cancelEdit")
                Button("保存") { session.commit() }.accessibilityIdentifier("saveTask")
            }.controlSize(.small)
        }
    }
}
