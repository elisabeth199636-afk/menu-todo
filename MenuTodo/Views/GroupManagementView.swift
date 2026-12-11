import SwiftUI
import AppKit

struct GroupManagementView: View {
    @ObservedObject var store: TaskStore
    @ObservedObject var session: TaskSession
    @State private var isEditing = false
    @State private var editingID: UUID?
    @State private var name = ""
    @State private var color = Color(groupHex: "#8DA9F5")
    @State private var deletionID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("管理分组").font(.headline)
                Spacer()
                Button("完成", action: session.endManagingGroups).disabled(isEditing || deletionID != nil)
                    .accessibilityIdentifier("closeGroupManager")
            }.padding(12)
            Divider()
            if let error = store.storageError { Text(error).font(.caption).foregroundStyle(.red).padding(8) }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(store.orderedGroups) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 7) {
                                Circle().fill(Color(groupHex: group.color)).frame(width: 8, height: 8)
                                Text(group.name).font(.system(size: 13)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                Button { store.moveGroup(id: group.id, offset: -1) } label: { Image(systemName: "chevron.up") }
                                    .disabled(group.id == store.orderedGroups.first?.id).help("上移")
                                    .accessibilityIdentifier("moveGroupUp-\(group.id)")
                                Button { store.moveGroup(id: group.id, offset: 1) } label: { Image(systemName: "chevron.down") }
                                    .disabled(group.id == store.orderedGroups.last?.id).help("下移")
                                    .accessibilityIdentifier("moveGroupDown-\(group.id)")
                                Button { edit(group) } label: { Image(systemName: "pencil") }.help("编辑名称和颜色")
                                    .accessibilityIdentifier("editGroup-\(group.id)")
                                Button { deletionID = group.id } label: { Image(systemName: "trash") }
                                    .disabled(group.isUncategorized).help(group.isUncategorized ? "未分类不可删除" : "删除分组")
                                    .accessibilityIdentifier("deleteGroup-\(group.id)")
                            }.buttonStyle(.borderless).disabled(isEditing || deletionID != nil)
                            if deletionID == group.id {
                                Text("该分组下所有任务将转入「未分类」，任务不会被删除。")
                                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                HStack {
                                    Spacer()
                                    Button("取消") { deletionID = nil }.accessibilityIdentifier("cancelGroupDelete")
                                    Button("删除分组", role: .destructive) {
                                        if store.deleteGroup(id: group.id) { deletionID = nil }
                                    }.accessibilityIdentifier("confirmGroupDelete")
                                }.controlSize(.small)
                            }
                        }.padding(.horizontal, 12).padding(.vertical, 9)
                    }
                }
            }
            Divider()
            if isEditing {
                VStack(spacing: 9) {
                    HStack {
                        InlineTaskEditor(text: $name, onCommit: save, onCancel: cancel,
                                         accessibilityID: "groupNameEditor")
                            .frame(height: 28).disabled(editingID == TaskGroup.uncategorizedID)
                        ColorPicker("分组颜色", selection: $color, supportsOpacity: false).labelsHidden()
                            .accessibilityIdentifier("groupColorPicker")
                    }
                    HStack {
                        Spacer()
                        Button("取消", action: cancel).accessibilityIdentifier("cancelGroupEdit")
                        Button("保存", action: save).accessibilityIdentifier("saveGroup")
                    }.controlSize(.small)
                }.padding(12)
            } else {
                Button { editingID = nil; name = ""; color = Color(groupHex: "#8DA9F5"); isEditing = true } label: {
                    Label("新建分组", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }.buttonStyle(.plain).disabled(deletionID != nil).accessibilityIdentifier("addGroup")
            }
        }
        .onAppear {
            // This app normally stays inactive; the standard color panel must
            // remain visible and sit above the nonactivating todo panel.
            NSColorPanel.shared.hidesOnDeactivate = false
            NSColorPanel.shared.level = .popUpMenu
        }
        .onDisappear { NSColorPanel.shared.close() }
    }
    private func cancel() { NSColorPanel.shared.close(); isEditing = false }
    private func save() {
        if store.saveGroup(id: editingID, name: name, color: color.groupHex) {
            NSColorPanel.shared.close(); isEditing = false
        }
    }
    private func edit(_ group: TaskGroup) {
        editingID = group.id; name = group.name; color = Color(groupHex: group.color); isEditing = true
    }
}

extension Color {
    init(groupHex: String) {
        let value = UInt32(groupHex.dropFirst(), radix: 16) ?? 0x999999
        self.init(.sRGB, red: Double((value >> 16) & 255) / 255,
                  green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255, opacity: 1)
    }
    var groupHex: String {
        let rgb = NSColor(self).usingColorSpace(.sRGB) ?? .gray
        return String(format: "#%02X%02X%02X", Int((rgb.redComponent * 255).rounded()),
                      Int((rgb.greenComponent * 255).rounded()), Int((rgb.blueComponent * 255).rounded()))
    }
    static let taskAccent = Color(groupHex: "#FFD229")
}
