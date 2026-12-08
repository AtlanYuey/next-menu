import SwiftUI
import UIKit

extension ProviderPreset {
    /// Brand icon in ProviderIcons.xcassets (Lobe Icons, MIT). Custom
    /// endpoints and Apple's models use a symbol instead.
    var iconAsset: String? {
        switch self {
        case .appleOnDevice, .applePrivateCloud, .customOpenAI, .customAnthropic: nil
        case .qwenIntl: "provider-qwen"
        case .moonshotIntl: "provider-moonshot"
        default: "provider-" + rawValue
        }
    }
}

struct ProviderIcon: View {
    var preset: ProviderPreset
    var size: CGFloat = 30

    var body: some View {
        Group {
            if let asset = preset.iconAsset {
                Image(asset)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.12)
            } else if preset.style.isApple {
                Image(systemName: Self.appleSymbol)
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.18)
                    .foregroundStyle(LinearGradient(colors: [.orange, .pink, .purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                Image(systemName: "slider.horizontal.3")
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.2)
                    .foregroundStyle(.blue)
            }
        }
        .frame(width: size, height: size)
        .background(.white, in: .rect(cornerRadius: size * 0.26))
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.26).strokeBorder(.black.opacity(0.08), lineWidth: 0.5)
        }
        .accessibilityHidden(true)
    }

    private static let appleSymbol = UIImage(systemName: "apple.intelligence") == nil ? "sparkles" : "apple.intelligence"
}

/// The notice the bundled brand icons are distributed under.
struct IconLicenseView: View {
    private var text: String {
        Bundle.main.url(forResource: "ProviderIcons-LICENSE", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("服务商图标来自 Lobe Icons，按下面的 MIT 许可使用。商标归各自公司所有，不代表与这些公司有合作。图标都打包在 App 里，不会联网加载。")
                Text(text)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
            .padding()
        }
        .navigationTitle("图标许可")
        .navigationBarTitleDisplayMode(.inline)
    }
}
