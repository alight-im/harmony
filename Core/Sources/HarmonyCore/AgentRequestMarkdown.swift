import AI
import Foundation
import Logging
import ModelBoard

/// Renders one model request as Markdown: everything a reply sends to the
/// provider, for a context export session (docs/DATA.md, Context export).
///
/// The instructions and every text appear in full; images, audio, video and
/// files appear by type and byte size rather than their bytes, so the file
/// stays readable. Reasoning blocks appear with their text and note their
/// signature and its source when present, since the signature is opaque
/// provider data.
public enum AgentRequestMarkdown {
  /// The request as a Markdown document, `round` the model round it belongs
  /// to inside its reply.
  public static func render(_ request: AI.Request, round: Int) -> String {
    var lines: [String] = []
    lines.append("# Model request — round \(round)")
    lines.append("")
    lines.append("- model: \(identity(request))")
    if let effort = request.reasoningEffort { lines.append("- reasoning effort: \(effort)") }
    if let tokens = request.maxTokens { lines.append("- maximum output tokens: \(tokens)") }
    if let key = request.caching?.key { lines.append("- cache key: \(key)") }
    if let caching = request.caching {
      lines.append("- caching: lifetime \(caching.lifetime), breakpoints \(caching.breakpoints.map { "\($0)" }.sorted().joined(separator: ", "))")
    } else {
      lines.append("- caching: off")
    }
    if let choice = request.toolChoice { lines.append("- tool choice: \(choice)") }
    lines.append("")

    lines.append("## Instructions")
    lines.append("")
    if let instructions = request.instructions {
      lines.append(instructions)
    } else {
      lines.append("*(none)*")
    }
    lines.append("")

    lines.append("## Tools")
    lines.append("")
    if request.tools.isEmpty {
      lines.append("*(none)*")
    } else {
      for tool in request.tools {
        lines.append("### `\(tool.name)`")
        lines.append("")
        lines.append(tool.description)
        lines.append("")
        lines.append("```json")
        lines.append(json(tool.inputSchema.json))
        lines.append("```")
        lines.append("")
      }
    }

    lines.append("## Messages")
    lines.append("")
    for (index, message) in request.messages.enumerated() {
      switch message {
      case .user(let parts):
        lines.append("### \(index + 1). User")
        lines.append("")
        for part in parts { lines.append(renderInput(part)) }
      case .assistant(let output):
        lines.append("### \(index + 1). Assistant")
        lines.append("")
        for part in output { lines.append(renderOutput(part)) }
      case .toolResults(let results):
        lines.append("### \(index + 1). Tool results")
        lines.append("")
        for result in results {
          lines.append("**Result `\(result.id)`**")
          lines.append("")
          lines.append("```json")
          lines.append(json(result.output))
          lines.append("```")
          lines.append("")
        }
      }
    }
    return lines.joined(separator: "\n")
  }

  private static func identity(_ request: AI.Request) -> String {
    let identity = request.model.identity
    let variant = identity.variant.map { " \($0)" } ?? ""
    return "\(identity.provider.rawValue) \(identity.family.rawValue) \(identity.version)\(variant)"
  }

  private static func renderInput(_ part: AI.Input) -> String {
    switch part {
    case .text(let text): return text.text + "\n"
    case .image(let image): return "*[image: \(image.mediaType), \(image.data.count) bytes]*\n"
    case .audio(let audio): return "*[audio: \(audio.mediaType), \(audio.data.count) bytes]*\n"
    case .video(let video): return "*[video: \(video.mediaType), \(video.data.count) bytes]*\n"
    case .file(let file): return "*[file: \(file.name) — \(file.mediaType), \(file.data.count) bytes]*\n"
    }
  }

  private static func renderOutput(_ part: AI.Output) -> String {
    switch part {
    case .text(let text): return text.text + "\n"
    case .image(let image): return "*[image: \(image.mediaType), \(image.data.count) bytes]*\n"
    case .audio(let audio): return "*[audio: \(audio.mediaType), \(audio.data.count) bytes]*\n"
    case .object(let object):
      return "```json\n\(json(object))\n```\n"
    case .call(let call):
      return "**Call `\(call.name)` (`\(call.id)`)**\n\n```json\n\(json(call.input))\n```\n"
    case .reasoning(let reasoning):
      var head = "**Reasoning**"
      if let signature = reasoning.signature {
        let source = reasoning.source.map { " from \($0.rawValue)" } ?? ""
        head += " — signed\(source), \(signature.count) characters"
      }
      return "\(head)\n\n> " + reasoning.text.replacingOccurrences(of: "\n", with: "\n> ") + "\n"
    }
  }

  /// The value as pretty-printed JSON with sorted keys; its compact encoding
  /// when pretty-printing fails (a value that is not an object or array
  /// pretty-prints only inside one).
  private static func json(_ value: JSONValue) -> String {
    do {
      let data = try value.encoded()
      let parsed = try JSONSerialization.jsonObject(with: data)
      let pretty = try JSONSerialization.data(withJSONObject: parsed, options: [.prettyPrinted, .sortedKeys])
      return String(decoding: pretty, as: UTF8.self)
    } catch {
      let logger = Logger(label: "harmony.agent-request")
      logger.debug("a value was not pretty-printed", metadata: ["error": "\(error.localizedDescription)"])
      do {
        return String(decoding: try value.encoded(), as: UTF8.self)
      } catch {
        logger.warning("a value did not encode as JSON", metadata: ["error": "\(error.localizedDescription)"])
        return "\(value)"
      }
    }
  }
}
