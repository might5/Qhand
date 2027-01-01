import SwiftUI
import UIKit

/// 悬浮球浮层能触发的操作：开关和简单项直接做，打不开的页面（文件选择、游戏布局、提示）交回控制器
struct SessionMenuActions {
    var keyboard: () -> Void
    var fit: () -> Void
    /// 「让对方窗口铺满」开 → 关、关 → 开：和 ⌘⇧F、设置页那个开关同一条路
    /// （控制器里的 `toggleFillWindows`，会写回连接默认并立刻告诉对方）
    var fillWindows: () -> Void
    var rotate: (() -> Void)?
    var files: () -> Void
    var tips: () -> Void
    var disconnect: () -> Void
    var minimize: () -> Void
    /// 「重建画面」：让被控端重启采集。要把发命令和过场一起做，所以交给会话控制器，
    /// 不在视图里直接 `session.system(.restartCapture)`
    var rebuildCapture: () -> Void
    /// 只关掉浮层、回到远程画面
    var close: () -> Void
    /// Dock 条上的自定义项（原来单独那块键位面板并进了二级页）：读当前列表、写回并让 Dock 重载
    var dockItems: () -> [DockItem]
    var setDockItems: ([DockItem]) -> Void
}

// ───────────────────────────── 游戏按键 ─────────────────────────────

/// 游戏按键：开关、布局的选用 / 新建 / 重命名 / 复制 / 删除、进编辑器调整
struct GamePage: View {
    let app: AppModel
    let session: RemoteSession
    let edit: (GameLayout) -> Void
    @State private var newSheet = false
    @State private var renaming: GameLayout?
    @State private var name = ""
    @State private var deleting: GameLayout?
    @Environment(\.dismiss) private var dismiss

    private var store: GameStore { app.games }

    /// 单选：交给 `List(selection:)` 的选中态（系统给的勾选 / 高亮），不再自己画 `circle` / `largecircle.fill.circle`
    private var picked: Binding<UUID?> {
        Binding(get: { store.active(session.code)?.id ?? store.pref(session.code).layout },
                set: { v in if let v { store.select(session.code, v) } })
    }

    var body: some View {
        List(selection: picked) {
            Section {
                Toggle(isOn: Binding(get: { store.pref(session.code).enabled }, set: { store.setEnabled(session.code, $0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.t("game_show"))
                        Text(L.t("game_show_desc")).font(.caption).foregroundStyle(Theme.sub)
                    }
                }
            } footer: {
                Text(L.t("game_tip"))
            }
            Section(L.t("game_layouts")) {
                if store.layouts.isEmpty {
                    Text(L.t("game_no_layouts")).foregroundStyle(Theme.sub)
                }
                ForEach(store.layouts) { l in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.name).foregroundStyle(Theme.text)
                        Text("\(l.items.count)").font(.caption).foregroundStyle(Theme.sub)
                    }
                    // 选中态由系统画；行尾的操作收进系统的滑动菜单 / 长按菜单
                    .tag(l.id)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { deleting = l } label: { Label(L.t("delete"), systemImage: "trash") }
                        Button { name = l.name; renaming = l } label: { Label(L.t("rename"), systemImage: "pencil") }
                            .tint(Theme.c3)
                    }
                    .swipeActions(edge: .leading) {
                        Button { edit(l) } label: { Label(L.t("game_edit"), systemImage: "slider.horizontal.3") }
                            .tint(Theme.c3)
                        Button { _ = store.duplicate(l) } label: { Label(L.t("game_duplicate"), systemImage: "plus.square.on.square") }
                            .tint(Theme.sub)
                    }
                    .contextMenu {
                        Button { edit(l) } label: { Label(L.t("game_edit"), systemImage: "slider.horizontal.3") }
                        Button { name = l.name; renaming = l } label: { Label(L.t("rename"), systemImage: "pencil") }
                        Button { _ = store.duplicate(l) } label: { Label(L.t("game_duplicate"), systemImage: "plus.square.on.square") }
                        Button(role: .destructive) { deleting = l } label: { Label(L.t("delete"), systemImage: "trash") }
                    }
                }
                Button { newSheet = true } label: { Label(L.t("game_new"), systemImage: "plus") }
            }
            if let active = store.active(session.code) {
                Section {
                    Button { edit(active) } label: { Label(L.t("game_edit"), systemImage: "slider.horizontal.3") }
                }
            }
        }
        .scrollContentBackground(.hidden)
        // 这里原来垫了一层 Theme.bg 的 55% 半透明底：sheet 的内容视图不该再塞自己的材质
        // （A-07），系统 sheet 的形状、圆角与层级全交给系统。删掉这层，内容直接贴在系统底上。
        .navigationTitle(L.t("menu_game"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        // 这一页是从会话浮层弹出来的 sheet，原来只有下滑手势能关，界面上找不到出口，
        // 用户会以为进来就出不去了（只能划掉后台）。这里补一个明确的“完成”按钮。
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L.t("done")) { dismiss() }.fontWeight(.semibold)
            }
        }
        .contentMargins(.vertical, 0, for: .scrollContent)
        .confirmationDialog(L.t("game_new_title"), isPresented: $newSheet, titleVisibility: .visible) {
            Button(L.t("game_tpl_shooter")) { create(GameTemplates.shooter()) }
            Button(L.t("game_tpl_skills")) { create(GameTemplates.skills()) }
            Button(L.t("game_tpl_arrows")) { create(GameTemplates.arrows()) }
            Button(L.t("game_tpl_blank")) { create(GameTemplates.blank()) }
        }
        .alert(L.t("rename"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(L.t("game_layout_name"), text: $name)
            Button(L.t("save")) {
                if var l = renaming, !name.trimmingCharacters(in: .whitespaces).isEmpty {
                    l.name = name.trimmingCharacters(in: .whitespaces)
                    store.update(l)
                }
                renaming = nil
            }
            Button(L.t("cancel"), role: .cancel) { renaming = nil }
        }
        .confirmationDialog(deleting.map { L.t("game_delete_title", $0.name) } ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button(L.t("delete"), role: .destructive) {
                if let d = deleting { store.delete(d.id) }
                deleting = nil
            }
        }
    }

    private func create(_ l: GameLayout) {
        let added = store.add(l)
        store.select(session.code, added.id)
        if !store.pref(session.code).enabled { store.setEnabled(session.code, true) }
        if l.items.isEmpty { edit(added) }
    }
}
