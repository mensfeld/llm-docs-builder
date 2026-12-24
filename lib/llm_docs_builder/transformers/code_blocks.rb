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
[A-Za-z][A-Za-z0-9-]*[ \t]*>)[ \t]*(?=\r?\n|\z)}

      # Thematic break line: three or more of one of `*`, `_` or `-`, spaces or tabs between them, to the line end
      THEMATIC_BREAK_PATTERN =
        /(?:\*[ \t]*\*[ \t]*\*[ \t]*\**|_[ \t]*_[ \t]*_[ \t]*_*|-[ \t]*-[ \t]*-[ \t]*-*)(?=\r?\n|\z)/

      # Setext heading underline: a run of `=` or of `-` to the line end
      SETEXT_UNDERLINE_PATTERN = /(?:=+|-+)[ \t]*(?=\r?\n|\z)/

      # First characters of a line that can start a block: an ATX heading, a fence, a list marker, a blockquote
      # marker, an HTML tag or a setext underline; a line starting with anything else only continues the
      # paragraph before it, as in CommonMark's maybe-special check
      MAYBE_SPECIAL_BYTES = '#`~*+_=<>0123456789-'

      # The body of a line the fast skip of the block pass cannot pass: one that can start a block, is
      # indented as code, is blank, or holds a code block placeholder; every other line only continues
      # the paragraph before it. Both stop patterns compose it, so they can never drift apart
      FAST_STOP_BODY_PATTERN = /(?: {0,3}[>#<*_+=\d-]| {4}\S| *\t|\u0000| *(?=\r?\n))/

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

      # Byte of `#`
      HASH_BYTE = '#'.ord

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

        # Check whether the line holds the closer of the open HTML block
        #
        # @return [Boolean] true when it does
        def html_line_closes?
          line = @text.byteslice(@off, @content_end - @off)
          closer = @html[1]
          closer.is_a?(Regexp) ? line.match?(closer) : line.include?(closer)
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
          open_leaf(@pos)
          if type[0] <= 5 && html_line_closes?
            close_leaf(@pos)
            @html = nil
          end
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
              close_leaf(@line_start)
              @html = nil
              return false
            end
            join_leaf(@pos)
            if @html[0] <= 5 && html_line_closes?
              close_leaf(@pos)
              @html = nil
            end
            return true
          end
          close_leaf(@line_start)
          @html = nil
          false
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
          @started = false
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

        # Consume a blockquote marker and the one space or tab after it
        #
        # @return [void]
        def consume_quote
          @consumed = @col + 1
          @off += 1
          @col = @consumed
          byte = byte_at(@off)
          return unless [SPACE_BYTE, TAB_BYTE].include?(byte)

          @consumed += byte == TAB_BYTE ? TAB_STOP - (@consumed % TAB_STOP) : 1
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

      # The answer of the block pass to a comment: where its `-->` must precede, line by line, with a cache
      #
      # A line is read once, in phase one up to the line of the comment and in phase two until the leaf
      # block holding the comment closes; the answer is cached for the other comments of the same line.
      module CommentLimits
        # The mark of a comment the cache of {CodeBlocks::CommentLimits} does not hold
        CACHE_MISS = Object.new.freeze

        # Decide what the comment at a byte offset becomes, the scanner left past it
        #
        # @param scanner [StringScanner] scan of the content, placed past the comment's `<!--`
        # @param start [Integer] byte offset of the comment's `<!--`
        # @return [String, nil, Symbol] '' when the comment is removed, nil when it stays as text,
        #   :exhausted when no `-->` remains after it, so no later comment can close either
        def comment_step(scanner, start)
          @next_end = @text.byteindex('-->', start + 4) if @next_end < start + 4
          track_comment_line(start)
          if @next_end && start >= @plain_until && comment_closes(start, @next_end)
            scanner.pos = @next_end + 3
            return ''
          end

          limit = comment_limit(start)
          return nil if limit && start < @plain_until
          return :exhausted if @next_end.nil?

          if limit.nil? || @next_end + 3 <= limit
            scanner.pos = @next_end + 3
            ''
          else
            @plain_until = limit
            scanner.pos = start + 4
            nil
          end
        end

        # Whether a comment closes at its first `-->` without the block pass deciding it
        #
        # It does when the `-->` is on the comment's own line, or when no line between ends its
        # block: the comment starts its line at column 0 (an HTML block comment running to its
        # `-->`), or its line and all lines up to the `-->` only continue a paragraph. A `>` before
        # the `-->` or a block-starting line could end the block early; those go the slow way.
        #
        # @param start [Integer] byte offset of the comment's `<!--`
        # @param next_end [Integer] byte offset of the first `-->` after the comment
        # @return [Boolean] true when the comment surely closes there
        def comment_closes(start, next_end)
          return true if next_end < @scan_line_end || start == @scan_line_start
          return false if start > @scan_line_start &&
                          next_stop(@scan_line_start) == @scan_line_start

          stop = next_stop(@scan_line_end)
          return false if stop && next_end > stop

          closer = @text.byteindex('>', @scan_line_end)
          closer.nil? || closer >= next_end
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
        # @param offset [Integer] byte offset of the comment's `<!--`
        # @return [Integer, nil] offset of the end of the block holding the comment, nil when the
        #   comment starts its own line and runs to its `-->` wherever that is
        def comment_limit(offset)
          cached = cached_limit(offset)
          return cached unless cached.equal?(CACHE_MISS)

          target = (@text.byterindex("\n", offset) || -1) + 1
          fast_forward(target) if @containers.empty? && @html.nil?
          read_line while @pos <= target
          content_off = @content_off
          indent = @line_indent
          head = @head_comment
          line_end = @content_end
          limit = if offset == content_off && indent < CONTINUATION_INDENT && !@blank
                    nil
                  else
                    leaf_limit(line_end, content_off, head, offset)
                  end
          @cache = [target, limit, content_off, indent, head, line_end]
          limit
        end

        private

        # The limit the cache already holds for a comment, {CodeBlocks::CommentLimits::CACHE_MISS} when it holds none
        #
        # @param offset [Integer] byte offset of the comment's `<!--`
        # @return [Integer, nil, Object] the cached limit, or the miss mark
        def cached_limit(offset)
          cache = @cache
          return CACHE_MISS unless cache
          return limit_in_cache(cache, offset) if offset.between?(cache[0], cache[5])

          target = (@text.byterindex("\n", offset) || -1) + 1
          return cache[1] if cache[1] && target > cache[0] && target < cache[1]

          CACHE_MISS
        end

        # The cached limit of a comment line, see {#comment_limit}
        #
        # @param cache [Array] the cached line start, limit, content offset, indent, head flag and line end
        # @param offset [Integer] byte offset of the comment's `<!--`
        # @return [Integer, nil] the limit for that comment
        def limit_in_cache(cache, offset)
          return cache[1] if offset == cache[2]

          cache[4] ? cache[5] : cache[1]
        end

        # The end of the leaf block holding the comment, reading forward until that leaf closes
        #
        # @param line_end [Integer] byte offset of the end of the comment's line
        # @param content_off [Integer] byte offset of the first content byte of the comment's line
        # @param head [Boolean] whether the comment starts the content of its line
        # @param offset [Integer] byte offset of the comment's `<!--`
        # @return [Integer] the limit
        def leaf_limit(line_end, content_off, head, offset)
          leaf = @leaf_id
          limit = @leaf_end
          while leaf && @pos < @text.bytesize
            fast_run_to_stop if @paragraph && @containers.empty? && @html.nil?
            break if @pos >= @text.bytesize

            read_line
            break if @leaf_id != leaf

            limit = @leaf_end
          end
          limit = @text.bytesize if leaf && @leaf_id == leaf
          limit = @leaf_closed_at if leaf && @leaf_id != leaf
          head && offset > content_off ? line_end : limit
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
          last_end = end_before(stop)
          unless @paragraph
            @paragraph = true
            open_leaf(@pos)
          end
          join_leaf(last_end)
          @pos = stop
        end

        # Skip the lines up to the next one that can end the paragraph or open a block, without reading them
        #
        # Only valid with an open paragraph and no container and no HTML block open; the stop line itself
        # is left to be read normally, as it may only continue the paragraph after all.
        #
        # @return [void]
        def fast_run_to_stop
          stop = next_stop(@pos)
          apply_boring_run(stop.nil? ? @text.bytesize : stop) if stop.nil? || stop > @pos
        end

        # The content end of the line that ends just before a line start, or of the content's last line
        #
        # @param stop [Integer] byte offset of the line after that line, or of the content's end
        # @return [Integer] the content end
        def end_before(stop)
          return stop if stop >= @text.bytesize && @text.getbyte(stop - 1) != LINE_FEED_BYTE

          limit = stop - 1
          limit -= 1 if limit.positive? && @text.getbyte(limit - 1) == CARRIAGE_BYTE
          limit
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
          @leaf_end = 0
          @line_start = 0
          @content_end = 0
          @content_off = 0
          @line_indent = 0
          @head_comment = false
          @cache = nil
          @next_end = -1
          @plain_until = 0
          @scan_line_start = 0
          @scan_line_end = -1
          @stop_from = nil
          @stop = nil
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
          return capture_line if continue_html

          try_starts
          return capture_line if @leaf_started

          finish_line
          capture_line
        end

        # Capture the line's content position for {#comment_limit}
        #
        # @return [void]
        def capture_line
          @content_off = @off
          @line_indent = @indent
          @head_comment = !@blank && @text.byteslice(@off, 4) == '<!--'
        end

        # Check whether the line is a code block placeholder
        #
        # @return [Boolean] true when the line holds only a code block placeholder
        def placeholder_line?
          @scanner.pos = @line_start
          !@scanner.check(CODE_BLOCK_LINE_PATTERN).nil?
        end

        # Read a code block placeholder line: its containers are those of the block's original first line and
        # its leaf is the code itself, which closes the paragraph before it
        #
        # @return [void]
        def read_placeholder_line
          @scanner.pos = @line_start
          code = @code_blocks[@scanner.check(CODE_BLOCK_LINE_PATTERN)[1].to_i]
          stand_in = code[/\A[^\r\n]*/]
          @scan = stand_in
          @scan_end = stand_in.bytesize
          match_containers
          if @html && !@missed
            join_leaf(@pos)
            return
          end
          drop_missed
          close_paragraph
          open_leaf(@pos)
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
          open_leaf(@pos)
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
            open_leaf(@pos)
            close_leaf(@pos)
            @leaf_started = true
            return :leaf
          end
          if @scanner.check(THEMATIC_BREAK_PATTERN)
            drop_missed
            close_paragraph
            open_leaf(@pos)
            close_leaf(@pos)
            @leaf_started = true
            return :leaf
          end
          try_list_item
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
          @started = true
        end

        # Place the line in the paragraph it continues or starts, after no start matched
        #
        # @return [void]
        def finish_line
          if @missed && !@started && @paragraph && !@blank
            join_leaf(@pos)
            return
          end
          drop_missed
          if @blank
            close_paragraph
          elsif @paragraph
            join_leaf(@pos)
          elsif @indent >= CONTINUATION_INDENT
            open_leaf(@pos)
            close_leaf(@pos)
          else
            @paragraph = true
            open_leaf(@pos)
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
        # @param line_end [Integer] byte offset just after the line
        # @return [void]
        def open_leaf(line_end)
          @leaf_id = @next_leaf_id
          @next_leaf_id += 1
          @leaf_end = line_end
        end

        # Extend the open leaf to the end of the line
        #
        # @param line_end [Integer] byte offset just after the line
        # @return [void]
        def join_leaf(line_end)
          @leaf_end = line_end
        end

        # End the open leaf at a byte offset
        #
        # @param offset [Integer] byte offset where the leaf ends
        # @return [void]
        def close_leaf(offset)
          @leaf_closed_at = offset if @leaf_id == @leaf_at_line_start
          @leaf_id = nil
          @leaf_end = offset
        end
      end

      private_constant :FENCE_OPENING_PATTERN, :BLOCKQUOTE_PREFIX_PATTERN, :LIST_MARKER_PATTERN,
        :LIST_ITEM_PATTERN, :ATX_HEADING_MARKER_PATTERN, :ATX_HEADING_PATTERN, :CODE_PLACEHOLDER_PATTERN,
        :CODE_BLOCK_PLACEHOLDER_PATTERN, :CODE_BLOCK_LINE_PATTERN, :INLINE_CODE_PLACEHOLDER_PATTERN,
        :INLINE_CODE_PATTERN, :COMMENT_OR_BACKTICK_PATTERN, :BACKTICK_PATTERN, :BACKTICK_BYTE,
        :HTML_BLOCK_TAGS, :HTML_TAG_BLOCK_START_PATTERN, :HTML_TYPE1_PATTERN,
        :HTML_TYPE1_CLOSER_PATTERN, :TYPE7_ATTR_PATTERN, :TYPE7_LINE_PATTERN, :THEMATIC_BREAK_PATTERN,
        :SETEXT_UNDERLINE_PATTERN, :MAYBE_SPECIAL_BYTES, :QUOTE_BYTE, :SPACE_BYTE, :LINE_FEED_BYTE,
        :CARRIAGE_BYTE, :LT_BYTE, :BANG_BYTE, :QUESTION_BYTE, :HASH_BYTE, :TAB_BYTE, :CONTINUATION_INDENT,
        :TAB_STOP, :FAST_STOP_BODY_PATTERN, :FAST_STOP_PATTERN, :FAST_STOP_LINE_PATTERN, :HtmlBlocks, :LineMatching,
        :CommentLimits, :BlockState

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
      # A line that is not indented ends the list after a blank line, or right away when it is a heading or a
      # fence.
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
