# frozen_string_literal: true

module LlmDocsBuilder
  module Transformers
    # Detection of code shared by transformers
    #
    # Finds fenced and indented code blocks and inline code spans, and runs transformations on content with the
    # code replaced by placeholders, optionally leaving backticks inside HTML comments in place.
    #
    # @api private
    module CodeBlocks
      # Opening line of a fenced code block
      FENCE_OPENING_PATTERN = /\A[ \t]*(`{3,}|~{3,})/

      # Blockquote markers, matched atomically: a shorter run leaves a `>` that no pattern after them can start
      # with, and trying each one on every quoted line is slow
      BLOCKQUOTE_MARKERS_PATTERN = /(?>(?: {0,3}> ?)*)/

      # Blockquote markers at the start of a line
      BLOCKQUOTE_PREFIX_PATTERN = /\A#{BLOCKQUOTE_MARKERS_PATTERN}/

      # List item marker: a bullet, or an ordinal followed by `.` or `)`
      LIST_MARKER_PATTERN = /[-+*]|\d{1,9}[.)]/

      # Line that starts a list item
      LIST_ITEM_PATTERN = /\A {0,3}#{LIST_MARKER_PATTERN}(?:[ \t]|\s*\z)/

      # Opening sequence of an ATX heading
      ATX_HEADING_MARKER_PATTERN = /\#{1,6}(?=[ \t\r\n]|\z)/

      # ATX heading line
      ATX_HEADING_PATTERN = /\A#{ATX_HEADING_MARKER_PATTERN}/

      # Start of an ATX heading line
      ATX_HEADING_LINE_PATTERN = /#{BLOCKQUOTE_MARKERS_PATTERN} {0,3}#{ATX_HEADING_MARKER_PATTERN}/

      # Placeholder that stands in for a protected code fragment; a code block's ends with `b`
      CODE_PLACEHOLDER_PATTERN = /\u0000(\d+)b?\u0000/

      # Placeholder standing in for a protected code block, the one carrying the `b` marker
      CODE_BLOCK_PLACEHOLDER_PATTERN = /\u0000\d+b\u0000/

      # First character that is not a space or a tab
      NON_BLANK_PATTERN = /[^ \t]/

      # Any character that is not whitespace, so a line break does not match it
      NON_WHITESPACE_PATTERN = /\S/

      # Index in a code block placeholder that starts a line
      CODE_BLOCK_INDEX_PATTERN = /\u0000(\d+)(?=b\u0000)/

      # Placeholder standing in for protected inline code, the one without a marker
      INLINE_CODE_PLACEHOLDER_PATTERN = /\u0000\d+\u0000/

      # Inline code span: a backtick run closed by a run of the same length, within one paragraph
      INLINE_CODE_PATTERN = /(?<![`\\])(`+)(?!`)(?:(?!\n[ \t]*\n)[^\u0000])+?(?<!`)\1(?!`)/m

      # Start of an HTML comment or of an inline code span
      COMMENT_OR_BACKTICK_PATTERN = /<!--|`/

      # Start of an inline code span
      BACKTICK_PATTERN = /`/

      # Byte of a backtick
      BACKTICK_BYTE = '`'.ord

      # Last byte of the end of an HTML comment
      COMMENT_END_BYTE = '>'.ord

      # End of an HTML comment
      COMMENT_END_PATTERN = /-->/

      # Tag names of the CommonMark HTML block type 6 that can interrupt a paragraph, open (`<div>`) or closed
      # (`</div>`)
      HTML_BLOCK_TAGS = 'address|article|aside|base|basefont|blockquote|body|caption|center|col|colgroup|dd|' \
                        'details|dialog|dir|div|dl|dt|fieldset|figcaption|figure|footer|form|frame|frameset|' \
                        'h[123456]|head|header|hr|html|iframe|legend|li|link|main|menu|menuitem|nav|noframes|' \
                        'ol|optgroup|option|p|param|search|section|summary|table|tbody|td|tfoot|th|' \
                        'thead|title|tr|track|ul'

      # Start of a CommonMark HTML block type 6 line: a sectioning tag followed by whitespace, `>`, `/>` or the
      # line end
      HTML_TAG_BLOCK_START_PATTERN = %r{/?(?i:#{HTML_BLOCK_TAGS})(?=[ \t\r\n]|/?>)}

      # A CommonMark HTML block type 1 tag after its `<`: followed by whitespace, `>` or the line end
      HTML_TYPE1_PATTERN = /(?i:script|pre|textarea|style)(?=[ \t\r\n]|>)/

      # Start of an HTML block that can interrupt a paragraph: CommonMark HTML block types 1-6, an HTML comment
      # included; type 7 cannot interrupt one
      HTML_BLOCK_START_PATTERN =
        /<(?:#{HTML_TYPE1_PATTERN}|!--|\?|![A-Za-z]|!\[CDATA\[|#{HTML_TAG_BLOCK_START_PATTERN})/

      # An HTML block start at the beginning of a line, after blockquote markers and up to three spaces
      LINE_HTML_BLOCK_START_PATTERN = /(?:#{BLOCKQUOTE_MARKERS_PATTERN})? {0,3}#{HTML_BLOCK_START_PATTERN}/

      # The `<` of a line that could open an HTML block, the type 7 start included
      LINE_HTML_LT_PATTERN = /(?:#{BLOCKQUOTE_MARKERS_PATTERN})? {0,3}(?=<)/

      # An HTML comment at the beginning of a line, after blockquote markers and up to three spaces
      LINE_COMMENT_START_PATTERN = /(?:#{BLOCKQUOTE_MARKERS_PATTERN})? {0,3}<!--/

      # The next line that could open an HTML block
      NEXT_HTML_LINE_PATTERN = /(?:\A|(?<=\n))#{LINE_HTML_LT_PATTERN.source}/

      # An attribute of a complete HTML tag: a name with an optional value, or a quoted value
      TYPE7_ATTR_PATTERN = %r{[ \t]+[^\s"'>/]+(?:[ \t]*=[ \t]*(?:"[^"]*"|'[^']*'|[^\s"'=<>`]+))?}

      # A complete HTML tag alone on its line: a CommonMark HTML block type 7 start, which cannot interrupt a
      # paragraph and so opens a block only after a blank line
      TYPE7_LINE_PATTERN = %r{</?[A-Za-z][A-Za-z0-9-]*(?:#{TYPE7_ATTR_PATTERN})*[ \t]*/?>[ \t]*(?=\r?\n|\z)}

      # Thematic break line: three or more of one of `*`, `_` or `-`, spaces or tabs between them, to the line end
      THEMATIC_BREAK_PATTERN =
        /(?:\*[ \t]*\*[ \t]*\*[ \t]*\**|_[ \t]*_[ \t]*_[ \t]*_*|-[ \t]*-[ \t]*-[ \t]*-*)(?=\r?\n)/

      # Setext heading underline: a run of `=` or of `-` to the line end
      SETEXT_UNDERLINE_PATTERN = /[=-]+[ \t]*(?=\r?\n)/

      # Start of a line that interrupts a paragraph: an ATX heading, a thematic break or an HTML block; the
      # indentation and blockquote markers that may precede it come from {CodeBlocks#PARAGRAPH_END_LINE_PATTERN}
      BLOCK_INTERRUPT_PATTERN = /#{ATX_HEADING_MARKER_PATTERN}|#{THEMATIC_BREAK_PATTERN}|#{HTML_BLOCK_START_PATTERN}/

      # Start of a line that ends the paragraph before it: an ATX heading, a thematic break, an HTML block that can
      # interrupt a paragraph (an HTML comment included) or a code block
      PARAGRAPH_END_LINE_PATTERN =
        /#{BLOCKQUOTE_MARKERS_PATTERN} {0,3}(?:#{BLOCK_INTERRUPT_PATTERN})|#{CODE_BLOCK_PLACEHOLDER_PATTERN}/

      # Start of a line that starts a list item able to interrupt a paragraph: a bullet, or an ordinal that starts
      # with 1, then whitespace and text; an empty item or an ordinal not starting with 1 cannot interrupt one
      LIST_ITEM_INTERRUPT_LINE_PATTERN = /#{BLOCKQUOTE_MARKERS_PATTERN} {0,3}(?:[-+*]|0{0,8}1[.)])[ \t]+[^ \t\r\n]/

      # Start of a line whose text sits in a blockquote, with list markers allowed before the `>` markers
      QUOTED_LINE_PATTERN = /(?:[ \t]*(?:>|#{LIST_MARKER_PATTERN}[ \t]))*[ \t]*>/

      # One or more blockquote markers at a line start, to prefix the line ends of a quoted comment
      QUOTED_MARKER_PATTERN = /(?: {0,3}> ?)+/

      # Start of an unquoted line that starts a list item: outside a blockquote any ordinal starts an item, as
      # no paragraph is open there for it to fail to interrupt
      UNQUOTED_LIST_ITEM_LINE_PATTERN = / {0,3}(?:[-+*]|\d{1,9}[.)])[ \t]+[^ \t\r\n]/

      # Line start that ends an inline HTML comment's paragraph: a blank line (one holding only `>` markers in a
      # blockquote), a paragraph-ending line or a list item that interrupts the paragraph
      COMMENT_END_LINE_PATTERN =
        /[ \t>]*\r?\n|(?=#{PARAGRAPH_END_LINE_PATTERN})|(?=#{LIST_ITEM_INTERRUPT_LINE_PATTERN})/

      # Line starts that end an inline comment's paragraph on top of the shared ones: a sibling list item left of
      # the content column of the item holding the comment, a setext underline at or right of that column, and,
      # outside a blockquote, a blockquote start. The comment's container picks them, see
      # {CodeBlocks#inline_comment_end_pattern}; a same-depth `>` line continues a quoted paragraph and a setext
      # underline left of the item's content is lazy text, so neither ends it.

      # End of an HTML comment on an ATX heading line, or the end of that line
      HEADING_COMMENT_END_PATTERN = /-->|\n/

      # Start of a line that starts an HTML block comment: indentation and blockquote or list markers, then `<!--`
      BLOCK_COMMENT_LINE_PATTERN = /(?:[ \t]*(?:>|#{LIST_MARKER_PATTERN}[ \t]))*[ \t]*<!--/

      # Rest of a blank line
      BLANK_LINE_PATTERN = /[ \t]*\r?\n/

      # Indentation at the start of a line
      INDENT_PATTERN = /[ \t]*/

      # List item marker and the spaces after it, up to the item's content
      LIST_ITEM_OPENING_PATTERN = /#{LIST_MARKER_PATTERN}[ \t]+/

      # Text that starts a list item line, after its line break
      LIST_ITEM_LINE_PATTERN = /#{BLOCKQUOTE_MARKERS_PATTERN}#{INDENT_PATTERN}#{LIST_ITEM_OPENING_PATTERN}/

      # List item line at the start of the content
      FIRST_LIST_ITEM_LINE_PATTERN = /\A#{LIST_ITEM_LINE_PATTERN}/

      # Line break before a line that starts a list item, anchored on the break as `^` would be tried at every byte
      NEXT_LIST_ITEM_LINE_PATTERN = /\n#{LIST_ITEM_LINE_PATTERN}/

      # Byte of a tab
      TAB_BYTE = "\t".ord

      # Indentation that makes a line a paragraph continuation rather than the start of a block
      CONTINUATION_INDENT = 4

      # Tab stop width: a tab advances to the next multiple of it
      TAB_STOP = 4

      # Where the list item pass of a comment scan stands, see {CodeBlocks#container_column}
      class ListState
        # @return [Integer] byte offset of the next line to read
        attr_accessor :next_line

        # @return [Boolean] whether a blank line or a paragraph-ending line came before the next line, so that it
        #   cannot be a lazy paragraph continuation
        attr_accessor :paragraph_closed

        # @return [Integer] byte offset of the next line that starts a list item, -1 before the first search
        attr_accessor :next_item_line

        # @return [Array<Integer>] content columns of the open list items, innermost last
        attr_reader :columns

        # @return [Integer] nesting depth of the blockquote markers the open items sit inside, 0 outside quotes
        attr_accessor :quote_depth

        # @return [Array<String>] original code blocks by placeholder index, as a code block's placeholder starts
        #   its line where the block's first line may have been indented
        attr_reader :code_blocks

        # Start before the first line, with no list item open
        #
        # @param code_blocks [Array<String>] original code blocks by placeholder index
        def initialize(code_blocks)
          @next_line = 0
          @paragraph_closed = true
          @next_item_line = -1
          @columns = []
          @quote_depth = 0
          @code_blocks = code_blocks
        end
      end

      # Where the line passes of a comment scan stand, see {CodeBlocks#html_open?} and {CodeBlocks#lazy_quoted?}
      class HtmlState
        # @return [Integer] byte offset of the next line to read
        attr_accessor :next_line

        # @return [Array, nil] the open HTML block: its CommonMark type and what closes a line of it, a string a
        #   line holds or nil for a blank line, nil when no block is open
        attr_accessor :open

        # @return [Boolean] whether the content holds a `>` at all, so that lazy blockquote walks can be skipped
        attr_reader :quoted_any

        # @return [Integer] byte offset of the line of the last comment whose quote was decided, -1 before any
        attr_accessor :lazy_line

        # @return [Boolean] whether that line is quoted, so that a later walk can stop there
        attr_accessor :lazy_quoted

        # Start before the first line, with no HTML block open and no quote decided
        #
        # @param text [String] markdown content, to note whether it holds a `>` at all
        def initialize(text)
          @next_line = 0
          @open = nil
          @quoted_any = text.include?('>')
          @lazy_line = -1
          @lazy_quoted = false
        end
      end

      private_constant :FENCE_OPENING_PATTERN, :BLOCKQUOTE_MARKERS_PATTERN, :BLOCKQUOTE_PREFIX_PATTERN,
        :LIST_MARKER_PATTERN, :LIST_ITEM_PATTERN, :ATX_HEADING_MARKER_PATTERN, :ATX_HEADING_PATTERN,
        :ATX_HEADING_LINE_PATTERN, :CODE_PLACEHOLDER_PATTERN, :CODE_BLOCK_PLACEHOLDER_PATTERN,
        :CODE_BLOCK_INDEX_PATTERN, :NON_BLANK_PATTERN, :NON_WHITESPACE_PATTERN, :INLINE_CODE_PLACEHOLDER_PATTERN,
        :INLINE_CODE_PATTERN, :COMMENT_OR_BACKTICK_PATTERN, :BACKTICK_PATTERN, :BACKTICK_BYTE, :COMMENT_END_BYTE,
        :COMMENT_END_PATTERN, :PARAGRAPH_END_LINE_PATTERN, :HEADING_COMMENT_END_PATTERN,
        :BLOCK_COMMENT_LINE_PATTERN, :BLANK_LINE_PATTERN, :INDENT_PATTERN,
        :LIST_ITEM_OPENING_PATTERN, :LIST_ITEM_LINE_PATTERN, :FIRST_LIST_ITEM_LINE_PATTERN,
        :NEXT_LIST_ITEM_LINE_PATTERN, :TAB_BYTE, :CONTINUATION_INDENT, :TAB_STOP, :ListState, :HtmlState,
        :HTML_BLOCK_TAGS, :HTML_TAG_BLOCK_START_PATTERN, :HTML_BLOCK_START_PATTERN, :HTML_TYPE1_PATTERN,
        :THEMATIC_BREAK_PATTERN, :SETEXT_UNDERLINE_PATTERN, :BLOCK_INTERRUPT_PATTERN,
        :LIST_ITEM_INTERRUPT_LINE_PATTERN, :QUOTED_LINE_PATTERN, :COMMENT_END_LINE_PATTERN,
        :LINE_HTML_BLOCK_START_PATTERN, :LINE_HTML_LT_PATTERN, :LINE_COMMENT_START_PATTERN,
        :QUOTED_MARKER_PATTERN, :UNQUOTED_LIST_ITEM_LINE_PATTERN,
        :NEXT_HTML_LINE_PATTERN,
        :TYPE7_ATTR_PATTERN, :TYPE7_LINE_PATTERN

      private

      # Run a transformation on content with code replaced by placeholders, then restore the code
      #
      # @param content [String] markdown content
      # @param block_code [Proc, nil] maps each code block before it is protected
      # @param remove_comments [Boolean, nil] remove HTML comments outside code, in the same scan that finds inline
      #   code, as a comment that starts first hides backticks inside it
      # @yieldparam text [String] content with code fragments replaced by placeholders
      # @yieldreturn [String] transformed content
      # @return [String] transformed content with the original code restored
      def outside_code(content, block_code: nil, remove_comments: false)
        codes = []
        protect = lambda do |code, block: false|
          codes << code
          "\u0000#{codes.size - 1}#{'b' if block}\u0000"
        end

        code_blocks = []
        text = replace_code_blocks(content) do |code|
          code_blocks[codes.size] = code if remove_comments
          protect.call(block_code ? block_code.call(code) : code, block: true)
        end
        text = if remove_comments
                 remove_comments_and_replace_inline_code(text, code_blocks) { |span| protect.call(span) }
               else
                 text.gsub(INLINE_CODE_PATTERN) { protect.call(::Regexp.last_match(0)) }
               end

        yield(text).gsub(CODE_PLACEHOLDER_PATTERN) { codes[::Regexp.last_match(1).to_i] }
      end

      # Remove HTML comments and replace inline code spans, each hiding the markers of the other inside it
      #
      # Scans once. A comment that starts an HTML block (its line holds only indentation and blockquote or list
      # markers before it), sits on a line an HTML block start precedes, or sits inside an HTML block opened on an
      # earlier line ends at the first `-->`. An inline comment ends there only when its paragraph does not end
      # first, at a blank line, an ATX heading, a thematic break, a setext underline, a list item, a blockquote, a
      # line starting an HTML block or a code block, or at the end of its line on a heading: otherwise its `<!--` is
      # text, like every other inline `<!--` up to that end. The container holding the comment, its list item
      # content column and whether a blockquote holds it, pick which list items and setext underlines end its
      # paragraph: a sibling item left of the item's content ends it and a same-depth `>` line continues a quoted
      # paragraph. Only the first `<!--` on a line can start a block, as the
      # text before any later one holds a `<`. A comment with no end ends the search for comments, as no later `<!--`
      # can be closed either.
      #
      # @param text [String] markdown content
      # @param code_blocks [Array<String>] original code blocks by placeholder index, see {ListState#code_blocks}
      # @yieldparam span [String] inline code span
      # @yieldreturn [String] replacement for the span
      # @return [String] content without comments and with inline code spans replaced
      def remove_comments_and_replace_inline_code(text, code_blocks)
        scanner = StringScanner.new(text, fixed_anchor: true)
        lines = StringScanner.new(text)
        list_state = ListState.new(code_blocks)
        html_state = HtmlState.new(text)
        out = +''
        copied = 0
        start_pattern = COMMENT_OR_BACKTICK_PATTERN
        plain_until = 0
        spec = [:inline, 0, false, -1, -1]

        while scanner.skip_until(start_pattern)
          start = scanner.pos - scanner.matched_size

          if text.getbyte(start) == BACKTICK_BYTE
            scanner.pos = start
            next scanner.pos += 1 unless scanner.skip(INLINE_CODE_PATTERN)

            replacement = yield(text.byteslice(start, scanner.pos - start))
          else
            spec = comment_spec(lines, start, spec, list_state, html_state)
            next if spec[0] != :block && start < plain_until

            case skip_comment(scanner, spec)
            when nil then next start_pattern = BACKTICK_PATTERN
            when false
              plain_until = scanner.pos
              next scanner.pos = start + 4
            end

            replacement = ''
          end

          out << text.byteslice(copied, start - copied) << replacement
          copied = scanner.pos
        end

        out << text.byteslice(copied..)
      end

      # Move the scanner past the end of an HTML comment that starts right before it
      #
      # @param scanner [StringScanner] scanner placed right after the comment's `<!--`
      # @param spec [Array] the comment's spec, see {#comment_spec}
      # @return [Boolean, nil] true when the scanner is past the comment's `-->`, false when it is past the blank
      #   line or at the line that ends the paragraph first, nil when the comment has no end
      def skip_comment(scanner, spec)
        return scanner.skip_until(COMMENT_END_PATTERN) && true if spec[0] == :block

        pattern = if spec[0] == :heading
                    HEADING_COMMENT_END_PATTERN
                  else
                    inline_comment_end_pattern(spec[1], spec[2], spec[4])
                  end
        return unless scanner.skip_until(pattern)

        scanner.string.getbyte(scanner.pos - 1) == COMMENT_END_BYTE
      end

      # End of an inline HTML comment: the shared line ends plus the ends of its container, built once per
      # container shape
      #
      # A blockquote marker at or left of the comment's own quote, or an unquoted list item, opens a block
      # outside the comment's quote and so ends its paragraph there; a marker right of it nests a quote inside.
      #
      # @param column [Integer] content column of the list item holding the comment, 0 outside list items
      # @param quoted [Boolean] whether a blockquote holds the comment
      # @param left [Integer] largest indent of a `>` line that ends a quoted comment's paragraph, unused else
      # @return [Regexp] the comment end pattern for that container
      def inline_comment_end_pattern(column, quoted, left)
        @inline_comment_end_patterns ||= {}
        @inline_comment_end_patterns[[column, quoted, left]] ||= begin
          markers = quoted ? QUOTED_MARKER_PATTERN.source : ''
          span = "{#{column},#{column + 3}}"
          ends = ["(?=#{markers} #{span}(?=#{SETEXT_UNDERLINE_PATTERN.source}))",
                  "(?=#{markers} {0,#{column + 3}}>)"]
          if quoted
            ends << "(?= {0,#{left}}>)" if left >= 0
            ends << "(?=#{UNQUOTED_LIST_ITEM_LINE_PATTERN.source})"
          end
          if column.positive?
            starts = "(?:#{BLOCK_INTERRUPT_PATTERN.source})|(?:[-+*]|0{0,8}1[.)])[ \t]+[^ \t\r\n]"
            ends << "(?=#{markers} #{span}(?:#{starts}))"
            ends << "(?=#{markers} {0,#{column - 1}}(?:#{LIST_MARKER_PATTERN.source})(?=[ \t\r\n]))"
          end
          /-->|\n(?=[ \t>#<=_*+\-\d\u0000\r\n])(?:#{COMMENT_END_LINE_PATTERN.source}|#{ends.join('|')})/
        end
      end

      # Classify an HTML comment and find its container, reusing the previous line's answer for a later comment
      # on the same line
      #
      # @param lines [StringScanner] scanner over the content
      # @param start [Integer] byte offset of the comment's `<!--`
      # @param spec [Array] the previous comment's spec, its line's end at index 3
      # @param list_state [ListState] list item pass state, see {#container_column}
      # @param html_state [HtmlState] HTML block pass state, see {#html_open?} and {HtmlState#quoted_any}
      # @return [Array(Symbol, Integer, Boolean, Integer, Integer)] the kind: `:block` when an HTML block holds
      #   the comment or the comment starts one, `:heading` when its line is an ATX heading, an inline comment
      #   otherwise; with it the content column of the list item holding the comment (0 outside list items),
      #   whether a blockquote holds it, the byte offset of the comment's line end, and the largest indent of a
      #   `>` line that ends its paragraph
      def comment_spec(lines, start, spec, list_state, html_state)
        return spec[0] == :block ? [:inline, 0, false, spec[3], -1] : spec if start <= spec[3]

        text = lines.string
        line_start = (text.byterindex("\n", start) || -1) + 1
        line_end = text.byteindex("\n", start) || text.bytesize
        return [:block, 0, false, line_end] if html_open?(lines, line_start, html_state)

        # A `<!--` at the line start is the scan's doing: it is either the comment itself, hidden in code, or a
        # block comment the scan already passed, never an opener to hold this comment
        lines.pos = line_start
        unless lines.match?(LINE_COMMENT_START_PATTERN)
          opened = lines.match?(LINE_HTML_BLOCK_START_PATTERN)
          return [:block, 0, false, line_end] if opened && line_start + opened <= start
        end

        lines.pos = line_start
        return [:heading, 0, false, line_end] if lines.match?(ATX_HEADING_LINE_PATTERN)
        return [:block, 0, false, line_end] if block_comment?(lines, start, list_state)

        column = container_column(lines, line_start, list_state)
        column = own_item_column(lines, line_start, column, html_state)
        lines.pos = line_start
        quoted = lines.match?(QUOTED_LINE_PATTERN) || lazy_quoted?(lines, line_start, html_state)
        left = quoted ? quoted_left(lines, line_start, column) : column + 3
        html_state.lazy_line = line_start
        html_state.lazy_quoted = quoted
        [:inline, column, quoted, line_end, left]
      end

      # Content column of the list item a comment's own line starts, when it starts one
      #
      # A marker starts an item of its own only where a list can start: outside an open list at an indent of at
      # most three spaces (deeper is code or lazy text) and, unless the line above is blank or quoted and so
      # leaves no paragraph open to interrupt, only for a bullet or an ordinal of 1, since any other ordinal
      # cannot interrupt a paragraph. Such a line is paragraph text and holds no item of its own.
      #
      # @param lines [StringScanner] scanner over the content
      # @param line_start [Integer] byte offset of the comment's line
      # @param column [Integer] content column of the list item holding the line, 0 outside list items
      # @param html_state [HtmlState] pass state, for {#lazy_quoted?}
      # @return [Integer] the started item's content column, or `column` when the line starts no item
      def own_item_column(lines, line_start, column, html_state)
        lines.pos = line_start
        lines.skip(BLOCKQUOTE_MARKERS_PATTERN)
        start = lines.pos
        indent = lines.skip(INDENT_PATTERN)
        return column unless lines.skip(LIST_ITEM_OPENING_PATTERN)

        marker = lines[0]
        marker_end = lines.pos
        return column unless column.positive? || indent <= 3

        free = column.positive? || blank_before?(lines.string, line_start) ||
               quoted_above?(lines, line_start, html_state)
        return column_width(lines.string, start, marker_end) if free
        return column unless marker.match?(/\A(?:[-+*]|0{0,8}1[.)])/)

        column_width(lines.string, start, marker_end)
      end

      # Largest indent of a blockquote marker line that ends a quoted comment's paragraph
      #
      # A marker left of the comment's own quote opens a block outside it, ending the paragraph; a marker at the
      # comment's own indent continues its quote and only nests a block when indented into the comment's content.
      #
      # @param lines [StringScanner] scanner over the content
      # @param line_start [Integer] byte offset of the comment's line
      # @param column [Integer] content column of the list item holding the comment, 0 outside list items
      # @return [Integer] the largest ending indent, -1 when the line starts quoted
      def quoted_left(lines, line_start, column)
        lines.pos = line_start
        indent = lines.skip(INDENT_PATTERN)
        lines.match?(/>/) ? indent - 1 : column - 1
      end

      # Check whether a blockquote holds a line that carries no blockquote marker of its own
      #
      # A paragraph continues lazily over unmarked lines, so the line sits in the blockquote of the quoted line
      # above it unless a blank line, a paragraph-ending line or a list item line comes between them. The walk
      # stops at the line of the previous comment, whose quote the scan already decided and left in `html_state`,
      # so each line is read at most once per page however many lines are asked about.
      #
      # @param lines [StringScanner] scanner over the content
      # @param line_start [Integer] byte offset of the line, not before the line of the previous call
      # @param html_state [HtmlState] pass state, see {HtmlState#lazy_line} and {HtmlState#lazy_quoted}
      # @return [Boolean] true when a blockquote holds the line
      def lazy_quoted?(lines, line_start, html_state)
        return false unless html_state.quoted_any

        lines.pos = line_start
        return false if lines.match?(UNQUOTED_LIST_ITEM_LINE_PATTERN)

        text = lines.string
        pos = line_start
        while pos > html_state.lazy_line && pos.positive?
          prev_start = pos < 2 ? 0 : (text.byterindex("\n", pos - 2) || -1) + 1
          return html_state.lazy_quoted if prev_start <= html_state.lazy_line

          lines.pos = prev_start
          return false if lines.match?(BLANK_LINE_PATTERN) || lines.match?(PARAGRAPH_END_LINE_PATTERN) ||
                          lines.match?(LIST_ITEM_LINE_PATTERN)
          return true if lines.match?(QUOTED_LINE_PATTERN)

          pos = prev_start
        end
        false
      end

      # Check whether the line before a line sits in a blockquote, so that no top-level paragraph is open
      #
      # @param lines [StringScanner] scanner over the content
      # @param line_start [Integer] byte offset of the line
      # @param html_state [HtmlState] pass state, for {#lazy_quoted?}
      # @return [Boolean] true when the line before it is quoted or lazily quoted
      def quoted_above?(lines, line_start, html_state)
        return false if line_start.zero?

        text = lines.string
        prev_start = line_start < 2 ? 0 : (text.byterindex("\n", line_start - 2) || -1) + 1
        lines.pos = prev_start
        lines.match?(QUOTED_LINE_PATTERN) || lazy_quoted?(lines, prev_start, html_state)
      end

      # Check whether the line before a line is blank or there is no line before it
      #
      # @param text [String] markdown content
      # @param line_start [Integer] byte offset of the line
      # @return [Boolean] true when the line starts the content or the line before it holds only spaces
      def blank_before?(text, line_start)
        return true if line_start < 2

        prev_start = line_start < 2 ? 0 : (text.byterindex("\n", line_start - 2) || -1) + 1
        !text.match?(NON_BLANK_PATTERN, prev_start) ||
          text.byteindex(NON_BLANK_PATTERN, prev_start) >= line_start - 1
      end

      # Check whether an HTML block is open at a line, advancing the pass state to that line
      #
      # Reads the lines from where the previous call stopped, so each line is read once per page however many
      # lines are asked about; with no block open it skips to the next line that could open one. A type 7 block
      # opens only after a blank line, as it cannot interrupt a paragraph.
      #
      # @param lines [StringScanner] scanner over the content
      # @param line_start [Integer] byte offset of the line, not before the line of the previous call
      # @param html_state [HtmlState] HTML block pass state, updated by this call
      # @return [Boolean] true when an HTML block is open at the line
      def html_open?(lines, line_start, html_state)
        text = lines.string
        while html_state.next_line < line_start
          if html_state.open.nil?
            found = text.byteindex(NEXT_HTML_LINE_PATTERN, html_state.next_line)
            unless found
              html_state.next_line = text.bytesize
              break
            end
            html_state.next_line = found
            break if found >= line_start

            open_html_block(lines, html_state)
            html_state.next_line = next_line_start(text, html_state.next_line) unless html_state.open
            next
          end
          line_end = next_line_start(text, html_state.next_line)
          html_state.open = nil if html_line_closes?(lines, html_state.open, html_state.next_line, line_end)
          html_state.next_line = line_end
        end
        !html_state.open.nil?
      end

      # Open the HTML block the pass state's line starts, if it starts one
      #
      # @param lines [StringScanner] scanner over the content
      # @param html_state [HtmlState] HTML block pass state, its line placed at a line holding a `<`
      # @return [void]
      def open_html_block(lines, html_state)
        lines.pos = html_state.next_line
        offset = lines.match?(LINE_HTML_LT_PATTERN)
        return unless offset

        type = html_block_type(lines, html_state.next_line + offset)
        return unless type
        return if type[0] == 7 && !blank_before?(lines.string, html_state.next_line)

        html_state.open = type
      end

      # Classify the HTML block a `<` opens
      #
      # @param lines [StringScanner] scanner over the content
      # @param at [Integer] byte offset of the `<`
      # @return [Array, nil] the CommonMark HTML block type and what closes a line of it, nil when the `<` opens
      #   no block
      def html_block_type(lines, at)
        text = lines.string
        lines.pos = at
        if lines.match?(/<#{HTML_TYPE1_PATTERN}/)
          [1, %r{</#{text.byteslice(at + 1, 8)[/\A(?i:script|pre|textarea|style)/]}}i]
        elsif text.byteslice(at, 4) == '<!--' then [2, '-->']
        elsif text.byteslice(at, 9) == '<![CDATA[' then [5, ']]>']
        elsif text.getbyte(at + 1) == '?'.ord then [3, '?>']
        elsif text.match?(/!\p{Alpha}/, at + 1) then [4, '>']
        elsif (lines.pos = at + 1) && lines.match?(HTML_TAG_BLOCK_START_PATTERN) then [6, nil]
        elsif (lines.pos = at) && lines.match?(TYPE7_LINE_PATTERN) then [7, nil]
        end
      end

      # Check whether a line closes an open HTML block
      #
      # @param lines [StringScanner] scanner over the content
      # @param open [Array] the open block's type and line closer, see {HtmlState#open}
      # @param line_start [Integer] byte offset of the line
      # @param line_end [Integer] byte offset just after the line
      # @return [Boolean] true when the line ends the block
      def html_line_closes?(lines, open, line_start, line_end)
        return blank_line?(lines, line_start) if open[1].nil?

        line = lines.string.byteslice(line_start, line_end - line_start)
        open[1].is_a?(Regexp) ? line.match?(open[1]) : line.include?(open[1])
      end

      # Check whether a line holds nothing but spaces and blockquote markers
      #
      # @param lines [StringScanner] scanner over the content
      # @param line_start [Integer] byte offset of the line
      # @return [Boolean] true when the line is blank
      def blank_line?(lines, line_start)
        lines.pos = line_start
        lines.skip(BLOCKQUOTE_MARKERS_PATTERN)
        !lines.match?(NON_WHITESPACE_PATTERN)
      end

      # Byte offset of the line after a line
      #
      # @param text [String] markdown content
      # @param line_start [Integer] byte offset of the line
      # @return [Integer] offset of the next line, the content's size when the line is the last
      def next_line_start(text, line_start)
        (text.byteindex("\n", line_start) || (text.bytesize - 1)) + 1
      end

      # Check whether an HTML comment starts an HTML block rather than sitting inside a paragraph
      #
      # A comment indented four or more columns past the content column of its container (the list item holding
      # its line, or the line start) is a paragraph continuation or indented code, as indented code cannot
      # interrupt a paragraph. On the first line such a comment is indented code.
      #
      # @param lines [StringScanner] scanner over the content, placed at the start of the comment's line
      # @param start [Integer] byte offset of the comment's `<!--`
      # @param list_state [ListState] list item pass state, see {#container_column}
      # @return [Boolean] true when only indentation and blockquote or list markers precede it on its line and it
      #   is not indented four or more columns past its container's content column
      def block_comment?(lines, start, list_state)
        line_start = lines.pos
        return false unless lines.match?(BLOCK_COMMENT_LINE_PATTERN) == start - line_start + 4

        lines.skip(BLOCKQUOTE_MARKERS_PATTERN)
        indent = column_width(lines.string, lines.pos, start)
        return true if indent < CONTINUATION_INDENT

        indent - container_column(lines, line_start, list_state) < CONTINUATION_INDENT
      end

      # Content column of the list item that holds a line
      #
      # Reads the lines from where the previous call stopped, so each line is read once per page however many
      # lines are asked about; with no list item open it skips to the next line that starts one. A list item holds
      # the lines after it until a list marker or, after a blank line, a line starts left of the item's content
      # column.
      #
      # @param lines [StringScanner] scanner over the content
      # @param line_start [Integer] byte offset of the line, not before the line of the previous call
      # @param list_state [ListState] list item pass state, updated by this call
      # @return [Integer] content column of the innermost list item holding the line, or 0 outside lists
      def container_column(lines, line_start, list_state)
        text = lines.string
        while list_state.next_line < line_start
          break list_state.next_line = line_start unless next_list_line(text, line_start, list_state)

          list_state.next_line = read_list_pass_line(lines, list_state)
        end
        return 0 if list_state.columns.empty?

        lines.pos = line_start
        depth = quote_depth(lines)
        read_list_line(
          lines, list_state, open: false, depth: depth,
          closed: list_state.paragraph_closed || depth != list_state.quote_depth
        )
        list_state.columns.last || 0
      end

      # Advance the list pass over one line, closing the items it ends and opening the one it starts
      #
      # @param lines [StringScanner] scanner over the content
      # @param list_state [ListState] list item pass state, its line placed at the line to read, updated here
      # @return [Integer] byte offset of the line after the one read
      def read_list_pass_line(lines, list_state)
        text = lines.string
        columns = list_state.columns
        lines.pos = list_state.next_line
        next_line = (text.byteindex("\n", list_state.next_line) || text.bytesize) + 1
        depth = quote_depth(lines)
        if lines.match?(BLANK_LINE_PATTERN)
          list_state.paragraph_closed = true
          return next_line
        end

        paragraph_end = lines.match?(PARAGRAPH_END_LINE_PATTERN)
        list_state.paragraph_closed = true if paragraph_end || depth != list_state.quote_depth
        if paragraph_end && lines.scan(CODE_BLOCK_INDEX_PATTERN)
          column = code_column(list_state.code_blocks[lines[1].to_i])
          columns.pop while columns.any? && columns.last > column
        else
          read_list_line(lines, list_state, depth: depth)
        end
        list_state.paragraph_closed = !paragraph_end.nil?
        next_line
      end

      # Move the list state to the next line that can change it
      #
      # @param text [String] markdown content
      # @param line_start [Integer] byte offset of the line asked about
      # @param list_state [ListState] list item pass state, see {#container_column}
      # @return [Boolean] false when no line before `line_start` can change the list state
      def next_list_line(text, line_start, list_state)
        return true if list_state.columns.any?

        if list_state.next_item_line < list_state.next_line
          list_state.next_item_line = next_list_item_line(text, list_state.next_line)
        end
        list_state.next_line = list_state.next_item_line
        list_state.next_item_line < line_start
      end

      # Find the first line at or after an offset that starts a list item
      #
      # @param text [String] markdown content
      # @param from [Integer] byte offset of a line
      # @return [Integer] byte offset of that line, or the content's size when there is none
      def next_list_item_line(text, from)
        return 0 if from.zero? && text.match?(FIRST_LIST_ITEM_LINE_PATTERN)

        (text.byteindex(NEXT_LIST_ITEM_LINE_PATTERN, from.zero? ? 0 : from - 1) || (text.bytesize - 1)) + 1
      end

      # Close the list items a line ends and open the one it starts
      #
      # An ordinal not starting with 1 opens an item only inside an open list or after a closed paragraph: it
      # cannot interrupt a paragraph to start one.
      #
      # @param lines [StringScanner] scanner placed after the line's blockquote markers
      # @param list_state [ListState] list item pass state, see {#container_column}
      # @param open [Boolean] whether a list marker on the line opens an item
      # @param closed [Boolean, nil] whether the paragraph before the line is closed, by default the state's
      # @param depth [Integer] nesting depth of the line's blockquote markers, see {ListState#quote_depth}
      # @return [void]
      def read_list_line(lines, list_state, open: true, closed: nil, depth: 0)
        content_start = lines.pos
        lines.skip(INDENT_PATTERN)
        indent = column_width(lines.string, content_start, lines.pos)
        marker = open && lines.skip(LIST_ITEM_OPENING_PATTERN) ? lines[0] : nil
        columns = list_state.columns
        closed = list_state.paragraph_closed if closed.nil?
        columns.pop while columns.any? && columns.last > indent && (marker || closed)
        free = columns.any? || closed
        return unless marker && (indent <= 3 || free) && (marker.match?(/\A(?:[-+*]|0{0,8}1[.)])/) || free)

        columns << column_width(lines.string, content_start, lines.pos)
        list_state.quote_depth = depth
      end

      # Skip a line's blockquote markers and report how deeply they nest
      #
      # @param lines [StringScanner] scanner placed at a line start
      # @return [Integer] number of `>` markers the line starts with
      def quote_depth(lines)
        return 0 unless lines.skip(BLOCKQUOTE_MARKERS_PATTERN)

        lines[0].count('>')
      end

      # Width of text at the start of a line, with tabs advancing to the next tab stop
      #
      # @param text [String] markdown content
      # @param from [Integer] byte offset where the text starts
      # @param to [Integer] byte offset where the text ends
      # @return [Integer] number of columns the text spans
      def column_width(text, from, to)
        column = 0
        while from < to
          column += text.getbyte(from) == TAB_BYTE ? TAB_STOP - (column % TAB_STOP) : 1
          from += 1
        end
        column
      end

      # Column of a code block's first line after its blockquote markers
      #
      # @param code [String] code block lines
      # @return [Integer] column of the first non-blank character (a code block's first line has one), tabs to
      #   the next tab stop
      def code_column(code)
        quote = code[BLOCKQUOTE_PREFIX_PATTERN].bytesize
        column_width(code, quote, code.byteindex(NON_BLANK_PATTERN, quote))
      end

      # Replace fenced and indented code blocks
      #
      # Indented lines count as code only after a blank line and outside lists, where they would otherwise be
      # paragraph or list item continuations. Code inside blockquotes is detected after the `>` markers.
      #
      # @param content [String] markdown content
      # @yieldparam code [String] code block lines without the final line break
      # @yieldreturn [String] replacement for the code block
      # @return [String] content with code blocks replaced
      def replace_code_blocks(content, &replacement)
        out = +''
        code = +''
        fence = nil
        fence_depth = 0
        depth = 0
        in_list = false
        prev_blank = true

        content.each_line do |line|
          quote = line.start_with?('>', ' ') ? line[BLOCKQUOTE_PREFIX_PATTERN] : ''
          body = quote.empty? ? line : line.delete_prefix(quote)
          prev_blank ||= quote.count('>') > depth
          depth = quote.count('>')
          fence = nil if depth < fence_depth

          if fence
            code << line
            fence = nil if depth == fence_depth && closing_fence?(body, fence)
            prev_blank = true
            next
          end

          if !in_list && (prev_blank || !code.empty?) && indented_code?(body)
            code << line
            next
          end

          if (fence = fence_opening(body))
            fence_depth = depth
            in_list = in_list_after?(body, in_list, prev_blank)
            code << line
            next
          end

          out << replace_lines(code, &replacement) << line
          code = +''
          in_list = in_list_after?(body, in_list, prev_blank)
          prev_blank = body.strip.empty?
        end

        out << replace_lines(code, &replacement)
      end

      # Fence of a line that opens a fenced code block
      #
      # @param line [String] markdown line
      # @return [String, nil] the opening fence, or nil when the line does not open a block
      def fence_opening(line)
        opening = line.match(FENCE_OPENING_PATTERN)
        return unless opening
        return if opening[1].start_with?('`') && opening.post_match.include?('`')

        opening[1]
      end

      # Check whether a line closes a fenced code block
      #
      # @param line [String] markdown line without blockquote markers
      # @param fence [String] the opening fence
      # @return [Boolean] true when the line holds only a fence at least as long as the opening one
      def closing_fence?(line, fence)
        marker = line.strip
        marker.length >= fence.length && marker.count(fence[0]) == marker.length
      end

      # Check whether a line is indented enough to be code
      #
      # @param line [String] markdown line
      # @return [Boolean] true for a non-blank line indented by four spaces or a tab
      def indented_code?(line)
        line.match?(/\A(?: {4}|\t)\s*\S/)
      end

      # Check whether content after a line is still inside a list
      #
      # A line that is not indented ends the list after a blank line, or right away when it is a heading or a fence.
      #
      # @param line [String] markdown line
      # @param in_list [Boolean] whether the previous line was inside a list
      # @param prev_blank [Boolean] whether the previous line was blank
      # @return [Boolean] true when the list continues after this line
      def in_list_after?(line, in_list, prev_blank)
        return true if line.match?(LIST_ITEM_PATTERN)
        return in_list if !in_list || line.strip.empty? || line.match?(/\A[ \t]/)
        return in_list unless prev_blank || line.match?(ATX_HEADING_PATTERN) || fence_opening(line)

        false
      end

      # Replace collected code lines, keeping the final line break
      #
      # @param code [String] collected code lines
      # @yieldparam code [String] code lines without the final line break
      # @yieldreturn [String] replacement for the code lines
      # @return [String] replacement, or an empty string when there is no code
      def replace_lines(code)
        return '' if code.empty?

        body = code.chomp
        "#{yield(body)}#{code.delete_prefix(body)}"
      end
    end
  end
end
