[(comment) (multiline_comment) (shebang_line)] @comment
[(line_string_literal) (multi_line_string_literal) (raw_string_literal) (regex_literal)] @string
(interpolated_expression) @none
(str_escaped_char) @escape
[(integer_literal) (real_literal) (hex_literal) (oct_literal) (bin_literal)] @number
[(boolean_literal) (nil_literal)] @constant
(type_identifier) @type
(attribute (user_type (type_identifier) @attribute))
(navigation_suffix (simple_identifier) @property)
(function_declaration name: (simple_identifier) @function)
(protocol_function_declaration name: (simple_identifier) @function)
(call_expression . (simple_identifier) @function)
(call_expression . (navigation_expression (navigation_suffix (simple_identifier) @function)))
[
  (catch_keyword) (default_keyword) (throw_keyword) (where_keyword) (throws) (super_expression)
  "actor" "any" "as" "as!" "as?" "associatedtype" "async" "await" "break" "case" "class"
  "continue" "convenience" "deinit" "didSet" "do" (else) "enum" "extension" "fallthrough"
  "fileprivate" "final" "for" "func" "get" "guard" "if" "import" "in" "init" "inout" "internal"
  "is" "lazy" "let" "macro" "mutating" "nonisolated" "open" "operator" "override" "package"
  "private" "protocol" "public" "repeat" "required" "return" "self" "set" "some" "static"
  "struct" "subscript" "switch" "try" "try!" "try?" "typealias" "var" "weak" "while" "willSet"
] @keyword
