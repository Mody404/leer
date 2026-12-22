import Foundation

public enum ServerError: Error, Equatable { case invalid, noServer }

/// The address of a Leer server, as its owner would type it.
public enum Server {
    /// "libros.example.org/leer/" → "https://libros.example.org"
    public static func normalize(_ typed: String) throws -> URL {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { throw ServerError.invalid }
        let full = text.contains("://") ? text : "https://" + text
        guard let parts = URLComponents(string: full), let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host, !host.isEmpty, parts.user == nil else { throw ServerError.invalid }
        var out = URLComponents()
        out.scheme = scheme
        out.host = host.lowercased()
        out.port = parts.port
        guard let url = out.url else { throw ServerError.invalid }
        return url
    }

    /// Names what is kept on this device for one person of one server. User numbers repeat between servers.
    public static func owner(server: URL, userId: Int) -> String {
        let host = (server.host ?? "") + (server.port.map { "-\($0)" } ?? "")
        return "\(host)-\(userId)"
    }
}
