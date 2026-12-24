; TypeScript uses these patterns too, followed by its own.
[(property_identifier) (private_property_identifier)] @property
((identifier) @type (#match? @type "^[A-Z]"))
((identifier) @constant (#match? @constant "^[A-Z][A-Z\\d_]+$"))

(function_declaration name: (identifier) @function)
(function_expression name: (identifier) @function)
(generator_function_declaration name: (identifier) @function)
(generator_function name: (identifier) @function)
(method_definition name: [(property_identifier) (private_property_identifier)] @function)
(variable_declarator
  name: (identifier) @function
  value: [(function_expression) (arrow_function)])
(assignment_expression
  left: [
    (identifier) @function
    (member_expression property: (property_identifier) @function)
  ]
  right: [(function_expression) (arrow_function)])
(pair key: (property_identifier) @function value: [(function_expression) (arrow_function)])
(call_expression
  function: [
    (identifier) @function
    (member_expression property: [(property_identifier) (private_property_identifier)] @function)
  ])

[(string) (template_string) (regex)] @string
(template_substitution) @none
(escape_sequence) @escape
(number) @number
[(true) (false) (null) (undefined)] @constant
[(comment) (html_comment) (hash_bang_line)] @comment

[(this) (super)] @keyword
[
  "as" "async" "await" "break" "case" "catch" "class" "const" "continue" "debugger" "default"
  "delete" "do" "else" "export" "extends" "finally" "for" "from" "function" "get" "if" "import"
  "in" "instanceof" "let" "new" "of" "return" "set" "static" "switch" "target" "throw" "try"
  "typeof" "var" "void" "while" "with" "yield"
] @keyword
(import) @keyword
