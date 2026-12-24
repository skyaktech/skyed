; The blocks of a page. markdown-inline.scm has what is inside a paragraph.
(atx_heading [
  (atx_h1_marker) (atx_h2_marker) (atx_h3_marker) (atx_h4_marker) (atx_h5_marker) (atx_h6_marker)
  (inline)
] @heading)
(setext_heading (paragraph (inline) @heading))
[(setext_h1_underline) (setext_h2_underline)] @heading

[(indented_code_block) (code_fence_content) (minus_metadata) (plus_metadata)] @code
[(fenced_code_block_delimiter) (info_string)] @markup
[
  (list_marker_plus) (list_marker_minus) (list_marker_star) (list_marker_dot)
  (list_marker_parenthesis) (task_list_marker_checked) (task_list_marker_unchecked)
  (thematic_break) (block_quote_marker) (block_continuation) (pipe_table_delimiter_row)
] @markup
(link_reference_definition [(link_label) (link_destination)] @link)
(link_reference_definition (link_title) @string)

[(inline) (pipe_table_cell)] @inject.markdown-inline
(html_block) @inject.html
(fenced_code_block (info_string (language) @language) (code_fence_content) @inject)
