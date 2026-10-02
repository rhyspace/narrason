import Foundation

/// Service configuration access used by native Apple editors, independently of narration lifecycle.
public struct TerminalConfigurationTransport: Sendable {
    public let serviceURL: URL

    public init(serviceURL: URL) { self.serviceURL = serviceURL }

    public func request(path: String, method: String = "GET", body: Data? = nil,
                        headers: [String: String] = [:]) throws -> URLRequest {
        guard path.hasPrefix("/api/"), !path.contains("\\"),
              let relative = URLComponents(string: path), relative.host == nil,
              relative.scheme == nil, relative.fragment == nil,
              !relative.path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }),
              var destination = URLComponents(url: serviceURL, resolvingAgainstBaseURL: false),
              ["http", "https"].contains(destination.scheme), destination.host != nil,
              destination.user == nil, destination.password == nil,
              ["GET", "PUT", "POST"].contains(method) else { throw URLError(.badURL) }
        let basePath = destination.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        destination.percentEncodedPath = (basePath.isEmpty ? "" : "/" + basePath) + relative.percentEncodedPath
        destination.percentEncodedQuery = relative.percentEncodedQuery
        destination.fragment = nil
        guard let url = destination.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 300)
        request.httpMethod = method
        request.httpBody = body
        for (name, value) in headers where ["content-type", "accept", "range", "if-match", "x-narrason-cloud-voice-deletion"].contains(name.lowercased()) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }
}
