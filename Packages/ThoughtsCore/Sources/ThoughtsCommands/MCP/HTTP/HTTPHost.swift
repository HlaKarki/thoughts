import Foundation
import MCP
import NIOCore
import NIOHTTP1
import NIOPosix
import ThoughtsCore

struct HTTPHost: Sendable {
  static let defaultPort = 7391
  static let path = "/mcp"
  private static let address = "127.0.0.1"
  private static let sweepInterval = Duration.seconds(60)

  private typealias Client = NIOAsyncChannel<
    HTTPServerRequestPart, HTTPPart<HTTPResponseHead, ByteBuffer>
  >
  private typealias Writer = NIOAsyncChannelOutboundWriter<HTTPPart<HTTPResponseHead, ByteBuffer>>

  private let listener: NIOAsyncChannel<Client, Never>
  private let validator: LocalRequestValidator
  private let sessions: SessionTable

  var port: Int { validator.port }
  var url: String { "http://\(Self.address):\(port)\(Self.path)" }

  static func bind(
    port: Int, token: String, server: ThoughtsMCPServer,
    bodyLimit: Int = LocalRequestValidator.bodyLimit
  ) async throws -> HTTPHost {
    let listener: NIOAsyncChannel<Client, Never>
    do {
      listener = try await ServerBootstrap(group: .singletonMultiThreadedEventLoopGroup)
        .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
        .bind(host: address, port: port) { channel in
          channel.eventLoop.makeCompletedFuture {
            try channel.pipeline.syncOperations.configureHTTPServerPipeline(
              withPipeliningAssistance: false)
            try channel.pipeline.syncOperations.addHandler(ResponsePartHandler())
            return try Client(wrappingChannelSynchronously: channel)
          }
        }
    } catch let error as IOError where error.errnoCode == EADDRINUSE {
      throw ThoughtsError.io("Port \(port) is already in use")
    } catch {
      throw ThoughtsError.io("Port \(port) can't be opened: \(error.localizedDescription)")
    }
    let bound = listener.channel.localAddress?.port ?? port
    return HTTPHost(
      listener: listener,
      validator: LocalRequestValidator(port: bound, token: token, bodyLimit: bodyLimit),
      sessions: SessionTable(server: server))
  }

  func run() async throws {
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask {
        while !Task.isCancelled {
          try await Task.sleep(for: Self.sweepInterval)
          await sessions.closeIdle()
        }
      }
      group.addTask { try await accept() }
      try await group.next()
      group.cancelAll()
    }
  }

  private func accept() async throws {
    try await listener.executeThenClose { clients in
      try await withThrowingDiscardingTaskGroup { group in
        for try await client in clients {
          group.addTask { try? await serve(client) }
        }
      }
    }
  }

  private func serve(_ client: Client) async throws {
    try await client.executeThenClose { inbound, outbound in
      var parts = inbound.makeAsyncIterator()
      while let part = try await parts.next() {
        guard case .head(let head) = part else { continue }
        if let refusal = validator.refusal(of: Self.request(head, body: nil)) {
          return try await Self.write(refusal, to: outbound, of: client, closing: true)
        }
        var body = ByteBuffer()
        reading: while let part = try await parts.next() {
          switch part {
          case .body(var chunk):
            guard body.readableBytes + chunk.readableBytes <= validator.bodyLimit else {
              return try await Self.write(
                LocalRequestValidator.tooLarge, to: outbound, of: client, closing: true)
            }
            body.writeBuffer(&chunk)
          case .end: break reading
          case .head: return
          }
        }
        let request = Self.request(head, body: Data(body.readableBytesView))
        let response = await respond(to: request)
        try await Self.write(response, to: outbound, of: client, closing: !head.isKeepAlive)
        if !head.isKeepAlive { return }
      }
    }
  }

  private func respond(to request: HTTPRequest) async -> HTTPResponse {
    guard request.path == Self.path else {
      return .error(statusCode: 404, .invalidRequest("Not found"))
    }
    return await sessions.response(to: request)
  }

  private static func request(_ head: HTTPRequestHead, body: Data?) -> HTTPRequest {
    var headers: [String: String] = [:]
    for (name, value) in head.headers {
      let key = name.lowercased()
      headers[key] = headers[key].map { $0 + ", " + value } ?? value
    }
    let path = head.uri.split(separator: "?", maxSplits: 1).first.map(String.init)
    return HTTPRequest(method: head.method.rawValue, headers: headers, body: body, path: path)
  }

  private static func write(
    _ response: HTTPResponse, to outbound: Writer, of client: Client, closing: Bool
  ) async throws {
    var head = HTTPResponseHead(
      version: .http1_1, status: HTTPResponseStatus(statusCode: response.statusCode))
    for (name, value) in response.headers { head.headers.add(name: name, value: value) }
    if closing { head.headers.replaceOrAdd(name: "Connection", value: "close") }
    if case .stream(let stream, _) = response {
      try await outbound.write(.head(head))
      try await pump(stream, to: outbound, until: client.channel.closeFuture)
    } else {
      let body = response.bodyData ?? Data()
      head.headers.replaceOrAdd(name: "Content-Length", value: String(body.count))
      try await outbound.write(.head(head))
      if !body.isEmpty { try await outbound.write(.body(ByteBuffer(bytes: body))) }
    }
    try await outbound.write(.end(nil))
  }

  private static func pump(
    _ stream: AsyncThrowingStream<Data, any Error>, to outbound: Writer,
    until closed: EventLoopFuture<Void>
  ) async throws {
    let pumping = Task {
      for try await chunk in stream {
        try await outbound.write(.body(ByteBuffer(bytes: chunk)))
      }
    }
    closed.whenComplete { _ in pumping.cancel() }
    try await withTaskCancellationHandler {
      try await pumping.value
    } onCancel: {
      pumping.cancel()
    }
  }
}

private final class ResponsePartHandler: ChannelOutboundHandler {
  typealias OutboundIn = HTTPPart<HTTPResponseHead, ByteBuffer>
  typealias OutboundOut = HTTPServerResponsePart

  func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
    let part: HTTPServerResponsePart
    switch unwrapOutboundIn(data) {
    case .head(let head): part = .head(head)
    case .body(let buffer): part = .body(.byteBuffer(buffer))
    case .end(let trailers): part = .end(trailers)
    }
    context.write(wrapOutboundOut(part), promise: promise)
  }
}
