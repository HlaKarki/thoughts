import Foundation
import MCP
import ThoughtsCore

struct ThoughtResources {
  static let template = Resource.Template(
    uriTemplate: "thought://{id}", name: "thought", description: "A thought, by its ID.",
    mimeType: markdown)

  private static let markdown = "text/markdown"
  private static let scheme = "thought://"
  private static let titleLimit = 80

  let environment: CommandEnvironment

  static func uri(of id: ThoughtID) -> String {
    scheme + (id.rawValue.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
  }

  static func id(in uri: String) -> ThoughtID? {
    guard uri.hasPrefix(scheme) else { return nil }
    return String(uri.dropFirst(scheme.count)).removingPercentEncoding
      .flatMap(ThoughtID.init(rawValue:))
  }

  func list(cursor: String?) throws -> ListResources.Result {
    let request = PageRequest(limit: PageRequest.mcpDefault, cursor: cursor)
    let page: ThoughtPage
    do {
      page = try ListCommand.thoughts(state: .open, request: request, in: environment).page
    } catch {
      throw MCPError.invalidParams(errorMessage(for: error))
    }
    let resources = page.thoughts.map { thought in
      Resource(
        name: thought.id.rawValue, uri: Self.uri(of: thought.id), title: Self.title(of: thought),
        mimeType: Self.markdown)
    }
    return ListResources.Result(resources: resources, nextCursor: page.nextCursor)
  }

  func find(_ uri: String) throws -> (thought: Thought, store: ThoughtStore) {
    guard let id = Self.id(in: uri) else {
      throw MCPError.invalidParams("\(uri) is not a thought:// link")
    }
    do {
      let (lookup, store, _) = try environment.lookup()
      return (try lookup.find(id.rawValue, allowsPrefix: false), store)
    } catch {
      throw MCPError.serverError(code: -32002, message: errorMessage(for: error))
    }
  }

  func read(_ uri: String) throws -> ReadResource.Result {
    let (thought, store) = try find(uri)
    let text: String
    do {
      text = try String(contentsOf: thought.file, encoding: .utf8)
    } catch {
      throw MCPError.serverError(code: -32002, message: errorMessage(for: error))
    }
    var contents: [Resource.Content] = [.text(text, uri: uri, mimeType: Self.markdown)]
    if let image = store.imageURL(of: thought), let data = ImagePreview.jpeg(of: image) {
      contents.append(.binary(data, uri: uri, mimeType: "image/jpeg"))
    }
    return ReadResource.Result(contents: contents)
  }

  private static func title(of thought: Thought) -> String {
    let body: String
    switch thought.content {
    case .text(let text): body = text
    case .image(_, let note): body = note.isEmpty ? "Screenshot" : note
    }
    let line = body.split(whereSeparator: \.isNewline).first ?? ""
    return String(line.prefix(titleLimit))
  }
}
