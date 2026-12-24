[(field_identifier) (shorthand_field_identifier)] @property
; Rust's own naming rules tell types and constants from variables.
((identifier) @type (#match? @type "^[A-Z]"))
((identifier) @constant (#match? @constant "^[A-Z][A-Z\\d_]+$"))
[(type_identifier) (primitive_type) (lifetime)] @type
(scoped_identifier
  path: (identifier) @type
  (#match? @type "^([iu](8|16|32|64|128|size)|f32|f64|bool|char|str)$"))

(function_item name: (identifier) @function)
(function_signature_item name: (identifier) @function)
(call_expression
  function: [
    (identifier) @function
    (field_expression field: (field_identifier) @function)
  ])
(generic_function
  function: [
    (identifier) @function
    (field_expression field: (field_identifier) @function)
    (scoped_identifier name: (identifier) @function)
  ])
; `Shape::Circle(1)` looks like a call, but the capital says it isn't a function.
(call_expression
  function: (scoped_identifier name: (identifier) @function)
  (#match? @function "^[^A-Z]"))
(macro_invocation macro: (identifier) @function "!" @function)
(macro_definition name: (identifier) @function)
; The parser doesn't look for calls inside a macro.
((token_tree (identifier) @function . (token_tree "(")) (#match? @function "^[^A-Z]"))

[(attribute_item) (inner_attribute_item)] @attribute
[(string_literal) (raw_string_literal) (char_literal)] @string
(escape_sequence) @escape
[(integer_literal) (float_literal)] @number
(boolean_literal) @constant
[(line_comment) (block_comment) (shebang)] @comment

[(self) (super) (crate) (mutable_specifier)] @keyword
[
  "as" "async" "await" "break" "const" "continue" "default" "dyn" "else" "enum" "extern" "fn"
  "for" "gen" "if" "impl" "in" "let" "loop" "macro_rules!" "match" "mod" "move" "pub" "raw" "ref"
  "return" "static" "struct" "trait" "try" "type" "union" "unsafe" "use" "where" "while" "yield"
] @keyword
