import SwiftUI
import UIKit

struct ContentView: View {
    @State private var tapCount = 0
    @State private var useWarmTheme = false

    private var accentColors: [Color] {
        useWarmTheme
            ? [Color.orange, Color.pink]
            : [Color.blue, Color.indigo]
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [accentColors[0].opacity(0.14), accentColors[1].opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: accentColors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 96, height: 96)
                        .shadow(color: accentColors[0].opacity(0.35), radius: 14, y: 8)

                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 44))
                        .foregroundColor(.white)
                }

                VStack(spacing: 10) {
                    Text("云端编译成功！")
                        .font(.title.bold())

                    Text("这是你通过 Windows + GitHub Actions\n免费云端打包并用 LCSign 自签的第一款 iOS App")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                VStack(spacing: 12) {
                    infoRow(title: "设备型号", value: UIDevice.current.model)
                    Divider()
                    infoRow(
                        title: "系统版本",
                        value: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
                    )
                    Divider()
                    infoRow(title: "点击测试", value: "\(tapCount) 次")
                }
                .padding(18)
                .background(Color(UIColor.secondarySystemBackground))
                .cornerRadius(18)
                .padding(.horizontal, 24)

                HStack(spacing: 14) {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                            tapCount += 1
                        }
                    } label: {
                        Label("点我计数", systemImage: "hand.tap.fill")
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                LinearGradient(
                                    colors: accentColors,
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .cornerRadius(14)
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            useWarmTheme.toggle()
                        }
                    } label: {
                        Label("换肤", systemImage: "paintpalette.fill")
                            .font(.headline)
                            .foregroundColor(accentColors[0])
                            .padding(.horizontal, 18)
                            .padding(.vertical, 14)
                            .background(Color(UIColor.secondarySystemBackground))
                            .cornerRadius(14)
                    }
                }
                .padding(.horizontal, 24)

                Spacer()
            }
        }
    }

    private func infoRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
        .font(.subheadline)
    }
}

#Preview {
    ContentView()
}
