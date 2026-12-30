[(string_scalar) (single_quote_scalar) (double_quote_scalar) (block_scalar)] @string
(escape_sequence) @escape
[(integer_scalar) (float_scalar)] @number
[(boolean_scalar) (null_scalar) (timestamp_scalar)] @constant
(comment) @comment

; A scalar used as a key takes the property color in both styles of mapping.
[
  (block_mapping_pair key: (flow_node [(plain_scalar) (single_quote_scalar) (double_quote_scalar)] @property))
  (block_mapping_pair key: (block_node (block_scalar) @property))
  (flow_pair key: (flow_node [(plain_scalar) (single_quote_scalar) (double_quote_scalar)] @property))
  ; In {fast, safe} neither key has a value, so there is no flow_pair.
  (flow_mapping (flow_node [(plain_scalar) (single_quote_scalar) (double_quote_scalar)] @property))
]
