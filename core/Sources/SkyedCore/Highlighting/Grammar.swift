import Foundation
import SwiftTreeSitter
import TreeSitterBash
import TreeSitterCSS
import TreeSitterHTML
import TreeSitterJSON
import TreeSitterJavaScript
import TreeSitterMarkdown
import TreeSitterMarkdownInline
import TreeSitterPython
import TreeSitterRust
import TreeSitterSwift
import TreeSitterTOML
import TreeSitterTypeScript
import TreeSitterYAML

/// How to parse a language, and what to highlight in it. Each is made once, when it is first used.
struct Grammar: Sendable {
  let language: Language
  let query: Query
  let isMarkdownInline: Bool

  static let json = Grammar(tree_sitter_json(), PackageResources.json_scm)
  static let javascript = Grammar(tree_sitter_javascript(), PackageResources.javascript_scm)
  static let typescript = Grammar(
    tree_sitter_typescript(), PackageResources.javascript_scm + PackageResources.typescript_scm)
  static let rust = Grammar(tree_sitter_rust(), PackageResources.rust_scm)
  static let html = Grammar(tree_sitter_html(), PackageResources.html_scm)
  static let toml = Grammar(tree_sitter_toml(), PackageResources.toml_scm)
  static let yaml = Grammar(tree_sitter_yaml(), PackageResources.yaml_scm)
  static let shell = Grammar(tree_sitter_bash(), PackageResources.shell_scm)
  static let python = Grammar(tree_sitter_python(), PackageResources.python_scm)
  static let css = Grammar(tree_sitter_css(), PackageResources.css_scm)
  static let swift = Grammar(tree_sitter_swift(), PackageResources.swift_scm)
  static let markdown = Grammar(tree_sitter_markdown(), PackageResources.markdown_scm)
  static let markdownInline = Grammar(
    tree_sitter_markdown_inline(), PackageResources.markdown_inline_scm, isMarkdownInline: true)

  static func of(_ type: FileType) -> Grammar {
    switch type {
    case .json: json
    case .javascript: javascript
    case .typescript: typescript
    case .rust: rust
    case .markdown: markdown
    case .html: html
    case .toml: toml
    case .yaml: yaml
    case .shell: shell
    case .python: python
    case .css: css
    case .swift: swift
    }
  }

  /// The queries are part of Skyed, so one that doesn't fit its parser fails every test.
  private init(_ parser: OpaquePointer, _ query: [UInt8], isMarkdownInline: Bool = false) {
    language = Language(parser)
    self.isMarkdownInline = isMarkdownInline
    self.query = try! Query(language: language, data: Data(query))
  }
}
