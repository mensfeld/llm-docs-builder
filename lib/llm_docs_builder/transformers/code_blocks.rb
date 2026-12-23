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
                        'ol|optgroup|option|p|param|search|summary|table|tbody|td|tfoot|th|thead|title|tr|' \
                        'track|ul'

      # Start of a CommonMark HTML block type 6 line: a sectioning tag followed by whitespace, `>`, `/>` or the
      # line end
      HTML_TAG_BLOCK_START_PATTERN = %r{/?(?i:#{HTML_BLOCK_TAGS})(?=[ \t\r\n]|/?>)}

      # Start of an HTML block that can interrupt a paragraph: CommonMark HTML block types 1-6, an HTML comment
      # included; type 7 cannot interrupt one
      HTML_BLOCK_START_PATTERN =
        /<(?:(?i:script|pre|textarea|style)(?=[ \t\r\n]|>)|!--|\?|![A-Za-z]|!\[CDATA\[|#{HTML_TAG_BLOCK_START_PATTERN})/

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

      # Line start that ends an inline HTML comment's paragraph: a blank line (one holding only `>` markers in a
      # blockquote), a paragraph-ending line or a list item that interrupts the paragraph
      COMMENT_END_LINE_PATTERN =
        /[ \t>]*\r?\n|(?=#{PARAGRAPH_END_LINE_PATTERN})|(?=#{LIST_ITEM_INTERRUPT_LINE_PATTERN})/

      # Line start that ends the paragraph of an inline comment: a blockquote start or a setext underline, each
      # indented at most three spaces
      INLINE_COMMENT_END_LINE_PATTERN = /(?= {0,3}>| {0,3}(?=#{SETEXT_UNDERLINE_PATTERN}))/

      # End of an inline HTML comment, or the blank line (one holding only `>` markers in a blockquote) or the line
      # start of a paragraph-ending line that ends its paragraph first. The first-byte lookahead keeps the scan from
      # trying both alternatives at every line break.
      INLINE_COMMENT_END_PATTERN =
        /-->|\n(?=[ \t>#<=_*+\-\d\u0000\r\n])(?:#{COMMENT_END_LINE_PATTERN}|#{INLINE_COMMENT_END_LINE_PATTERN})/

      # Line start that ends the paragraph of an inline comment on a list item line: a blockquote, a sibling item
      # at indent 0 or 1, always left of the item's text, or a setext underline at indent 2 or 3, inside the item
      LIST_ITEM_COMMENT_END_LINE_PATTERN =
        /(?= {0,3}>| {0,1}#{LIST_MARKER_PATTERN}(?=[ \t\r\n])| {2,3}(?=#{SETEXT_UNDERLINE_PATTERN}))/

      # End of an inline HTML comment on a list item line: a sibling item ends the paragraph even when its ordinal
      # cannot interrupt one, as the line starts a sibling of the item holding the comment
      INLINE_COMMENT_LIST_ITEM_END_PATTERN =
        /-->|\n(?=[ \t>#<=_*+\-\d\u0000\r\n])(?:#{COMMENT_END_LINE_PATTERN}|#{LIST_ITEM_COMMENT_END_LINE_PATTERN})/

      # Line start of a setext underline on a quoted line; a bare `===` line is a lazy continuation of the quoted
      # paragraph above it, so only a quoted one ends that paragraph
      QUOTED_COMMENT_END_LINE_PATTERN = /(?=#{QUOTED_LINE_PATTERN} {0,3}(?=#{SETEXT_UNDERLINE_PATTERN}))/

      # End of an inline HTML comment on a quoted line: a same-depth `>` line continues its paragraph, so a
      # blockquote start ends it only through the shared line ends and a setext underline only on a quoted line
      INLINE_COMMENT_QUOTED_END_PATTERN =
        /-->|\n(?=[ \t>#<=_*+\-\d\u0000\r\n])(?:#{COMMENT_END_LINE_PATTERN}|#{QUOTED_COMMENT_END_LINE_PATTERN})/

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
          @code_blocks = code_blocks
        end
      end

      private_constant :FENCE_OPENING_PATTERN, :BLOCKQUOTE_MARKERS_PATTERN, :BLOCKQUOTE_PREFIX_PATTERN,
        :LIST_MARKER_PATTERN, :LIST_ITEM_PATTERN, :ATX_HEADING_MARKER_PATTERN, :ATX_HEADING_PATTERN,
        :ATX_HEADING_LINE_PATTERN, :CODE_PLACEHOLDER_PATTERN, :CODE_BLOCK_PLACEHOLDER_PATTERN,
        :CODE_BLOCK_INDEX_PATTERN, :NON_BLANK_PATTERN, :INLINE_CODE_PLACEHOLDER_PATTERN,
        :INLINE_CODE_PATTERN, :COMMENT_OR_BACKTICK_PATTERN, :BACKTICK_PATTERN, :BACKTICK_BYTE, :COMMENT_END_BYTE,
        :COMMENT_END_PATTERN, :PARAGRAPH_END_LINE_PATTERN, :INLINE_COMMENT_END_PATTERN, :HEADING_COMMENT_END_PATTERN,
        :BLOCK_COMMENT_LINE_PATTERN, :BLANK_LINE_PATTERN, :INDENT_PATTERN,
        :LIST_ITEM_OPENING_PATTERN, :LIST_ITEM_LINE_PATTERN, :FIRST_LIST_ITEM_LINE_PATTERN,
        :NEXT_LIST_ITEM_LINE_PATTERN, :TAB_BYTE, :CONTINUATION_INDENT, :TAB_STOP, :ListState, :HTML_BLOCK_TAGS,
        :HTML_TAG_BLOCK_START_PATTERN, :HTML_BLOCK_START_PATTERN, :THEMATIC_BREAK_PATTERN,
        :SETEXT_UNDERLINE_PATTERN, :BLOCK_INTERRUPT_PATTERN, :LIST_ITEM_INTERRUPT_LINE_PATTERN,
        :QUOTED_LINE_PATTERN, :COMMENT_END_LINE_PATTERN, :INLINE_COMMENT_END_LINE_PATTERN,
        :LIST_ITEM_COMMENT_END_LINE_PATTERN, :INLINE_COMMENT_LIST_ITEM_END_PATTERN,
        :QUOTED_COMMENT_END_LINE_PATTERN, :INLINE_COMMENT_QUOTED_END_PATTERN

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
      # markers before it) ends at the first `-->`. An inline comment ends there only when its paragraph does not end
      # first, at a blank line, an ATX heading, a thematic break, a setext underline, a list item, a blockquote, a
      # line starting an HTML block or a code block, or at the end of its line on a heading: otherwise its `<!--` is
      # text, like every other inline `<!--` up to that end. A comment whose own line is quoted or starts a list
      # item ends at what ends the paragraph in that container: a same-depth `>` line continues a quoted paragraph
      # and a sibling item ends the item's. Only the first `<!--` on a line can start a block, as the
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
        out = +''
        copied = 0
        start_pattern = COMMENT_OR_BACKTICK_PATTERN
        plain_until = 0
        line_end = -1

        while scanner.skip_until(start_pattern)
          start = scanner.pos - scanner.matched_size

          if text.getbyte(start) == BACKTICK_BYTE
            scanner.pos = start
            next scanner.pos += 1 unless scanner.skip(INLINE_CODE_PATTERN)

            replacement = yield(text.byteslice(start, scanner.pos - start))
          else
            if start > line_end
              line_end = text.byteindex("\n", start) || text.bytesize
              kind = comment_kind(lines, start, list_state)
            elsif kind == :block
              kind = :inline
            end
            next if kind != :block && start < plain_until

            case skip_comment(scanner, kind)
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
      # @param kind [Symbol] `:block` when the comment starts an HTML block, so that blank lines do not end it,
      #   `:heading` when it is on an ATX heading line, so that its line end ends it, `:list_item` when its line
      #   starts a list item, so that a sibling item ends it, `:quoted` when its line sits in a blockquote, so that
      #   a same-depth `>` line continues it, `:inline` otherwise
      # @return [Boolean, nil] true when the scanner is past the comment's `-->`, false when it is past the blank
      #   line or at the line that ends the paragraph first, nil when the comment has no end
      def skip_comment(scanner, kind)
        return scanner.skip_until(COMMENT_END_PATTERN) && true if kind == :block

        pattern =
          case kind
          when :heading then HEADING_COMMENT_END_PATTERN
          when :list_item then INLINE_COMMENT_LIST_ITEM_END_PATTERN
          when :quoted then INLINE_COMMENT_QUOTED_END_PATTERN
          else INLINE_COMMENT_END_PATTERN
          end
        return unless scanner.skip_until(pattern)

        scanner.string.getbyte(scanner.pos - 1) == COMMENT_END_BYTE
      end

      # Classify the first HTML comment on a line
      #
      # @param lines [StringScanner] scanner over the content
      # @param start [Integer] byte offset of the comment's `<!--`
      # @param list_state [ListState] list item pass state, see {#container_column}
      # @return [Symbol] `:block` when the comment starts an HTML block, `:heading` when its line is an ATX heading,
      #   `:quoted` when its line sits in a blockquote, `:list_item` when it starts a list item, `:inline` otherwise
      def comment_kind(lines, start, list_state)
        line_start = (lines.string.byterindex("\n", start) || -1) + 1
        lines.pos = line_start
        return :heading if lines.match?(ATX_HEADING_LINE_PATTERN)
        return :block if block_comment?(lines, start, list_state)

        return :quoted if lines.match?(QUOTED_LINE_PATTERN)

        lines.match?(LIST_ITEM_LINE_PATTERN) ? :list_item : :inline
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
        columns = list_state.columns

        while list_state.next_line < line_start
          break list_state.next_line = line_start unless next_list_line(text, line_start, list_state)

          lines.pos = list_state.next_line
          list_state.next_line = (text.byteindex("\n", list_state.next_line) || text.bytesize) + 1
          lines.skip(BLOCKQUOTE_MARKERS_PATTERN)
          next list_state.paragraph_closed = true if lines.match?(BLANK_LINE_PATTERN)

          paragraph_end = lines.match?(PARAGRAPH_END_LINE_PATTERN)
          list_state.paragraph_closed = true if paragraph_end
          if paragraph_end && lines.scan(CODE_BLOCK_INDEX_PATTERN)
            column = code_column(list_state.code_blocks[lines[1].to_i])
            columns.pop while columns.any? && columns.last > column
          else
            read_list_line(lines, list_state)
          end
          list_state.paragraph_closed = !paragraph_end.nil?
        end
        return 0 if columns.empty?

        lines.pos = line_start
        lines.skip(BLOCKQUOTE_MARKERS_PATTERN)
        read_list_line(lines, list_state, open: false)
        columns.last || 0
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
      # @param lines [StringScanner] scanner placed after the line's blockquote markers
      # @param list_state [ListState] list item pass state, see {#container_column}
      # @param open [Boolean] whether a list marker on the line opens an item
      # @return [void]
      def read_list_line(lines, list_state, open: true)
        content_start = lines.pos
        lines.skip(INDENT_PATTERN)
        indent = column_width(lines.string, content_start, lines.pos)
        marker = open && lines.skip(LIST_ITEM_OPENING_PATTERN)
        columns = list_state.columns
        columns.pop while columns.any? && columns.last > indent && (marker || list_state.paragraph_closed)
        columns << column_width(lines.string, content_start, lines.pos) if marker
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
