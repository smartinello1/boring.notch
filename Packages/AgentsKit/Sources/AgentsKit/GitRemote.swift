import Foundation

/// Turns a git remote URL into "owner/repo" when it points at github.com.
public func gitHubRepo(fromRemote remote: String) -> String? {
    var r = remote.trimmingCharacters(in: .whitespacesAndNewlines)
    let prefixes = ["https://github.com/", "http://github.com/", "git@github.com:", "ssh://git@github.com/"]
    guard let prefix = prefixes.first(where: { r.hasPrefix($0) }) else { return nil }
    r.removeFirst(prefix.count)
    if r.hasSuffix(".git") { r.removeLast(4) }
    let parts = r.split(separator: "/")
    guard parts.count == 2 else { return nil }
    return "\(parts[0])/\(parts[1])"
}
