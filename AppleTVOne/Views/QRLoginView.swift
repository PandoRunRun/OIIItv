import SwiftUI
import CoreImage.CIFilterBuiltins

struct QRLoginView: View {
    @EnvironmentObject private var auth: AuthStore

    @State private var codeData: TvLoginCodeResponse?
    @State private var qrImage: UIImage?
    @State private var statusText: String = "正在生成二维码..."
    @State private var isExpired = false
    @State private var pollTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            AppTheme.canvas.ignoresSafeArea()

            HStack(spacing: 96) {
                VStack(alignment: .leading, spacing: 20) {
                    Text("OIII Music")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.textSecondary)

                    Text("扫码登录账户")
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(.white)

                    Text("使用手机浏览器扫描右侧二维码，登录你的 OIII Music 账户并点击确认授权。")
                        .font(.title3)
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(maxWidth: 460, alignment: .leading)

                    if let userCode = codeData?.userCode {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("配对码")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                            Text(userCode)
                                .font(.system(size: 38, weight: .semibold, design: .monospaced))
                                .tracking(4)
                                .foregroundStyle(.white)
                        }
                        .padding(.top, 16)
                    }

                    Text(statusText)
                        .font(.callout)
                        .foregroundStyle(isExpired ? Color.orange : AppTheme.textSecondary)
                        .padding(.top, 4)

                    if isExpired {
                        Button("刷新二维码") {
                            startFlow()
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .padding(.top, 8)
                    }
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(.white)
                        .frame(width: 340, height: 340)

                    if let qrImage {
                        Image(uiImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 284, height: 284)
                    } else {
                        ProgressView()
                            .tint(.black)
                    }
                }
            }
            .padding(80)
        }
        .onAppear {
            startFlow()
        }
        .onDisappear {
            pollTask?.cancel()
        }
    }

    private func startFlow() {
        pollTask?.cancel()
        isExpired = false
        statusText = "正在生成二维码..."
        qrImage = nil
        codeData = nil

        pollTask = Task {
            do {
                let code = try await APIClient.shared.createTvLoginCode()
                guard !Task.isCancelled else { return }
                codeData = code
                qrImage = generateQRCode(from: code.verifyUrl)
                statusText = "等待手机确认..."

                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    guard !Task.isCancelled else { return }

                    let poll = try await APIClient.shared.pollTvLoginCode(deviceCode: code.deviceCode)
                    if poll.status == "approved",
                       let cookieName = poll.cookieName,
                       let cookieValue = poll.cookieValue,
                       let user = poll.user {
                        auth.saveSession(cookieName: cookieName, cookieValue: cookieValue, user: user)
                        return
                    }
                    if poll.status == "expired" {
                        isExpired = true
                        statusText = "二维码已过期，请刷新"
                        return
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                isExpired = true
                statusText = error.localizedDescription
            }
        }
    }

    private func generateQRCode(from string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
