import CryptoKit
import Foundation
import MCP

struct LocalRequestValidator: Sendable {
  static let bodyLimit = 32 * 1024 * 1024

  let port: Int
  let token: String
  var bodyLimit = Self.bodyLimit

  func refusal(of request: HTTPRequest) -> HTTPResponse? {
    let hosts = ["127.0.0.1:\(port)", "localhost:\(port)"]
    guard let host = request.header(HTTPHeaderName.host), hosts.contains(host.lowercased()) else {
      return .error(statusCode: 421, .invalidRequest("Wrong Host header"))
    }
    if let origin = request.header(HTTPHeaderName.origin),
      !hosts.contains(where: { "http://" + $0 == origin.lowercased() })
    {
      return .error(statusCode: 403, .invalidRequest("This origin is not allowed"))
    }
    guard let given = bearer(in: request), matches(given) else {
      return .error(
        statusCode: 401, .invalidRequest("Missing or wrong token"),
        extraHeaders: [HTTPHeaderName.wwwAuthenticate: "Bearer"])
    }
    if let length = request.header("Content-Length").flatMap({ Int($0) }), length > bodyLimit {
      return Self.tooLarge
    }
    return nil
  }

  static let tooLarge = HTTPResponse.error(
    statusCode: 413, .invalidRequest("The request is too large"))

  private func bearer(in request: HTTPRequest) -> String? {
    guard let header = request.header(HTTPHeaderName.authorization) else { return nil }
    let parts = header.split(separator: " ", maxSplits: 1)
    guard parts.count == 2, parts[0].lowercased() == "bearer" else { return nil }
    return String(parts[1])
  }

  private func matches(_ given: String) -> Bool {
    SHA256.hash(data: Data(given.utf8)) == SHA256.hash(data: Data(token.utf8))
  }
}
