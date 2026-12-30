(comment) @comment
(string) @string
(interpolation) @none
(escape_sequence) @escape
[(integer) (float)] @number
[(true) (false) (none) (ellipsis)] @constant
(decorator) @attribute
(class_definition name: (identifier) @type)
(type (identifier) @type)
(attribute attribute: (identifier) @property)
(function_definition name: (identifier) @function)
(call function: (identifier) @function)
(call function: (attribute attribute: (identifier) @function))
[
  "and" "as" "assert" "async" "await" "break" "case" "class" "continue" "def" "del" "elif"
  "else" "except" "finally" "for" "from" "global" "if" "import" "in" "is" "lambda" "match"
  "nonlocal" "not" "or" "pass" "raise" "return" "try" "type" "while" "with" "yield"
] @keyword
