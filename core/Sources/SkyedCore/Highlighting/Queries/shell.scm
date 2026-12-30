(comment) @comment
[(string) (raw_string) (ansi_c_string) (heredoc_body) (heredoc_start) (heredoc_end)] @string
(command_substitution) @none
[(variable_name) (simple_expansion) (expansion)] @property
(number) @number
(command_name (word) @function)
(function_definition name: (word) @function)
[
  "case" "declare" "do" "done" "elif" "else" "esac" "export" "fi" "for" "function" "if" "in"
  "local" "readonly" "select" "then" "typeset" "unset" "until" "while"
] @keyword
