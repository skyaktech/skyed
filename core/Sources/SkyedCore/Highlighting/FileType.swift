/// The languages Skyed highlights.
public enum FileType: String, CaseIterable, Sendable {
  case json, javascript, typescript, rust, markdown, html, toml, yaml

  /// Nil if Skyed has no highlighting for it. The extension comes without its dot.
  public init?(fileExtension: String) {
    switch fileExtension.lowercased() {
    case "json": self = .json
    case "js", "mjs", "cjs": self = .javascript
    case "ts", "mts", "cts": self = .typescript
    case "rs": self = .rust
    case "md", "markdown": self = .markdown
    case "html", "htm": self = .html
    case "toml": self = .toml
    case "yaml", "yml": self = .yaml
    default: return nil
    }
  }
}
