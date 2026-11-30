import Foundation

/// Suggests literal HTTPS hosts from an imported script without executing it.
/// Suggestions are never authorization: the user must review and confirm them.
enum SourceHostSuggestions {
    static func extract(from script: String) -> [String] {
        guard script.utf8.count <= 1_048_576,
              let expression = try? NSRegularExpression(
                pattern: #"(?i)https://([a-z0-9.-]+)(?::([0-9]{1,5}))?"#
              ) else { return [] }
        let range = NSRange(script.startIndex..., in: script)
        var hosts = Set<String>()
        for match in expression.matches(in: script, range: range) {
            guard let hostRange = Range(match.range(at: 1), in: script),
                  let host = try? SourceURLPolicy.host(String(script[hostRange])) else { continue }
            if match.range(at: 2).location != NSNotFound {
                guard let portRange = Range(match.range(at: 2), in: script),
                      Int(script[portRange]) == 443 else { continue }
            }
            hosts.insert(host)
            if hosts.count >= 32 { break }
        }
        return hosts.sorted()
    }
}
