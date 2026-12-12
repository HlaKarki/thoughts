import ArgumentParser
import Foundation
import MCP

struct ToolArguments {
  let values: [String: Value]

  init(_ values: [String: Value], for tool: Tool) throws {
    let known = tool.inputSchema.objectValue?["properties"]?.objectValue.map { Set($0.keys) } ?? []
    let unknown = values.keys.filter { !known.contains($0) }.sorted()
    guard unknown.isEmpty else {
      let names = known.isEmpty ? "no arguments" : known.sorted().joined(separator: ", ")
      throw ValidationError(
        "\(tool.name) has no argument \(unknown.joined(separator: ", ")). It takes \(names)")
    }
    self.values = values
  }

  func requiredString(_ key: String) throws -> String {
    guard let value = try optionalString(key) else {
      throw ValidationError("Missing argument \(key)")
    }
    return value
  }

  func optionalString(_ key: String) throws -> String? {
    switch values[key] {
    case nil, .null: return nil
    case .string(let text): return text
    case .data(let mimeType, let data) where key == "image_data":
      return data.dataURLEncoded(mimeType: mimeType)
    case .data: throw ValidationError("Argument \(key) can't be a data: link")
    default: throw ValidationError("Argument \(key) must be a string")
    }
  }

  func optionalBool(_ key: String) throws -> Bool? {
    guard let value = values[key], !value.isNull else { return nil }
    guard let bool = value.boolValue else {
      throw ValidationError("Argument \(key) must be true or false")
    }
    return bool
  }

  func optionalStrings(_ key: String) throws -> [String] {
    switch values[key] {
    case nil, .null: return []
    case .array(let items):
      return try items.map {
        guard let text = $0.stringValue else {
          throw ValidationError("Argument \(key) must be a list of strings")
        }
        return text
      }
    default: throw ValidationError("Argument \(key) must be a list of strings")
    }
  }

  func page() throws -> PageRequest {
    var limit = PageRequest.mcpDefault
    if let value = values["limit"], !value.isNull {
      guard let number = value.intValue, PageRequest.mcpLimits.contains(number) else {
        throw ValidationError("Argument limit must be a number from 1 to 100")
      }
      limit = number
    }
    return PageRequest(
      limit: limit,
      cursor: try optionalString("cursor"),
      since: try optionalString("since").map { try DateArgument.parse($0, named: "since") },
      before: try optionalString("before").map { try DateArgument.parse($0, named: "before") })
  }
}
