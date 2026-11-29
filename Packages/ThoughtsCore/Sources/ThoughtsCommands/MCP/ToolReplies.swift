import Foundation
import MCP
import ThoughtsCore

struct AgentThought: Codable {
  static let textLimit = 2000

  var record: ThoughtRecord
  var truncated: Bool?
  var imageMatch: String?
  var imageText: String?
  var imageTextPending: Bool?

  enum CodingKeys: String, CodingKey {
    case truncated
    case imageMatch = "image_match"
    case imageText = "image_text"
    case imageTextPending = "image_text_pending"
  }

  init(_ record: ThoughtRecord) {
    self.record = record
  }

  init(from decoder: any Decoder) throws {
    record = try ThoughtRecord(from: decoder)
    let container = try decoder.container(keyedBy: CodingKeys.self)
    truncated = try container.decodeIfPresent(Bool.self, forKey: .truncated)
    imageMatch = try container.decodeIfPresent(String.self, forKey: .imageMatch)
    imageText = try container.decodeIfPresent(String.self, forKey: .imageText)
    imageTextPending = try container.decodeIfPresent(Bool.self, forKey: .imageTextPending)
  }

  func encode(to encoder: any Encoder) throws {
    try record.encode(to: encoder)
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encodeIfPresent(truncated, forKey: .truncated)
    try container.encodeIfPresent(imageMatch, forKey: .imageMatch)
    try container.encodeIfPresent(imageText, forKey: .imageText)
    try container.encodeIfPresent(imageTextPending, forKey: .imageTextPending)
  }

  var shortened: AgentThought {
    var copy = self
    copy.record.text = record.text.map { String($0.prefix(Self.textLimit)) }
    copy.record.note = record.note.map { String($0.prefix(Self.textLimit)) }
    if copy.record.text != record.text || copy.record.note != record.note { copy.truncated = true }
    return copy
  }
}

struct PageReply: Codable {
  let thoughts: [AgentThought]
  let total: Int
  let nextCursor: String?
  let unreadable: [String]
  var pendingImages: Int?

  enum CodingKeys: String, CodingKey {
    case thoughts, total, unreadable
    case nextCursor = "next_cursor"
    case pendingImages = "pending_images"
  }

  init(
    _ page: ThoughtPage, store: ThoughtStore, excerpts: [ThoughtID: String] = [:],
    pendingImages: Int? = nil
  ) {
    thoughts = page.thoughts.map { thought in
      var agent = AgentThought(ThoughtRecord(thought, store: store))
      agent.imageMatch = excerpts[thought.id]
      return agent.shortened
    }
    total = page.total
    nextCursor = page.nextCursor
    unreadable = page.unreadable
    self.pendingImages = pendingImages
  }
}

struct PathReply: Codable { let path: String }

struct DeleteReply: Codable {
  let id: String
  let trashed: [String]
}

struct ClearReply: Codable { let cleared: [String] }

struct ToolReply {
  let text: String
  let structured: Value
  var image: Data?

  init(_ value: some Encodable, image: Data? = nil) throws {
    text = try Output.json(value, pretty: false)
    structured = Self.value(try JSONSerialization.jsonObject(with: Data(text.utf8)))
    self.image = image
  }

  var result: CallTool.Result {
    var content: [Tool.Content] = [.text(text: text, annotations: nil, _meta: nil)]
    if let image {
      content.append(
        .image(
          data: image.base64EncodedString(), mimeType: "image/jpeg", annotations: nil, _meta: nil))
    }
    return CallTool.Result(content: content, structuredContent: Optional.some(structured))
  }

  private static func value(_ json: Any) -> Value {
    switch json {
    case let text as String: .string(text)
    case let number as NSNumber where CFGetTypeID(number) == CFBooleanGetTypeID():
      .bool(number.boolValue)
    case let number as NSNumber: .int(number.intValue)
    case let items as [Any]: .array(items.map(value))
    case let fields as [String: Any]: .object(fields.mapValues(value))
    default: .null
    }
  }
}
