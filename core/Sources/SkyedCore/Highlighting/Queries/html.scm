[(doctype) (tag_name) (erroneous_end_tag_name) "<" ">" "</" "/>"] @tag
; End tags without a start tag. In Markdown, every tag can be on its own.
((ERROR) @tag (#match? @tag "^(</[A-Za-z][^<>]*>\\s*)+$"))
(attribute_name) @attribute
[(attribute_value) (quoted_attribute_value)] @string
(entity) @escape
(comment) @comment
(script_element (raw_text) @inject.javascript)
(style_element (raw_text) @inject.css)
