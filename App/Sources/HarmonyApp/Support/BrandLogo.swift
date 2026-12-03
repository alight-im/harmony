import HarmonyCore
import SwiftUI

/// A company's or model family's official logo, from LobeHub's icon set
/// (MIT), bundled as `logo-<name>-light.png` and `logo-<name>-dark.png`.
struct BrandLogo: View {
  /// The logo's name in the set, such as `openai` or `claude-color`.
  let name: String
  var size: CGFloat = 32

  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    Image("logo-\(name)-\(colorScheme == .dark ? "dark" : "light")", bundle: .module)
      .resizable()
      .interpolation(.high)
      .scaledToFit()
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }

  /// The logo of a model family, by the name the catalog shows for it
  /// (`namespace`); nil for a family without one.
  static func name(forFamily family: String) -> String? {
    switch family.lowercased() {
    case "gpt", "o-series": "openai"
    case "claude": "claude-color"
    case "gemini": "gemini-color"
    case "gemma": "gemma-color"
    case "deepseek": "deepseek-color"
    case "ernie": "wenxin-color"
    case "glm": "zai"
    case "hunyuan": "hunyuan-color"
    case "kimi": "kimi-color"
    case "ling": "ling-color"
    case "longcat": "longcat-color"
    case "minimax", "minimax m": "minimax-color"
    case "nemotron": "nvidia-color"
    case "qwen": "qwen-color"
    case "seed", "ui-tars": "bytedance-color"
    case "step": "stepfun-color"
    case "mimo": "xiaomimimo"
    default: nil
    }
  }

  /// The logo of a login provider.
  static func name(for provider: ModelLoginProvider) -> String {
    switch provider {
    case .openai: "openai"
    case .claude: "claude-color"
    case .nvidiaNIM: "nvidia-color"
    case .openRouter: "openrouter-color"
    // No Devin logo yet: ProviderLoginMark draws a symbol instead.
    case .devin: "devin"
    }
  }
}
