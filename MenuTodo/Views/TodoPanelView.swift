import SwiftUI

struct TodoPanelView: View {
    @ObservedObject var store: TaskStore
    @ObservedObject var session: TaskSession
    let showMore: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("待办").font(.headline)
                Text("\(store.tasks.filter { !$0.isCompleted }.count)")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(action: showMore) {
                    Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.borderless).help("更多").accessibilityLabel("更多")
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()

            if let message = store.storageError {
                VStack(alignment: .leading, spacing: 5) {
                    Text(message).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                    if store.isReadOnly { Button("重试读取", action: store.reload).font(.caption) }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }

            if store.tasks.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checklist").font(.system(size: 27, weight: .light)).accessibilityHidden(true)
                    Text(store.isReadOnly ? "暂时无法读取任务" : "暂无任务").font(.callout)
                }
                .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(store.sortedTasks) { task in
                                TaskRow(task: task, session: session).id(task.id)
                                Divider().padding(.leading, 40)
                            }
                        }.padding(.vertical, 4)
                    }
                    .onChange(of: session.draft?.id) { _, _ in
                        if case .existing(let id) = session.draft?.target {
                            DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
                        }
                    }
                }
            }

            Divider()
            if let draft = session.draft, draft.target == .new {
                TaskDraftView(session: session).id(draft.id).padding(12)
            } else {
                Button(action: session.beginNew) {
                    Label("添加任务", systemImage: "plus")
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 13)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(store.isReadOnly)
                .accessibilityIdentifier("addTask").accessibilityLabel("添加任务")
            }
        }
        .frame(width: 320, height: 400)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private struct TaskRow: View {
    let task: TodoTask
    @ObservedObject var session: TaskSession
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if session.draft?.target == .existing(task.id), let draft = session.draft {
                TaskDraftView(session: session).id(draft.id)
            } else {
                HStack(alignment: .top, spacing: 9) {
                    Button { session.toggle(task) } label: {
                        Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18)).foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain).padding(.top, 1)
                    .accessibilityLabel(task.isCompleted ? "恢复任务：\(task.title)" : "完成任务：\(task.title)")
                    .accessibilityIdentifier("toggle-\(task.id)")
                    Button { session.beginEditing(task) } label: {
                        Text(task.title).font(.system(size: 13)).multilineTextAlignment(.leading)
                            .strikethrough(task.isCompleted)
                            .foregroundStyle(task.isCompleted ? .secondary : .primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("编辑任务：\(task.title)")
                    .accessibilityIdentifier("title-\(task.id)")
                    Button { session.requestDeletion(task) } label: {
                        Image(systemName: "trash").frame(width: 20, height: 20).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                    .opacity(isHovered || session.pendingDeletion == task.id ? 1 : 0)
                    .help("删除任务").accessibilityLabel("删除任务：\(task.title)")
                    .accessibilityIdentifier("delete-\(task.id)")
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
        .padding(.horizontal, 12).padding(.vertical, 10)
        .contentShape(Rectangle())
        .background(RowHoverObserver { isHovered = $0 })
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
                Text(session.validationMessage ?? "Enter 保存 · Esc 取消")
                    .font(.caption2).foregroundStyle(session.validationMessage == nil ? Color.secondary : Color.red)
                Spacer()
                Button("取消", action: session.cancel).accessibilityIdentifier("cancelEdit")
                Button("保存") { session.commit() }.accessibilityIdentifier("saveTask")
            }.controlSize(.small)
        }
    }
}
