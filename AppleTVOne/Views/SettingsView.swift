import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var auth: AuthStore

    var body: some View {
        ZStack {
            AppTheme.canvas.ignoresSafeArea()

            Form {
                Section("解码引擎") {
                    Picker("默认播放引擎", selection: $auth.preferredEngine) {
                        ForEach(PlayerEngineType.allCases) { engine in
                            Text(engine.label).tag(engine)
                        }
                    }
                    Text("原生硬解用于 4K 直连与 HDR 播放；遇异常编码时自动回退至软解。")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                Section("账号") {
                    if let email = auth.currentUser?.email, !email.isEmpty {
                        LabeledContent("当前账号", value: email)
                    } else if let uid = auth.currentUser?.userId {
                        LabeledContent("用户 ID", value: uid)
                    }

                    Button("退出登录", role: .destructive) {
                        auth.signOut()
                    }
                }

                Section("服务端") {
                    LabeledContent("接口地址", value: APIClient.shared.baseURL)
                }
            }
        }
        .navigationTitle("设置")
    }
}
