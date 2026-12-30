import SwiftUI
import UIKit
import UserNotifications

@main
struct QhandApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @Environment(\.scenePhase) private var phase
    @State private var app = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView(app: app)
                // 全 App 只在这里锁一次深色外观（C4）：页面内的重复声明已清掉，
                // 避免层层 `.preferredColorScheme` 互相覆盖，也让系统「外观」设置在语义上只有一个来源。
                .preferredColorScheme(.dark)
                // 系统控件的 tint 基本都落在中小字号上，用提亮一档的 accentText（C3）
                .tint(Theme.accentText)
        }
        .onChange(of: phase) { _, p in
            app.controller.setForeground(p == .active)
            app.session?.setBackground(p == .background)
            if p == .active { app.hostLive = HostLive.load() }
            // 切到别的应用一会儿（复制个东西）再回来，会话不断：系统给的后台时间里连接保持着
            if p == .background, app.session != nil {
                BackgroundTask.begin()
            } else if p == .active {
                BackgroundTask.end()
            }
        }
    }
}

enum BackgroundTask {
    private static var id: UIBackgroundTaskIdentifier = .invalid

    static func begin() {
        guard id == .invalid else { return }
        id = UIApplication.shared.beginBackgroundTask(withName: "qhand-session") { end() }
    }

    static func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// 远程画面可以锁定方向（跟着对方画面横 / 竖）
    static var orientationLock: UIInterfaceOrientationMask = .all

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Native.initialize()
        return true
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        AppDelegate.orientationLock
    }
}

struct RootView: View {
    @Bindable var app: AppModel

    var body: some View {
        // 首页自己就是一套系统 TabView（「远程」「附近」两档），设置从导航栏右上角齿轮进；
        // 这里只负责全局浮层（toast / 提示 / 设置 sheet / 配对 sheet），不再插手底部栏
        ConnectView(app: app)
            .toasts(app)
            .prompts(app)
            .onOpenURL { url in app.open(url) }
            #if DEBUG
            .task {
                // 开发用：xcrun simctl launch <模拟器> app.qhand.ios -QhandConnect 123456 [-QhandPairing 654321]
                switch UserDefaults.standard.string(forKey: "QhandTab") {
                case "settings": app.showSettings = true
                default: break
                }
                if UserDefaults.standard.bool(forKey: "QhandHostSelfTest") { DebugHost.start() }
                // 开发用：不连接也把会话页摆出来，只看 Dock 摆在哪（截图核对布局用）
                if UserDefaults.standard.bool(forKey: "QhandDockPreview") {
                    try? await Task.sleep(for: .seconds(1.5))
                    app.previewSessionForLayout()
                }
                if let code = UserDefaults.standard.string(forKey: "QhandConnect") {
                    try? await Task.sleep(for: .seconds(1.5))
                    app.connect(code: code, pairing: UserDefaults.standard.string(forKey: "QhandPairing"))
                }
            }
            #endif
            .sheet(isPresented: $app.showSettings) {
                SettingsView(app: app)
            }
            .sheet(item: $app.pairingFor) { req in
                PairingSheet(app: app, request: req)
            }
    }
}
