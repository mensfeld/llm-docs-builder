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

      # Blockquote markers
      BLOCKQUOTE_MARKERS_PATTERN = /(?: {0,3}> ?)*/

      # Blockquote markers at the start of a line
      BLOCKQUOTE_PREFIX_PATTERN = /\A#{BLOCKQUOTE_MARKERS_PATTERN}/

      # Line that starts a list item
      LIST_ITEM_PATTERN = /\A {0,3}(?:[-+*]|\d{1,9}[.)])(?:[ \t]|\s*\z)/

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

      # Start of a line that ends the paragraph before it: an ATX heading, an HTML block comment or a code block
      PARAGRAPH_END_LINE_PATTERN =
        /#{BLOCKQUOTE_MARKERS_PATTERN} {0,3}(?:#{ATX_HEADING_MARKER_PATTERN}|<!--)|#{CODE_BLOCK_PLACEHOLDER_PATTERN}/

      # End of an inline HTML comment, or the blank line (one holding only `>` markers in a blockquote) or the line
      # start of a paragraph-ending line that ends its paragraph first. The first-byte lookahead keeps the scan from
      # trying both alternatives at every line break.
      INLINE_COMMENT_END_PATTERN = /-->|\n(?=[ \t>#<\u0000\r\n])(?:[ \t>]*\r?\n|(?=#{PARAGRAPH_END_LINE_PATTERN}))/

      # End of an HTML comment on an ATX heading line, or the end of that line
      HEADING_COMMENT_END_PATTERN = /-->|\n/

      # Start of a line that starts an HTML block comment: indentation and blockquote or list markers, then `<!--`
      BLOCK_COMMENT_LINE_PATTERN = /(?:[ \t]*(?:>|(?:[-+*]|\d{1,9}[.)])[ \t]))*[ \t]*<!--/

      # Rest of a blank line
      BLANK_LINE_PATTERN = /[ \t]*\r?\n/

      # Indentation at the start of a line
      INDENT_PATTERN = /[ \t]*/

      # List item marker and the spaces after it, up to the item's content
      LIST_MARKER_PATTERN = /(?:[-+*]|\d{1,9}[.)])[ \t]+/

      # Byte of a tab
      TAB_BYTE = "\t".ord

      # Indentation that makes a line a paragraph continuation rather than the start of a block
      CONTINUATION_INDENT = 4

      private_constant :FENCE_OPENING_PATTERN, :BLOCKQUOTE_MARKERS_PATTERN, :BLOCKQUOTE_PREFIX_PATTERN,
        :LIST_ITEM_PATTERN, :ATX_HEADING_MARKER_PATTERN, :ATX_HEADING_PATTERN, :ATX_HEADING_LINE_PATTERN,
        :CODE_PLACEHOLDER_PATTERN, :CODE_BLOCK_PLACEHOLDER_PATTERN, :INLINE_CODE_PLACEHOLDER_PATTERN,
        :INLINE_CODE_PATTERN, :COMMENT_OR_BACKTICK_PATTERN, :BACKTICK_PATTERN, :BACKTICK_BYTE, :COMMENT_END_BYTE,
        :COMMENT_END_PATTERN, :PARAGRAPH_END_LINE_PATTERN, :INLINE_COMMENT_END_PATTERN, :HEADING_COMMENT_END_PATTERN,
        :BLOCK_COMMENT_LINE_PATTERN, :BLANK_LINE_PATTERN, :INDENT_PATTERN,
        :LIST_MARKER_PATTERN, :TAB_BYTE, :CONTINUATION_INDENT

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

        text = replace_code_blocks(content) do |code|
          protect.call(block_code ? block_code.call(code) : code, block: true)
        end
        text = if remove_comments
                 remove_comments_and_replace_inline_code(text) { |span| protect.call(span) }
               else
                 text.gsub(INLINE_CODE_PATTERN) { protect.call(::Regexp.last_match(0)) }
               end

        yield(text).gsub(CODE_PLACEHOLDER_PATTERN) { codes[::Regexp.last_match(1).to_i] }
      end

      # Remove HTML comments and replace inline code spans, each hiding the markers of the other inside it
      #
      # Scans once. A comment that starts an HTML block (its line holds only indentation and blockquote or list
      # markers before it) ends at the first `-->`. An inline comment ends there only when its paragraph does not end
      # first, at a blank line, an ATX heading, a line starting an HTML comment or a code block, or at the end of its
      # line on a heading: otherwise its `<!--` is text, like every other inline `<!--` up to that end. Only the first
      # `<!--` on a line can start a block, as the text before any later one holds a `<`. A comment with no end ends
      # the search for comments, as no later `<!--` can be closed either.
      #
      # @param text [String] markdown content
      # @yieldparam span [String] inline code span
      # @yieldreturn [String] replacement for the span
      # @return [String] content without comments and with inline code spans replaced
      def remove_comments_and_replace_inline_code(text)
        scanner = StringScanner.new(text, fixed_anchor: true)
        lines = StringScanner.new(text)
        last_walk = [-1, 0]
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
              kind = comment_kind(lines, start, last_walk)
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
      #   `:heading` when it is on an ATX heading line, so that its line end ends it, `:inline` otherwise
      # @return [Boolean, nil] true when the scanner is past the comment's `-->`, false when it is past the blank
      #   line or at the line that ends the paragraph first, nil when the comment has no end
      def skip_comment(scanner, kind)
        return scanner.skip_until(COMMENT_END_PATTERN) && true if kind == :block
        return unless scanner.skip_until(kind == :heading ? HEADING_COMMENT_END_PATTERN : INLINE_COMMENT_END_PATTERN)

        scanner.string.getbyte(scanner.pos - 1) == COMMENT_END_BYTE
      end

      # Classify the first HTML comment on a line
      #
      # @param lines [StringScanner] scanner over the content
      # @param start [Integer] byte offset of the comment's `<!--`
      # @param last_walk [Array(Integer, Integer)] see {#container_column}
      # @return [Symbol] `:block` when the comment starts an HTML block, `:heading` when its line is an ATX heading,
      #   `:inline` otherwise
      def comment_kind(lines, start, last_walk)
        lines.pos = (lines.string.byterindex("\n", start) || -1) + 1
        return :heading if lines.match?(ATX_HEADING_LINE_PATTERN)

        block_comment?(lines, start, last_walk) ? :block : :inline
      end

      # Check whether an HTML comment starts an HTML block rather than sitting inside a paragraph
      #
      # A comment indented four or more columns past the content column of its container (the list item holding
      # its line, or the line start) is a paragraph continuation or indented code, as indented code cannot
      # interrupt a paragraph. On the first line such a comment is indented code.
      #
      # @param lines [StringScanner] scanner over the content, placed at the start of the comment's line
      # @param start [Integer] byte offset of the comment's `<!--`
      # @param last_walk [Array(Integer, Integer)] see {#container_column}
      # @return [Boolean] true when only indentation and blockquote or list markers precede it on its line and it
      #   is not indented four or more columns past its container's content column
      def block_comment?(lines, start, last_walk)
        line_start = lines.pos
        return false unless lines.match?(BLOCK_COMMENT_LINE_PATTERN) == start - line_start + 4

        lines.skip(BLOCKQUOTE_MARKERS_PATTERN)
        indent = column_width(lines.string, lines.pos, start)
        return true if indent < CONTINUATION_INDENT

        indent - container_column(lines, line_start, indent, last_walk) < CONTINUATION_INDENT
      end

      # Content column of the list item that holds a line, found by reading the lines above it
      #
      # A line belongs to the nearest list item above it unless a blank line comes between them and a paragraph
      # below that blank line starts left of the item's content column. Reaching the line of the previous walk, the
      # walk reuses its result when it is within the limit set by the blank lines crossed since, which keeps a
      # long list item with many such lines linear.
      #
      # @param lines [StringScanner] scanner over the content
      # @param line_start [Integer] byte offset of the line
      # @param indent [Integer] indentation of that line, in columns
      # @param last_walk [Array(Integer, Integer)] line offset and result of the previous walk, updated by this one
      # @return [Integer] content column of the list item, or 0 outside lists
      def container_column(lines, line_start, indent, last_walk)
        text = lines.string
        first = line_start
        below = indent
        limit = nil
        column = 0

        while line_start.positive?
          line_start = line_start > 1 ? (text.byterindex("\n", line_start - 2) || -1) + 1 : 0
          lines.pos = line_start
          lines.skip(BLOCKQUOTE_MARKERS_PATTERN)

          if lines.match?(BLANK_LINE_PATTERN)
            limit = limit ? [limit, below].min : below
            break if limit.zero?

            next
          end

          content_start = lines.pos
          lines.skip(INDENT_PATTERN)
          below = column_width(text, content_start, lines.pos)
          if lines.skip(LIST_MARKER_PATTERN)
            column = column_width(text, content_start, lines.pos)
            break if limit.nil? || column <= limit
          end

          column = 0
          next unless line_start == last_walk[0]

          cached = last_walk[1]
          break column = cached if limit.nil? || cached <= limit
        end

        last_walk[0] = first
        last_walk[1] = column
      end

      # Width of text at the start of a line, with tabs advancing to the next multiple of four columns
      #
      # @param text [String] markdown content
      # @param from [Integer] byte offset where the text starts
      # @param to [Integer] byte offset where the text ends
      # @return [Integer] number of columns the text spans
      def column_width(text, from, to)
        column = 0
        while from < to
          column += text.getbyte(from) == TAB_BYTE ? CONTINUATION_INDENT - (column % CONTINUATION_INDENT) : 1
          from += 1
        end
        column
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
