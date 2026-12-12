import ArgumentParser
import Foundation
import ThoughtsCore

struct AddCommand: EnvironmentCommand {
  static let configuration = CommandConfiguration(
    commandName: "add", abstract: "Add a thought from text, an image or stdin.")

  @Argument(help: "The text of the thought.") var text: [String] = []
  @Option(help: "Add an image file as a screenshot thought.") var image: String?
  @Option(help: "A note for the image.") var note: String?
  @Option(help: "The web page the thought came from.") var url: String?
  @Option(help: "The title of that page.") var title: String?
  @Option(name: .customLong("label"), help: "A label to put on the thought. Repeat for more.")
  var labels: [String] = []
  @Flag(help: "Print JSON.") var json = false

  func execute(in environment: CommandEnvironment) async throws {
    let input = AddInput(
      text: text.isEmpty ? nil : text.joined(separator: " "), imagePath: image, note: note,
      url: url, title: title, labels: labels)
    let (thought, store) = try Self.add(
      input, names: .commandLine, app: "thoughts CLI", in: environment)
    environment.out(
      json ? try Output.json(ThoughtRecord(thought, store: store)) : thought.id.rawValue)
  }

  static func add(
    _ input: AddInput, names: AddInput.Names, app: String, in environment: CommandEnvironment
  ) throws -> (Thought, ThoughtStore) {
    try input.checkLabels()
    let source = Source(
      app: app, url: try input.page(named: names.url),
      title: input.title.flatMap { $0.isEmpty ? nil : $0 })
    let given = [input.text, input.imagePath, input.imageData].compactMap { $0 }
    guard given.count <= 1 else { throw ValidationError("Pass only one of \(names.contents)") }
    var new: NewThought
    if let path = input.imagePath {
      new = NewThought.fromFile(URL(fileURLWithPath: path), source: source, created: Date())
      guard case .image(let image, _) = new.content else {
        throw ValidationError("\(path) is not an image")
      }
      new.content = .image(image, note: input.note ?? "")
    } else if let data = input.imageData {
      let image = try ImageData.decode(data, named: names.imageData)
      new = NewThought(content: .image(image, note: input.note ?? ""), source: source)
    } else {
      guard input.note == nil else { throw ValidationError("\(names.note) needs an image") }
      let body = try input.text ?? environment.stdin() ?? ""
      let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { throw ValidationError("Pass \(names.contents)") }
      new = NewThought(content: .text(trimmed), source: source)
    }
    guard !input.labels.isEmpty else {
      let store = ThoughtStore(folder: try environment.location.resolve())
      return (try store.add(new), store)
    }
    let (store, index, sync) = try environment.open()
    _ = try sync.reconcile(nil)
    let saved = (try? LabelCatalog(location: environment.location).order(for: store.folder)) ?? []
    let known =
      saved
      + (try index.entries(includeCleared: true).flatMap { entry -> [String] in
        guard case .thought(let thought) = entry else { return [] }
        return thought.tags
      })
    new.tags = LabelRules.unique(input.labels.map { LabelRules.canonical($0, among: known) })
    return (try store.add(new), store)
  }
}

struct AddInput {
  struct Names {
    let contents: String
    let imageData: String
    let note: String
    let url: String

    static let commandLine = Names(
      contents: "text, --image or piped text", imageData: "", note: "--note", url: "--url")
    static let tool = Names(
      contents: "text, image_path or image_data", imageData: "image_data", note: "note",
      url: "url")
  }

  var text: String?
  var imagePath: String?
  var imageData: String?
  var note: String?
  var url: String?
  var title: String?
  var labels: [String] = []

  func checkLabels() throws {
    for name in labels {
      if let problem = LabelRules.problem(with: name) {
        throw ValidationError("\(name): \(problem.message)")
      }
    }
  }

  func page(named name: String) throws -> URL? {
    guard let url else { return nil }
    guard let parsed = URL(string: url), let scheme = parsed.scheme?.lowercased(),
      ["http", "https"].contains(scheme), parsed.host?.isEmpty == false
    else { throw ValidationError("\(name) must be an http or https link") }
    return parsed
  }
}
