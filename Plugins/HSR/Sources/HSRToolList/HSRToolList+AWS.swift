import Foundation
import HSRAWSCatalog
import Kten

/// The AWS tools: one per operation and waiter of every service in the
/// pinned models, generated at build time into `AWSTools.kten` by
/// `hsr-aws-codegen tools`. Harmony lists them all; none is hidden.
extension HSRToolList {
  /// Every AWS tool, with the facts discovery answers.
  public static var awsTools: [AWSToolEntry] { awsCatalog.entries }

  /// Why the AWS tools could not be read, nil when they were:
  /// ``plugins()`` throws it, so a broken build shows.
  public static var awsToolsProblem: String? { awsCatalog.problem }

  static let awsCatalog: (entries: [AWSToolEntry], problem: String?) = {
    guard let url = Bundle.module.url(forResource: "AWSTools", withExtension: "kten") else {
      return ([], "AWSTools.kten is missing from the HSRToolList bundle")
    }
    do {
      return (try KtenDecoder().decode([AWSToolEntry].self, from: try Data(contentsOf: url)), nil)
    } catch {
      return ([], "AWSTools.kten could not be read: \(error)")
    }
  }()

  /// The AWS tools as tool-list entries of the `HSRAWS` plugin.
  static let awsListed: [HSRTool] = awsTools.map {
    HSRTool(name: $0.name, plugin: "HSRAWS", header: $0.header, description: $0.description)
  }
}
