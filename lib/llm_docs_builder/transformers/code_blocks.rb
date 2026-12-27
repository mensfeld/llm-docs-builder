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

      # Blockquote markers at the start of a line, each with its optional following space
      BLOCKQUOTE_PREFIX_PATTERN = /(?>(?: {0,3}> ?)*)/

      # List item marker: a bullet, or an ordinal followed by `.` or `)`
      LIST_MARKER_PATTERN = /[-+*]|\d{1,9}[.)]/

      # Line that starts a list item
      LIST_ITEM_PATTERN = /\A {0,3}#{LIST_MARKER_PATTERN}(?:[ \t]|\s*\z)/

      # {CodeBlocks::LIST_ITEM_PATTERN} with its indent, its marker and the spaces after the marker captured,
      # to find where the item's text starts
      LIST_ITEM_COL_PATTERN = /\A( {0,3})(#{LIST_MARKER_PATTERN})(?:([ \t]+)|(?=\s*\z))/

      # Opening sequence of an ATX heading
      ATX_HEADING_MARKER_PATTERN = /\#{1,6}(?=[ \t\r\n]|\z)/

      # ATX heading line
      ATX_HEADING_PATTERN = /\A#{ATX_HEADING_MARKER_PATTERN}/

      # Placeholder that stands in for a protected code fragment; a code block's ends with `b`
      CODE_PLACEHOLDER_PATTERN = /\u0000(\d+)b?\u0000/

      # Placeholder standing in for a protected code block, the one carrying the `b` marker
      CODE_BLOCK_PLACEHOLDER_PATTERN = /\u0000\d+b\u0000/

      # A code block placeholder alone on its line
      CODE_BLOCK_LINE_PATTERN = /\u0000(\d+)b\u0000[ \t]*(?=\r?\n|\z)/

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

      # Tag names of the CommonMark HTML block type 6 that can interrupt a paragraph, open (`<div>`) or closed
      # (`</div>`)
      HTML_BLOCK_TAGS = 'address|article|aside|base|basefont|blockquote|body|caption|center|col|colgroup|dd|' \
                        'details|dialog|dir|div|dl|dt|fieldset|figcaption|figure|footer|form|frame|frameset|' \
                        'h[123456]|head|header|hr|html|iframe|legend|li|link|main|menu|menuitem|nav|noframes|' \
                        'ol|optgroup|option|p|param|search|section|summary|table|tbody|td|tfoot|th|' \
                        'thead|title|tr|track|ul'

      # A CommonMark HTML block type 6 tag after its `<`: open (`div>`) or closed (`/div>`), followed by
      # whitespace, `/>` or the line end
      HTML_TAG_BLOCK_START_PATTERN = %r{/?(?i:#{HTML_BLOCK_TAGS})(?=[ \t\r\n]|/?>)}

      # A CommonMark HTML block type 1 tag after its `<`: followed by whitespace, `>` or the line end
      HTML_TYPE1_PATTERN = /(?i:script|pre|textarea|style)(?=[ \t\r\n]|>)/

      # The line that closes a CommonMark HTML block type 1, holding any of its four closing tags
      HTML_TYPE1_CLOSER_PATTERN = %r{</(?:script|pre|textarea|style)>}i

      # An attribute of a complete HTML tag: a name with an optional value; a quoted value stays on its line
      TYPE7_ATTR_PATTERN = /[ \t]+[A-Za-z_:][A-Za-z0-9_.:-]*(?:[ \t]*=[ \t]*\
(?:"[^"\n]*"|'[^'\n]*'|[^\s"'=<>`]+))?/

      # A complete HTML tag alone on its line: a CommonMark HTML block type 7 start, which cannot interrupt a
      # paragraph and so opens a block only after a blank line; a closing tag takes no attributes
      TYPE7_LINE_PATTERN = %r{<(?:[A-Za-z][A-Za-z0-9-]*(?:#{TYPE7_ATTR_PATTERN})*[ \t]*/?>|\
/[A-Za-z][A-Za-z0-9-]*[ \t]*>)[ \t]*(?=\r?\n|\z)}

      # Thematic break line: three or more of one of `*`, `_` or `-`, spaces or tabs between them, to the line end
      THEMATIC_BREAK_PATTERN = /(?:(?:\*[ \t]*){3,}|(?:_[ \t]*){3,}|(?:-[ \t]*){3,})(?=\r?\n|\z)/

      # Run of one thematic break character, spaces or tabs between, that may not reach the line end
      THEMATIC_BREAK_RUN_PATTERN = /(?:\*[ \t]*)++|(?:_[ \t]*)++|(?:-[ \t]*)++/

      # Setext heading underline: a run of `=` or of `-` to the line end
      SETEXT_UNDERLINE_PATTERN = /(?:=+|-+)[ \t]*(?=\r?\n|\z)/

      # First characters of a line that can start a block: an ATX heading, a fence, a list marker, a blockquote
      # marker, an HTML tag or a setext underline; a line starting with anything else only continues the
      # paragraph before it, as in CommonMark's maybe-special check
      MAYBE_SPECIAL_BYTES = '#`~*+_=<>0123456789-'

      # The body of a line the fast skip of the block pass cannot pass: one that can start a block, is
      # indented as code, is blank, or holds a code block placeholder; every other line only continues
      # the paragraph before it. Both stop patterns compose it, so they can never drift apart
      FAST_STOP_BODY_PATTERN = /(?: {0,3}[>#<*_+=\d-]| {4}| *\t|\u0000| *(?=\r?\n))/

      # Start of text that opens no block: a character that starts none, or emphasis
      TEXT_START_PATTERN = /[^\s>#<*_+=\d\u0000-]|\*{1,2}[^*\s]/

      # List or blockquote marker with text after it, a paragraph line whether or not the marker opens a block
      MARKER_TEXT_LINE_PATTERN = / {0,3}(?:#{LIST_MARKER_PATTERN} {1,3}|> ?)#{TEXT_START_PATTERN}/

      # Comment opener after a blockquote marker and up to four spaces, a comment block as at column 0; five
      # or more spaces after the marker are indented code
      QUOTED_COMMENT_LINE_PATTERN = / {0,3}> {0,4}<!--/

      # A comment that starts an unindented bullet item, its lines indented to the item's text or empty, with no
      # placeholder in it
      ITEM_COMMENT_PATTERN = /[-+*] <!--(?:(?!-->)[^\n\u0000])*+(?:\n(?:  (?:(?!-->)[^\n\u0000])*+|(?=\r?\n)))*+-->/

      # A type 6 HTML block at the start of a chunk: only a blank line ends it
      HTML_BLOCK_CHUNK_PATTERN = /<#{HTML_TAG_BLOCK_START_PATTERN}/

      # A line with nothing but whitespace and the break before it
      BLANK_OR_SPACES_LINE_PATTERN = /\n[ \t]*\r?\n/

      # Whitespace and markers before the first text of a line
      LINE_PREFIX_PATTERN = /[ \t>\-+*\d.)]*+/

      # A `<` that can open an HTML block, with only whitespace and markers before it on its line
      LEADING_TAG_PATTERN =
        /#{LINE_PREFIX_PATTERN}\
(?:<(?:[!?]|#{HTML_TYPE1_PATTERN}|#{HTML_TAG_BLOCK_START_PATTERN})|#{TYPE7_LINE_PATTERN})/

      # The same after a line break
      LEADING_TAG_LINE_PATTERN = /\n#{LEADING_TAG_PATTERN}/

      # Text after leading whitespace, a line that cannot start a block
      INDENTED_TEXT_PATTERN = /[ \t]+#{TEXT_START_PATTERN}/

      # Rest of a paragraph line and the text lines after it, up to the first `-->`; a text line continues an
      # open paragraph at any indentation
      TEXT_RUN_PATTERN = /(?:\n[ \t]*#{TEXT_START_PATTERN}(?:(?!-->)[^\n])*+)*+(?:\n[ \t]*)?-->/

      # {CodeBlocks::TEXT_RUN_PATTERN} in a blockquote, where the lines may have its marker
      QUOTED_TEXT_RUN_PATTERN =
        /(?:\n>?[ \t]*#{TEXT_START_PATTERN}(?:(?!-->)[^\n])*+)*+(?:\n>?[ \t]*)?-->/

      # An empty line and the break before it
      BLANK_LINE_PATTERN = /\n\r?\n/

      # Possible opener of a CommonMark HTML block type 1, 3, 4 or 5, which blank lines do not end
      RAW_HTML_OPENER_PATTERN = /<(?:\?|!(?!--)|#{HTML_TYPE1_PATTERN})/

      # {CodeBlocks::FAST_STOP_BODY_PATTERN} anchored at the start of a line
      FAST_STOP_PATTERN = /^#{FAST_STOP_BODY_PATTERN}/

      # {CodeBlocks::FAST_STOP_PATTERN} anchored on a literal newline instead of `^`, so the search can
      # use the string search fast path; the match starts at the newline, one byte before the line start
      FAST_STOP_LINE_PATTERN = /\n#{FAST_STOP_BODY_PATTERN}/

      # Byte of a blockquote marker
      QUOTE_BYTE = '>'.ord

      # Byte of a space
      SPACE_BYTE = ' '.ord

      # Byte of a line feed
      LINE_FEED_BYTE = "\n".ord

      # Byte of a carriage return
      CARRIAGE_BYTE = "\r".ord

      # Byte of `<`
      LT_BYTE = '<'.ord

      # Byte of `!`
      BANG_BYTE = '!'.ord

      # Byte of `?`
      QUESTION_BYTE = '?'.ord

      # Byte of `[`
      BRACKET_BYTE = '['.ord

      # Byte of `#`
      HASH_BYTE = '#'.ord

      # First byte of a placeholder
      PLACEHOLDER_BYTE = 0

      # Byte of a tab
      TAB_BYTE = "\t".ord

      # Indentation that makes a line a paragraph continuation rather than the start of a block
      CONTINUATION_INDENT = 4

      # Tab stop width: a tab advances to the next multiple of it
      TAB_STOP = 4

      # What the block pass makes of a `<`: which HTML block it opens and which line closes that block
      module HtmlBlocks
        private

        # Classify the HTML block the `<` at the current position opens
        #
        # @return [Array, nil] the CommonMark HTML block type and what closes a line of it, nil when the `<`
        #   opens no block
        def html_type
          case byte_at(@off + 1)
          when QUESTION_BYTE then [3, '?>']
          when BANG_BYTE
            head = @text.byteslice(@off, 9).to_s
            if head.start_with?('<!--') then [2, '-->']
            elsif head.start_with?('<![CDATA[') then [5, ']]>']
            elsif letter?(byte_at(@off + 2)) then [4, '>']
            end
          else
            @scanner.pos = @off
            if @scanner.check(/<#{HTML_TYPE1_PATTERN}/)
              [1, HTML_TYPE1_CLOSER_PATTERN]
            elsif (@scanner.pos = @off + 1) && @scanner.check(HTML_TAG_BLOCK_START_PATTERN)
              [6, nil]
            elsif !@paragraph && (@scanner.pos = @off) && @scanner.check(TYPE7_LINE_PATTERN)
              [7, nil]
            end
          end
        end

        # Check whether a byte is an ASCII letter
        #
        # @param byte [Integer, nil] the byte to test
        # @return [Boolean] true for `A` to `Z` and `a` to `z`
        def letter?(byte)
          (65..90).cover?(byte) || (97..122).cover?(byte)
        end

        # End the open HTML block when the line holds its closer
        #
        # @param line [String] the line's text, or the code its placeholder stands for
        # @return [void]
        def close_html(line)
          closer = @html[1]
          return if closer.nil? || !(closer.is_a?(Regexp) ? line.match?(closer) : line.include?(closer))

          close_leaf(@pos)
          @html = nil
        end

        # Open an HTML block at the current position
        #
        # @return [Symbol] `:leaf` when the line opens one, `:none` otherwise
        def try_html
          type = html_type
          return :none unless type

          drop_missed
          close_paragraph
          @html = type
          open_leaf
          close_html(@text.byteslice(@off, @content_end - @off))
          @leaf_started = true
          :leaf
        end

        # Whether the open HTML block, if any, holds the line
        #
        # @return [Boolean] true when the line is HTML content and needs no further starts
        def continue_html
          return false unless @html

          unless @missed
            if @blank && @html[0] >= 6
              leave_html
              return false
            end
            close_html(@text.byteslice(@off, @content_end - @off))
            return true
          end
          leave_html
          false
        end

        # End the open HTML block, if any, before the line
        #
        # @return [void]
        def leave_html
          return unless @html

          close_leaf(@line_start)
          @html = nil
        end
      end

      # The line cursor of the block pass: splits lines and matches the open containers against each line
      # start
      #
      # Holds the byte offsets of the line being read, the column it has reached and the containers it
      # matched; {CodeBlocks::BlockState} decides what the matched line opens.
      module LineMatching
        private

        # Forget the line-local state before reading a line
        #
        # @return [void]
        def reset_line
          @off = 0
          @col = 0
          @consumed = 0
          @indent = 0
          @blank = false
          @missed = false
          @leaf_started = false
          @scan = @text
          @scan_end = 0
        end

        # Match the open containers against the start of the line
        #
        # @return [void]
        def match_containers
          @off = @scan.equal?(@text) ? @line_start : 0
          @col = 0
          @consumed = 0
          @matched = 0
          @containers.each_with_index do |width, index|
            find_nonspace
            indent = @col - @consumed
            if width.zero?
              break if indent >= CONTINUATION_INDENT || byte_at(@off) != QUOTE_BYTE

              consume_quote
            elsif @blank
              break unless @filled[index]
            elsif indent < width
              break
            else
              @consumed += width
              @filled[index] = true
            end
            @matched += 1
          end
          @missed = @matched < @containers.size
          find_nonspace
          @indent = @col - @consumed
        end

        # Consume a blockquote marker and the one column of whitespace after it; the other columns of a tab
        # stay as the indentation of what follows
        #
        # @return [void]
        def consume_quote
          @consumed = @col + 1
          @off += 1
          @col = @consumed
          byte = byte_at(@off)
          return unless [SPACE_BYTE, TAB_BYTE].include?(byte)

          @consumed += 1
          return if byte == TAB_BYTE

          @off += 1
          @col = @consumed
        end

        # Move to the next non-blank byte of the line, or to its end when the line is blank
        #
        # @return [void]
        def find_nonspace
          scan = @scan
          while @off < @scan_end
            byte = scan.getbyte(@off)
            break unless [SPACE_BYTE, TAB_BYTE].include?(byte)

            @col += byte == TAB_BYTE ? TAB_STOP - (@col % TAB_STOP) : 1
            @off += 1
          end
          @blank = @off >= @scan_end
        end

        # Byte of the line being matched at a byte offset
        #
        # @param offset [Integer] byte offset in the line
        # @return [Integer, nil] the byte, nil past the line's end
        def byte_at(offset)
          @scan.getbyte(offset)
        end

        # Check whether the line before its break ends with a byte
        #
        # @param byte [Integer] the byte the line may end with
        # @return [Boolean] true when the line is not empty and ends with it
        def last_byte_is?(byte)
          @content_end > @line_start && @text.getbyte(@content_end - 1) == byte
        end

        # Open the list item whose marker was just matched and move past it
        #
        # @param marker [String] the matched list marker
        # @return [void]
        def open_item(marker)
          @off += marker.bytesize
          @col += marker.bytesize
          spaces = 0
          while spaces < 5
            byte = byte_at(@off)
            break unless [SPACE_BYTE, TAB_BYTE].include?(byte)

            spaces += byte == TAB_BYTE ? TAB_STOP - (@col % TAB_STOP) : 1
            @col += byte == TAB_BYTE ? TAB_STOP - (@col % TAB_STOP) : 1
            @off += 1
          end
          blank_item = @off >= @scan_end
          padding = blank_item || spaces >= 5 || spaces < 1 ? marker.bytesize + 1 : marker.bytesize + spaces
          @consumed = @consumed + @indent + padding
          @containers[@matched] = @indent + padding
          @filled[@matched] = !blank_item
          @matched += 1
          find_nonspace
          @indent = @col - @consumed
        end

        # Check whether a list marker is followed by whitespace or the line end
        #
        # @param marker [String] the matched list marker
        # @return [Boolean] true when it is
        def marker_opened?(marker)
          byte = byte_at(@off + marker.bytesize)
          byte.nil? || byte == LINE_FEED_BYTE || byte == CARRIAGE_BYTE || byte == SPACE_BYTE || byte == TAB_BYTE
        end
      end

      # The answer of the block pass to a comment: where its `-->` must precede
      #
      # The answer holds for every comment of the same leaf block, so it is kept until the scan leaves the block.
      module CommentLimits
        # Decide what the comment at a byte offset becomes, the scanner left past it
        #
        # @param scanner [StringScanner] scan of the content, placed past the comment's `<!--`
        # @param start [Integer] byte offset of the comment's `<!--`
        # @return [String, nil, Symbol] '' when the comment is removed, nil when it stays as text,
        #   :exhausted when no `-->` remains after it, so no later comment can close either
        def comment_step(scanner, start)
          @next_end = @text.byteindex('-->', start + 4) if @next_end < start + 4
          return :exhausted if @next_end.nil?
          return nil if start < @plain_until

          track_comment_line(start)
          if comment_closes?(start)
            if raw_html_open?(@scan_line_start)
              hole = code_hole(start)
              return nil if hole && hole < @next_end && in_raw_html?(start)
            end
          else
            limit = comment_limit(start)
            if limit && @next_end + 3 > limit
              @plain_until = limit
              return nil
            end
          end

          scanner.pos = @removed_until = @next_end + 3
          track_crossing(start) if @next_end > @scan_line_end && @next_end > next_blank_line
          @first_tag = @text.byteindex('<', @removed_until) if start == @first_tag
          ''
        end

        private

        # Start with no line, chunk, limit or raw HTML block known
        #
        # @return [void]
        def start_limits
          @limit = 0
          @html_column = nil
          @limit_in_raw_html = false
          @next_end = -1
          @plain_until = 0
          @removed_until = 0
          @crossing_start = 0
          @crossing_end = 0
          @last_crossing_end = 0
          @next_blank_line = -1
          @chunk_end = 0
          @chunk_start = 0
          @chunk_blank = nil
          @chunk_stop = 0
          @first_tag = -1
          @leading_tag = -1
          @html_end = 0
          @html_hole = nil
          @hole = -1
          @raw_html_start = nil
          @raw_html_ends = {}
          @last_raw_html_end = -1
          @prefix_end = -1
          @prefix_line_end = -1
          line_end = @text.byteindex("\n") || 0
          crlf = line_end.positive? && @text.getbyte(line_end - 1) == CARRIAGE_BYTE
          @blank_line = crlf ? BLANK_LINE_PATTERN : "\n\n"
          @scan_line_start = 0
          @scan_line_end = -1
          @stop_from = nil
          @stop = nil
        end

        # Whether a comment closes at its first `-->` without the block pass deciding it
        #
        # It does when the `-->` is on the comment's own line, when only up to three spaces precede the comment
        # on its line, when the comment opens its own block in a blockquote, when its line is inside a type 6
        # HTML block and the `-->` comes before the blank line that ends the block, or when it is in a paragraph
        # that no line before the `-->` can end.
        #
        # @param start [Integer] byte offset of the comment's `<!--`
        # @return [Boolean] true when the comment surely closes there
        def comment_closes?(start)
          return true if @next_end < @scan_line_end
          return true if start - @scan_line_start < CONTINUATION_INDENT &&
                         @text.byteindex(/[^ ]/, @scan_line_start) == start

          enter_chunk if @scan_line_start >= @chunk_end
          return @next_end < html_hole if @scan_line_start < @html_end
          return true if start == @first_tag && quoted_own_line?
          return true if @scan_line_start.between?(@removed_until, @first_tag) && item_comment_closes?
          return false unless @scan_line_start < @chunk_stop || paragraph_line?

          stop = next_stop(@scan_line_end)
          return true if stop.nil? || @next_end <= stop

          quoted = @text.getbyte(@scan_line_start) == QUOTE_BYTE
          @scanner.pos = @scan_line_end
          !@scanner.match?(quoted ? QUOTED_TEXT_RUN_PATTERN : TEXT_RUN_PATTERN).nil?
        end

        # Whether the comment starts an unindented bullet item and every line up to its `-->` stays in that item
        #
        # @return [Boolean] true when it does
        def item_comment_closes?
          @scanner.pos = @scan_line_start
          !@scanner.match?(ITEM_COMMENT_PATTERN).nil?
        end

        # Whether only a blockquote marker and up to four spaces precede the comment on its line
        #
        # @return [Boolean] true when they do
        def quoted_own_line?
          @scanner.pos = @scan_line_start
          !@scanner.match?(QUOTED_COMMENT_LINE_PATTERN).nil?
        end

        # Check whether the comment's line continues or starts a paragraph in the chunk {#enter_chunk} found
        #
        # It does when the line cannot start a block, or has text after its marker, and no `<` before it can have
        # opened an HTML block. A `<` with text before it on its line opens none, and neither does one that
        # cannot open a block, so only {#leading_tag}, the first `<` that can open a block with only whitespace
        # and markers before it, can refuse a line past the first `<`. The `<` of a removed comment opens none
        # past the line that comment ends on.
        # An indented text line also continues the paragraph of a marker line right before it: text cannot open
        # a block and indented code cannot interrupt a paragraph.
        #
        # @return [Boolean] true when it does
        def paragraph_line?
          return false if @scan_line_start < @removed_until
          return false if @scan_line_start > @first_tag && (@first_tag.negative? || @scan_line_start > leading_tag)
          return true if next_stop(@scan_line_start) != @scan_line_start

          @scanner.pos = @scan_line_start
          return true if @scanner.match?(MARKER_TEXT_LINE_PATTERN)
          return false unless @scan_line_start > @chunk_start + 1 && @scanner.match?(INDENTED_TEXT_PATTERN)

          @scanner.pos = (@text.byterindex("\n", char_start(@scan_line_start - 2)) || -1) + 1
          return false if @scanner.pos < @removed_until

          !@scanner.match?(MARKER_TEXT_LINE_PATTERN).nil?
        end

        # The first `<` that can open an HTML block, with only whitespace and markers before it on its line,
        # cached: a `<` that cannot open a block, like a tag followed by text on its line, is skipped
        #
        # @return [Integer] its byte offset, the content's end when there is none
        def leading_tag
          return @leading_tag if @leading_tag >= @chunk_start

          @scanner.pos = @chunk_start
          @leading_tag = if @scanner.match?(LEADING_TAG_PATTERN)
                           @chunk_start
                         else
                           @text.byteindex(LEADING_TAG_LINE_PATTERN, @chunk_start) || @text.bytesize
                         end
        end

        # Find the chunk between two empty lines that holds the comment's line
        #
        # An empty line ends every paragraph and HTML block but the ones {CodeBlocks::RAW_HTML_OPENER_PATTERN}
        # opens or a comment that runs across it. Up to `@chunk_stop`, the first line that can start a block, the
        # lines from the chunk's start are one paragraph. When the chunk starts with a type 6 HTML block at
        # column 0, `@html_end` is the blank or whitespace-only line that ends it, or the content's end, and it
        # is the limit of every comment inside the block.
        #
        # @return [void]
        def enter_chunk
          @chunk_blank = blank_line_before(@scan_line_start)
          @chunk_start = line_after_blank(@chunk_blank)
          clean = @chunk_start >= @removed_until && !raw_html_open?(@chunk_start)
          @first_tag = clean ? @text.byteindex('<', @chunk_start) : -1
          @chunk_stop = clean ? next_stop(@chunk_start) || @text.bytesize : 0
          @chunk_end = next_blank_line
          @scanner.pos = @chunk_start
          html = @first_tag == @chunk_start && @scanner.match?(HTML_BLOCK_CHUNK_PATTERN)
          @html_end = html ? @text.byteindex(BLANK_OR_SPACES_LINE_PATTERN, @chunk_start) || @text.bytesize : 0
          @html_hole = nil
          return unless html

          @limit = @html_end
          @html_column = 0
          @limit_in_raw_html = false
        end

        # The first code block placeholder at or after a byte offset whose code holds a `-->`, cached: the
        # comment scan only moves forward, so one found for an earlier offset holds for any offset before it
        #
        # A `-->` inside a code block is invisible to the comment's end search, so the placeholder ends the
        # limit of a comment before it: the comment is kept as text, as it was before the code was hidden.
        #
        # @param from [Integer] byte offset to search from
        # @return [Integer, nil] byte offset of the placeholder, nil when there is none
        def code_hole(from)
          return nil if @hole >= @text.bytesize
          return @hole if @hole >= from

          loop do
            found = @text.byteindex(CODE_BLOCK_LINE_PATTERN, from)
            if found.nil?
              @hole = @text.bytesize
              return nil
            end

            @scanner.pos = found
            if @code_blocks[@scanner.check(CODE_BLOCK_LINE_PATTERN)[/\d+/].to_i].to_s.include?('-->')
              @hole = found
              return found
            end
            from = found + 1
          end
        end

        # The end of the type 6 chunk block for the comment's line: the line that ends the block, or the
        # first code block placeholder after that line whose code holds a `-->`, cached per chunk
        #
        # Such a placeholder ends the limit of a comment before it, as {#code_hole} explains.
        #
        # @return [Integer] byte offset of the placeholder or of the line that ends the block
        def html_hole
          return @html_hole if @html_hole && @html_hole >= @scan_line_start

          hole = code_hole(@scan_line_start)
          @html_hole = hole && hole < @html_end ? hole : @html_end
        end

        # The first empty line after the comment's line, cached until the scan passes it
        #
        # @return [Integer] byte offset of the break before the empty line, the content's end when there is none
        def next_blank_line
          return @next_blank_line if @next_blank_line >= @scan_line_start

          @next_blank_line = @text.byteindex(@blank_line, @scan_line_start) || @text.bytesize
        end

        # The start of the character a byte offset is in, as `byterindex` raises inside of a multibyte character
        #
        # @param offset [Integer] byte offset in the content
        # @return [Integer] byte offset of the character's first byte
        def char_start(offset)
          offset -= 1 while offset.positive? && @text.getbyte(offset) & 0xC0 == 0x80
          offset
        end

        # The last empty line before a byte offset
        #
        # @param offset [Integer] byte offset to search back from
        # @return [Integer, nil] byte offset of the break before the empty line, nil when there is none
        def blank_line_before(offset)
          @text.byterindex(@blank_line, char_start(offset - 1)) if offset.positive?
        end

        # The start of the line after an empty one
        #
        # @param blank [Integer, nil] byte offset of the break before the empty line
        # @return [Integer] byte offset of the line start, the content's start when there is no empty line
        def line_after_blank(blank)
          blank ? @text.byteindex("\n", blank + 1) + 1 : 0
        end

        # Remember the comment just removed, which runs across an empty line, and where the one before it ended
        #
        # @param start [Integer] byte offset of the comment's `<!--`
        # @return [void]
        def track_crossing(start)
          @last_crossing_end = @crossing_end
          @crossing_start = start
          @crossing_end = @removed_until
        end

        # Continue the block pass at the last line before the comment where nothing is open, if it is ahead
        #
        # An unindented line after an empty one leaves every container and every block that the empty line did not
        # end, but for an HTML block or a comment that runs across it. A line inside the last such comment is
        # passed over; those before the end of an earlier one are not told apart, so the pass stays where it is.
        #
        # @return [void]
        def skip_closed_blocks
          line = @chunk_start
          blank = @chunk_blank
          while line > @pos
            held = [SPACE_BYTE, TAB_BYTE, PLACEHOLDER_BYTE, LINE_FEED_BYTE, CARRIAGE_BYTE].include?(@text.getbyte(line))
            unless held || (line > @crossing_start && line < @crossing_end)
              restart_at(line) if line >= @last_crossing_end && line > @last_raw_html_end
              return
            end

            blank = blank_line_before(blank)
            line = line_after_blank(blank)
          end
        end

        # Whether an HTML block that empty lines do not end may still be open at a line start
        #
        # @param line_start [Integer] byte offset of the line start
        # @return [Boolean] false when every possible opener before the line has its closer before it
        def raw_html_open?(line_start)
          @raw_html_start ||= @text.byteindex('<') || @text.bytesize
          while @raw_html_start < line_start
            return true if raw_html_end(@raw_html_start) >= line_start

            @raw_html_start = @text.byteindex('<', @raw_html_start + 1) || @text.bytesize
          end
          false
        end

        # The first closer after a possible opener, kept per closer so that openers sharing one search it once
        #
        # @param opener [Integer] byte offset of the opener's `<`
        # @return [Integer] byte offset of the closer, the content's end when there is none, or the offset
        #   itself when it is no opener, as after text on its line
        def raw_html_end(opener)
          @scanner.pos = opener
          return opener unless @scanner.match?(RAW_HTML_OPENER_PATTERN) && opener == line_prefix_end(opener)

          closer = case @text.getbyte(opener + 1)
                   when QUESTION_BYTE then '?>'
                   when BANG_BYTE then @text.getbyte(opener + 2) == BRACKET_BYTE ? ']]>' : '>'
                   else HTML_TYPE1_CLOSER_PATTERN
                   end
          found = @raw_html_ends[closer]
          return found if found && found > opener

          found = @text.byteindex(closer, opener + 1) || @text.bytesize
          @last_raw_html_end = found if found > @last_raw_html_end
          @raw_html_ends[closer] = found
        end

        # The end of the whitespace and markers that start the line of a byte offset, found once per line
        #
        # @param offset [Integer] byte offset in the line, never before that of the last call
        # @return [Integer] byte offset of the line's first text
        def line_prefix_end(offset)
          return @prefix_end if offset <= @prefix_line_end

          line_start = (@text.byterindex("\n", offset) || -1) + 1
          @prefix_line_end = @text.byteindex("\n", offset) || @text.bytesize
          @scanner.pos = line_start
          @prefix_end = line_start + @scanner.match?(LINE_PREFIX_PATTERN)
        end

        # Continue the block pass at a line start, with nothing open
        #
        # @param line_start [Integer] byte offset of the line start
        # @return [void]
        def restart_at(line_start)
          @pos = line_start
          @containers.clear
          @filled.clear
          @paragraph = false
          @html = nil
          @leaf_id = nil
        end

        # The first line at or after a byte offset that {CodeBlocks::FAST_STOP_PATTERN} matches, cached
        #
        # The cached answer holds for any query at or after the last query and at or before the answer,
        # so a scan that walks forward over the same lines pays for the search once.
        #
        # @param from [Integer] byte offset to search from
        # @return [Integer, nil] offset of that line start, nil when no line matches
        def next_stop(from)
          return @stop if @stop_from && from >= @stop_from && (@stop.nil? || from <= @stop)

          @stop_from = from
          return @stop = @text.byteindex(FAST_STOP_PATTERN, from) if from.zero?

          from -= 1 if @text.getbyte(from - 1) == LINE_FEED_BYTE
          @stop = @text.byteindex(FAST_STOP_LINE_PATTERN, from)&.succ
        end

        # Remember the line of the comment at a byte offset, found once per line
        #
        # @param start [Integer] byte offset of the comment's `<!--`
        # @return [void]
        def track_comment_line(start)
          return if start <= @scan_line_end

          @scan_line_start = (@text.byterindex("\n", start) || -1) + 1
          @scan_line_end = @text.byteindex("\n", start) || @text.bytesize
        end

        # The byte offset the `-->` of the comment at a byte offset must precede
        #
        # A comment that starts its own line runs to its `-->` wherever that is, except after a list marker:
        # there CommonMark ends the comment with its item, so the limit is the end of the comment's own block.
        #
        # @param offset [Integer] byte offset of the comment's `<!--`
        # @return [Integer, nil] offset of the end of the block holding the comment, nil when the
        #   comment starts its own line and runs to its `-->` wherever that is
        def comment_limit(offset)
          if offset < @limit
            return nil if own_line?(offset)

            return @limit == @html_end ? html_hole : @limit
          end

          read_comment_line
          if offset == @off && @indent < CONTINUATION_INDENT
            return nil unless @text.byteslice(@line_start, offset - @line_start).match?(/[-+*\d]/)

            leaf = @leaf_id
            read_line while @leaf_id == leaf && @pos < @text.bytesize
            return @leaf_id == leaf ? @text.bytesize : @leaf_closed_at
          end

          @html_column = @html && @consumed
          @limit_in_raw_html = @html && @html.first < 6
          @limit = leaf_limit
        end

        # Bring the block pass past the comment's line
        #
        # @return [void]
        def read_comment_line
          skip_closed_blocks
          fast_forward(@scan_line_start) if @containers.empty? && @html.nil?
          read_line while @pos <= @scan_line_start
        end

        # Whether an HTML block that empty lines do not end holds the line of a comment that starts its own line
        #
        # {#raw_html_open?} only says that one may be open, as leaving a container ends the block in it. Outside of
        # every HTML block the comment opens a block of its own.
        #
        # @param start [Integer] byte offset of the comment's `<!--`
        # @return [Boolean] true when one does
        def in_raw_html?(start)
          return @limit_in_raw_html if start < @limit

          read_comment_line
          !@leaf_started && (@html.nil? || @html.first < 6)
        end

        # Check whether a comment in the leaf block of the kept limit starts its own line
        #
        # Only one in an HTML block can: in a paragraph it would have ended the paragraph.
        #
        # @param offset [Integer] byte offset of the comment's `<!--`
        # @return [Boolean] true when only indentation and blockquote markers precede it
        def own_line?(offset)
          return false unless @html_column

          prefix = @text.byteslice(@scan_line_start, offset - @scan_line_start)
          prefix.match?(/\A[ >]*\z/) && prefix.size - @html_column < CONTINUATION_INDENT
        end

        # The end of the leaf block holding the line just read, reading forward until that leaf closes
        #
        # A line that opens a comment block holds the limit of its later comments, as the text before them is
        # inside that block's own comment.
        #
        # @return [Integer] the limit
        def leaf_limit
          leaf = @leaf_id
          return @pos if leaf.nil? || (@leaf_started && @html&.first == 2)

          while @pos < @text.bytesize
            fast_run_to_stop if @paragraph
            break if @pos >= @text.bytesize

            read_line
            return @leaf_closed_at if @leaf_id != leaf
          end
          @text.bytesize
        end

        # Skip lines that only continue the paragraph, without reading them, up to the comment's line
        #
        # Only valid with no container and no HTML block open; a line that can open a block or end the
        # paragraph ends the skip and is read normally.
        #
        # @param target [Integer] byte offset of the comment's line
        # @return [void]
        def fast_forward(target)
          while @pos < target
            stop = next_stop(@pos)
            stop = target if stop.nil? || stop > target
            apply_boring_run(stop) if stop > @pos
            break if stop >= target

            read_line
            break if @containers.any? || @html
          end
        end

        # Place a run of lines that only continue the paragraph into the paragraph
        #
        # @param stop [Integer] byte offset of the line after the run
        # @return [void]
        def apply_boring_run(stop)
          unless @paragraph
            @paragraph = true
            open_leaf
          end
          @pos = stop
        end

        # Skip the lines up to the next one that can end the paragraph or open a block, without reading them
        #
        # Only valid with an open paragraph, which such lines continue in any container; the stop line itself
        # is left to be read normally, as it may only continue the paragraph after all.
        #
        # @return [void]
        def fast_run_to_stop
          stop = next_stop(@pos)
          apply_boring_run(stop.nil? ? @text.bytesize : stop) if stop.nil? || stop > @pos
        end
      end

      # Where the block pass of a comment scan stands: the containers, the open HTML block and the open
      # paragraph at the line the pass has reached
      #
      # The pass reads each line of the content at most once, forward only, and answers which byte offset the
      # `-->` of a comment must precede: the end of the leaf block holding the comment. A comment that starts
      # its own line is an HTML block comment and has no such end.
      class BlockState
        include HtmlBlocks
        include LineMatching
        include CommentLimits

        # Start before the first line, with no container, HTML block or paragraph open
        #
        # @param text [String] markdown content with code blocks replaced by placeholders
        # @param code_blocks [Array<String>] original code blocks by placeholder index, as a code block's
        #   placeholder starts its line where the block's first line may have been indented
        def initialize(text, code_blocks)
          @text = text
          @code_blocks = code_blocks
          @scanner = StringScanner.new(text)
          @pos = 0
          @containers = []
          @filled = []
          @matched = 0
          @paragraph = false
          @html = nil
          @leaf_id = nil
          @next_leaf_id = 0
          @leaf_at_line_start = nil
          @leaf_closed_at = 0
          @line_start = 0
          @content_end = 0
          @break_run_end = 0
          start_limits
          reset_line
        end

        private

        # Read the next line and update the containers, the open HTML block and the open paragraph
        #
        # @return [void]
        def read_line
          text = @text
          reset_line
          @leaf_at_line_start = @leaf_id
          @line_start = @pos
          line_end = (text.byteindex("\n", @pos) || (text.bytesize - 1)) + 1
          @pos = line_end
          @content_end = line_end
          @content_end -= 1 if last_byte_is?(LINE_FEED_BYTE)
          @content_end -= 1 if last_byte_is?(CARRIAGE_BYTE)
          @scan_end = @content_end
          return read_placeholder_line if placeholder_line?

          match_containers
          return if continue_html

          try_starts
          finish_line unless @leaf_started
        end

        # Check whether the line is a code block placeholder
        #
        # @return [Boolean] true when the line holds only a code block placeholder
        def placeholder_line?
          return false unless @text.getbyte(@line_start) == PLACEHOLDER_BYTE

          @scanner.pos = @line_start
          !@scanner.check(CODE_BLOCK_LINE_PATTERN).nil?
        end

        # Read a code block placeholder line: its containers are those of the block's original first line and
        # its leaf is the code itself, which closes the paragraph before it. Inside an open HTML block a
        # placeholder whose code holds a `-->` ends the leaf before it: the `-->` is invisible to the comment's
        # end search, so a comment before the placeholder is kept as text. A comment block goes on past it to a
        # visible `-->`, as its text and the code are all hidden.
        #
        # @return [void]
        def read_placeholder_line
          @scanner.pos = @line_start
          code = @code_blocks[@scanner.check(CODE_BLOCK_LINE_PATTERN)[/\d+/].to_i].to_s
          stand_in = code[/\A[^\r\n]*/]
          @scan = stand_in
          @scan_end = stand_in.bytesize
          match_containers
          if @html && !@missed
            return if @html.first == 2

            close_leaf(@line_start) if code.include?('-->')
            open_leaf if code.include?('-->')
            return close_html(code)
          end

          leave_html
          drop_missed
          close_paragraph
          open_leaf
          close_leaf(@pos)
          @leaf_started = true
        end

        # Try the block starts at the current position, pushing containers until a leaf or no start matches
        #
        # @return [void]
        def try_starts
          loop do
            break if @blank || @indent >= CONTINUATION_INDENT

            byte = byte_at(@off)
            break unless byte && byte < 128 && MAYBE_SPECIAL_BYTES.include?(byte.chr)

            break unless try_start == :container
          end
        end

        # Try one block start at the current position
        #
        # @return [Symbol] `:container` when a container opened and more starts may follow, `:leaf` when a
        #   leaf opened, `:none` otherwise
        def try_start
          case byte_at(@off)
          when QUOTE_BYTE then open_quote
          when HASH_BYTE then try_heading
          when LT_BYTE then try_html
          else try_line_start
          end
        end

        # Open a blockquote at the current position
        #
        # @return [Symbol] `:container`
        def open_quote
          drop_missed
          close_paragraph
          @containers[@matched] = 0
          @filled[@matched] = true
          @matched += 1
          consume_quote
          find_nonspace
          @indent = @col - @consumed
          :container
        end

        # Open an ATX heading at the current position
        #
        # @return [Symbol] `:leaf` when the line is a heading, `:none` otherwise
        def try_heading
          @scanner.pos = @off
          return :none unless @scanner.check(ATX_HEADING_MARKER_PATTERN)

          drop_missed
          close_paragraph
          open_leaf
          close_leaf(@pos)
          @leaf_started = true
          :leaf
        end

        # Try the setext underline, thematic break and list item starts at the current position
        #
        # @return [Symbol] `:container` when a list item opened, `:leaf` when a leaf opened, `:none` otherwise
        def try_line_start
          @scanner.pos = @off
          if @paragraph && !@missed && @scanner.check(SETEXT_UNDERLINE_PATTERN)
            drop_missed
            close_paragraph
            open_leaf
            close_leaf(@pos)
            @leaf_started = true
            return :leaf
          end
          if thematic_break?
            drop_missed
            close_paragraph
            open_leaf
            close_leaf(@pos)
            @leaf_started = true
            return :leaf
          end
          try_list_item
        end

        # Check whether the rest of the line is a thematic break
        #
        # A run that is no break has none in it either, so a line of nested list markers reads it once.
        #
        # @return [Boolean] true when it is
        def thematic_break?
          return false if @off < @break_run_end
          return true if @scanner.match?(THEMATIC_BREAK_PATTERN)

          @break_run_end = @off + @scanner.match?(THEMATIC_BREAK_RUN_PATTERN).to_i
          false
        end

        # Open a list item at the current position, if the line starts one
        #
        # An ordinal other than 1 and an empty item cannot interrupt an open paragraph.
        #
        # @return [Symbol] `:container` when the item opened, `:none` otherwise
        def try_list_item
          marker = @scanner.check(LIST_MARKER_PATTERN)
          return :none unless marker
          return :none unless marker_opened?(marker)
          return :none if @paragraph && !@missed && !interrupting_item?(marker)

          drop_missed
          close_paragraph
          open_item(marker)
          :container
        end

        # Check whether a marker can interrupt the open paragraph
        #
        # @param marker [String] the matched list marker
        # @return [Boolean] true when text follows the marker on the line and, for an ordinal, it is 1
        def interrupting_item?(marker)
          rest = @text.byteslice(@off + marker.bytesize, @content_end - @off - marker.bytesize).to_s
          rest.match?(/\A[ \t]*\S/) && (marker.match?(/\A[-+*]/) || marker.delete('.)').to_i == 1)
        end

        # Drop the containers the line did not match, as the first block start does
        #
        # @return [void]
        def drop_missed
          return unless @missed

          @containers.slice!(@matched..)
          @filled.slice!(@matched..)
          @missed = false
        end

        # Place the line in the paragraph it continues or starts, after no start matched
        #
        # @return [void]
        def finish_line
          return if @missed && @paragraph && !@blank

          drop_missed
          if @blank
            close_paragraph
          elsif !@paragraph
            open_leaf
            if @indent >= CONTINUATION_INDENT
              close_leaf(@pos)
            else
              @paragraph = true
            end
          end
        end

        # Close the open paragraph at the line start
        #
        # @return [void]
        def close_paragraph
          return unless @paragraph

          @paragraph = false
          close_leaf(@line_start)
        end

        # Start a new leaf at the line start
        #
        # @return [void]
        def open_leaf
          @leaf_id = @next_leaf_id
          @next_leaf_id += 1
        end

        # End the open leaf at a byte offset
        #
        # @param offset [Integer] byte offset where the leaf ends
        # @return [void]
        def close_leaf(offset)
          @leaf_closed_at = offset if @leaf_id == @leaf_at_line_start
          @leaf_id = nil
        end
      end

      private_constant :FENCE_OPENING_PATTERN, :BLOCKQUOTE_PREFIX_PATTERN, :LIST_MARKER_PATTERN, :LIST_ITEM_PATTERN,
        :LIST_ITEM_COL_PATTERN,
        :ATX_HEADING_MARKER_PATTERN, :ATX_HEADING_PATTERN, :CODE_PLACEHOLDER_PATTERN, :CODE_BLOCK_PLACEHOLDER_PATTERN,
        :CODE_BLOCK_LINE_PATTERN, :INLINE_CODE_PLACEHOLDER_PATTERN, :INLINE_CODE_PATTERN,
        :COMMENT_OR_BACKTICK_PATTERN, :BACKTICK_PATTERN, :BACKTICK_BYTE, :HTML_BLOCK_TAGS,
        :HTML_TAG_BLOCK_START_PATTERN, :HTML_TYPE1_PATTERN, :HTML_TYPE1_CLOSER_PATTERN, :TYPE7_ATTR_PATTERN,
        :TYPE7_LINE_PATTERN, :THEMATIC_BREAK_PATTERN, :THEMATIC_BREAK_RUN_PATTERN, :SETEXT_UNDERLINE_PATTERN,
        :MAYBE_SPECIAL_BYTES, :QUOTE_BYTE, :SPACE_BYTE, :LINE_FEED_BYTE, :CARRIAGE_BYTE, :LT_BYTE, :BANG_BYTE,
        :QUESTION_BYTE, :BRACKET_BYTE, :HASH_BYTE, :TAB_BYTE, :PLACEHOLDER_BYTE, :CONTINUATION_INDENT, :TAB_STOP,
        :FAST_STOP_BODY_PATTERN, :TEXT_START_PATTERN, :MARKER_TEXT_LINE_PATTERN, :TEXT_RUN_PATTERN,
        :QUOTED_TEXT_RUN_PATTERN, :BLANK_LINE_PATTERN, :RAW_HTML_OPENER_PATTERN, :FAST_STOP_PATTERN,
        :FAST_STOP_LINE_PATTERN, :QUOTED_COMMENT_LINE_PATTERN, :ITEM_COMMENT_PATTERN, :HTML_BLOCK_CHUNK_PATTERN,
        :BLANK_OR_SPACES_LINE_PATTERN, :LINE_PREFIX_PATTERN, :LEADING_TAG_PATTERN, :LEADING_TAG_LINE_PATTERN,
        :INDENTED_TEXT_PATTERN, :HtmlBlocks, :LineMatching, :CommentLimits, :BlockState

      private

      # Run a transformation on content with code replaced by placeholders, then restore the code
      #
      # @param content [String] markdown content
      # @param block_code [Proc, nil] maps each code block before it is protected
      # @param remove_comments [Boolean, nil] remove HTML comments outside code, in the same scan that finds
      #   inline code, as a comment that starts first hides backticks inside it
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
      # Scans once. A comment that starts its own line (its line holds only indentation and blockquote or list
      # markers before it) is an HTML block comment and ends at the first `-->` wherever that is. Any other
      # comment ends at the first `-->` before the end of the block that holds it: its paragraph, the HTML
      # block it sits in, or its line when that is a heading. A comment with no such end is text up to that
      # end, and only the first `<!--` on a line can start a block, as the text before any later one holds a
      # `<`. A comment with no `-->` after it at all ends the search for comments, as no later `<!--` can be
      # closed either.
      #
      # @param text [String] markdown content
      # @param code_blocks [Array<String>] original code blocks by placeholder index
      # @yieldparam span [String] inline code span
      # @yieldreturn [String] replacement for the span
      # @return [String] content without comments and with inline code spans replaced
      def remove_comments_and_replace_inline_code(text, code_blocks, &)
        scanner = StringScanner.new(text, fixed_anchor: true)
        state = BlockState.new(text, code_blocks)
        out = +''
        copied = 0
        start_pattern = COMMENT_OR_BACKTICK_PATTERN

        while scanner.skip_until(start_pattern)
          start = scanner.pos - scanner.matched_size

          if text.getbyte(start) == BACKTICK_BYTE
            scanner.pos = start
            replacement = inline_code_replacement(text, scanner, start, &)
            next scanner.pos += 1 if replacement.nil?
          else
            replacement = state.comment_step(scanner, start)
            next if replacement.nil?
            next start_pattern = BACKTICK_PATTERN if replacement == :exhausted
          end

          out << text.byteslice(copied, start - copied) << replacement
          copied = scanner.pos
        end

        out << text.byteslice(copied..)
      end

      # The replacement for the inline code span starting at a byte offset, the scanner left past the span
      #
      # @param text [String] markdown content
      # @param scanner [StringScanner] scan of the content, placed at the span's start
      # @param start [Integer] byte offset of the span's first backtick
      # @yieldparam span [String] inline code span
      # @yieldreturn [String] replacement for the span
      # @return [String, nil] the replacement, nil when no span starts at the offset
      def inline_code_replacement(text, scanner, start)
        return nil unless scanner.skip(INLINE_CODE_PATTERN)

        yield(text.byteslice(start, scanner.pos - start))
      end

      # Replace fenced and indented code blocks
      #
      # Indented lines count as code only after a blank line and outside lists, where they would otherwise be paragraph
      # or list item continuations. A blockquote inside a list item holds its own content: the item's list does not
      # reach into it, and resumes when the quote ends. Once a fence closed inside such a quote, the lines after it are
      # measured against the item's text column: up to three columns past it they belong to the item, four or more
      # columns past it are indented code, until a line ends the item. A blockquote indented less than the item's text
      # is outside the item and does not hold its list. Code inside blockquotes is detected after the `>` markers.
      #
      # @param content [String] markdown content
      # @yieldparam code [String] code block lines without the final line break
      # @yieldreturn [String] replacement for the code block
      # @return [String] content with code blocks replaced
      def replace_code_blocks(content, &replacement)
        out = +''
        code = +''
        fence = nil
        fence_depth = depth = 0
        item_col = quoted_col = nil
        held_items = []
        prev_blank = true
        prev_lazy = false
        frozen = false

        content.each_line do |line|
          quote = line.start_with?('>', ' ') ? line[BLOCKQUOTE_PREFIX_PATTERN] : ''
          body = quote.empty? ? line : line.delete_prefix(quote)
          was_lazy = prev_lazy
          prev_lazy = quote.empty? && line.match?(/\A[ \t]+\S/)
          new_depth = quote.count('>')
          prev_blank ||= new_depth > depth
          fence = nil if new_depth < fence_depth
          if new_depth != depth
            quoted_col =
              if new_depth > depth
                park_items(quote, depth, new_depth, item_col, held_items)
              else
                hand_back(depth, new_depth, held_items, quoted_col)
              end
            frozen = held_items.last == false
            depth = new_depth
          end
          col = quoted_col

          if fence
            code << line
            if depth == fence_depth && closing_fence?(body, fence)
              arm_held(held_items, fence_depth)
              fence = nil
            end
            prev_blank = true
            next
          end

          if holds_line?(item_col, col, frozen, was_lazy) && (prev_blank || !code.empty?) &&
             indented_code?(body, col)
            code << line
            next
          end

          quoted_col = item_col_after(body, quoted_col, prev_blank) if quoted_col && !body.strip.empty?
          new_col = item_col_after(body, item_col, prev_blank)
          item_col = new_col if !frozen || new_col.nil?

          if (fence = fence_opening(body))
            fence_depth = depth
            code << line
            next
          end

          out << replace_lines(code, &replacement) << line
          code = +''
          prev_blank = body.strip.empty? || (col && atx_heading?(body, col))
        end

        out << replace_lines(code, &replacement)
      end

      # Park the open item as each new blockquote opens, and end its list for the lines outside
      #
      # A quote whose marker sits at or past the open item's text column holds that item: its column is parked as a
      # candidate, not yet armed. Any other quote does not hold the item.
      #
      # @param quote [String] the line's blockquote markers
      # @param depth [Integer] the previous quote depth
      # @param new_depth [Integer] the new quote depth
      # @param item_col [Integer, nil] text column of the open item, nil when no item is open
      # @param held_items [Array] the per-level hold state
      # @return [nil] no column measures the lines outside the quotes
      def park_items(quote, depth, new_depth, item_col, held_items)
        (depth...new_depth).each do |level|
          if item_col && quote_marker_col(quote, level) >= item_col
            held_items.push([item_col, false])
          else
            held_items.push(item_col ? false : nil)
          end
        end
        nil
      end

      # Hand back the column of the item whose quote closed, as quotes close
      #
      # Only the item that held the innermost closed quote hands back its column, and only once a fence closed inside
      # that quote: the fence is what ends the item's list, and the column measures the lines after the quote.
      #
      # @param depth [Integer] the previous quote depth
      # @param new_depth [Integer] the new quote depth
      # @param held_items [Array] the per-level hold state
      # @param quoted_col [Integer, nil] the column currently measuring lines outside the quotes
      # @return [Integer, nil] the column measuring lines outside the quotes now
      def hand_back(depth, new_depth, held_items, quoted_col)
        (depth - 1).downto(new_depth) do |level|
          held = held_items.pop
          return held[0] if level == new_depth && held.is_a?(Array) && held[1]
        end
        quoted_col
      end

      # Arm the items held by the quotes a fence closed inside
      #
      # From there on their columns measure the lines after the quote.
      #
      # @param held_items [Array] the per-level hold state
      # @param fence_depth [Integer] the depth the fence was opened at
      # @return [void]
      def arm_held(held_items, fence_depth)
        held_items.each_with_index { |held, i| held[1] = true if held.is_a?(Array) && i < fence_depth }
      end

      # Check whether the open content reaches a line's indentation
      #
      # An open item reaches every line; a column handed back by a closed quote reaches its lines; a quote that does
      # not hold the item cuts it off, unless the line only lazily continues a paragraph the quote could not enter.
      #
      # @param item_col [Integer, nil] text column of the open item, nil when no item is open
      # @param col [Integer, nil] column of the item whose quote ended, nil otherwise
      # @param frozen [Boolean] whether the line sits in a quote that does not hold the item
      # @param was_lazy [Boolean] whether the previous line only lazily continued a paragraph
      # @return [Boolean] true when no quote cuts the line off from the content holding it
      def holds_line?(item_col, col, frozen, was_lazy)
        item_col.nil? || col || (frozen && !was_lazy)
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
      # Outside a list item a line is code from four columns. After a blockquote that belonged to a list
      # item, code starts only four columns past the item's text.
      #
      # @param line [String] markdown line without blockquote markers
      # @param col [Integer, nil] text column of the item whose blockquote just ended, nil otherwise
      # @return [Boolean] true for a non-blank line four or more columns past the content that holds it
      def indented_code?(line, col)
        return line.match?(/\A(?: {4}|\t)\s*\S/) if col.nil?

        pattern = (@indented_code_patterns ||= {})[col] ||= /\A {#{col + 4}}\s*\S/
        line.match?(pattern)
      end

      # Check whether a line is an ATX heading
      #
      # Outside a list a heading is indented by at most three columns. After a blockquote that belonged to a
      # list item, the heading may sit on the item's text column plus three.
      #
      # @param body [String] the line without its blockquote markers
      # @param col [Integer, nil] text column of the item whose blockquote just ended, nil otherwise
      # @return [Boolean] true when the line opens an ATX heading
      def atx_heading?(body, col)
        return body.match?(ATX_HEADING_PATTERN) if col.nil?

        pattern = (@atx_heading_patterns ||= {})[col] ||= /\A {0,#{col + 3}}#{ATX_HEADING_MARKER_PATTERN}/
        body.match?(pattern)
      end

      # Column of a blockquote marker inside the content that holds it
      #
      # @param quote [String] the line's blockquote markers
      # @param level [Integer] which marker to measure, 0 for the first
      # @return [Integer] the columns before the marker within its level's content
      def quote_marker_col(quote, level)
        pos = 0
        col = 0
        (level + 1).times do
          marker = quote.index('>', pos)
          col = marker - pos
          pos = quote[marker + 1] == ' ' ? marker + 2 : marker + 1
        end
        col
      end

      # Check the list item holding content after a line
      #
      # A new item marker starts an item and gives its own text column. A line that is not indented ends the
      # list after a blank line, or right away when it is a heading or a fence.
      #
      # @param body [String] the line without its blockquote markers
      # @param col [Integer, nil] text column of the open item, nil when no item is open
      # @param prev_blank [Boolean] whether the previous line was blank
      # @return [Integer, nil] text column of the item holding the next line, nil when no item does
      def item_col_after(body, col, prev_blank)
        item_col = list_item_col(body)
        return item_col if item_col
        return col if col.nil? || body.strip.empty? || body.match?(/\A[ \t]/)
        return col unless prev_blank || body.match?(ATX_HEADING_PATTERN) || fence_opening(body)

        nil
      end

      # Column where the text of a list item line starts
      #
      # @param body [String] markdown line without blockquote markers
      # @return [Integer, nil] marker indent, marker width and the spaces after it (an empty item counts as
      #   one), nil when the line does not start a list item
      def list_item_col(body)
        item = body.match(LIST_ITEM_COL_PATTERN)
        return unless item

        item[1].length + item[2].length + (item[3] ? [item[3].length, 4].min : 1)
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
