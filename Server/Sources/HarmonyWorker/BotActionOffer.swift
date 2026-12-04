import Foundation
import HarmonyCore
import Kten
import KwiftDB

/// The Chat Bot's `offer_action` tool: shows the person a card that opens
/// one of the app's sheets (``BotAction``). It changes nothing by itself;
/// the card is drawn from the tool call the reply keeps.
enum BotActionOffer {
  struct Input: KtenSchemaProviding {
    var action: String
    var label: String?

    static var ktenSchema: KtenSchema {
      .object(fields: [
        KtenField("action", schema: .string),
        KtenField("label", schema: .string, required: false),
      ])
    }
  }

  static var tool: AgentTool<Input, String> {
    AgentTool(name: BotAction.offerTool) { input in
      guard BotAction(rawValue: input.action) != nil else {
        let known = BotAction.allCases.map(\.rawValue).joined(separator: ", ")
        throw FunctionFailure.refused("unknown action \(input.action); use one of: \(known)")
      }
      return "Shown to the person as a card under your text."
    }
  }
}
