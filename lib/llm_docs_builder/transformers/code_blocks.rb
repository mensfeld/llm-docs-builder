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

      # Blockquote markers at the start of a line
      BLOCKQUOTE_PREFIX_PATTERN = /\A(?: {0,3}> ?)*/

      # Line that starts a list item
      LIST_ITEM_PATTERN = /\A {0,3}(?:[-+*]|\d{1,9}[.)])(?:[ \t]|\s*\z)/

      # ATX heading line
      ATX_HEADING_PATTERN = /\A\#{1,6}(?:[ \t]|\s*\z)/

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

      # End of an inline HTML comment, or the blank line (one holding only `>` markers in a blockquote) that ends its
      # paragraph first
      INLINE_COMMENT_END_PATTERN = /-->|\n[ \t>]*\r?\n/

      # Text before an HTML comment that starts an HTML block: indentation and blockquote or list markers
      BLOCK_COMMENT_PREFIX_PATTERN = /\A(?:[ \t]*(?:>|(?:[-+*]|\d{1,9}[.)])[ \t]))*[ \t]*\z/

      # Bytes that text before an HTML block comment can hold
      BLOCK_COMMENT_PREFIX_BYTES = " \t>-+*.)0123456789".bytes.freeze

      # Byte of a line break
      NEWLINE_BYTE = "\n".ord

      private_constant :FENCE_OPENING_PATTERN, :BLOCKQUOTE_PREFIX_PATTERN, :LIST_ITEM_PATTERN, :ATX_HEADING_PATTERN,
        :CODE_PLACEHOLDER_PATTERN, :CODE_BLOCK_PLACEHOLDER_PATTERN, :INLINE_CODE_PLACEHOLDER_PATTERN,
        :INLINE_CODE_PATTERN, :COMMENT_OR_BACKTICK_PATTERN, :BACKTICK_PATTERN, :BACKTICK_BYTE, :COMMENT_END_BYTE,
        :COMMENT_END_PATTERN, :INLINE_COMMENT_END_PATTERN, :BLOCK_COMMENT_PREFIX_PATTERN,
        :BLOCK_COMMENT_PREFIX_BYTES, :NEWLINE_BYTE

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
      # markers before it) ends at the first `-->`. An inline comment ends there only when no blank line comes
      # first: otherwise its `<!--` is text, like every other inline `<!--` up to that blank line. Only the first
      # `<!--` on a line can start a block, as the text before any later one holds a `<`. A comment with no end ends
      # the search for comments, as no later `<!--` can be closed either.
      #
      # @param text [String] markdown content
      # @yieldparam span [String] inline code span
      # @yieldreturn [String] replacement for the span
      # @return [String] content without comments and with inline code spans replaced
      def remove_comments_and_replace_inline_code(text)
        scanner = StringScanner.new(text, fixed_anchor: true)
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
            first_on_line = start > line_end
            line_end = text.byteindex("\n", start) || text.bytesize if first_on_line
            block = first_on_line && block_comment?(text, start)
            next if !block && start < plain_until

            case skip_comment(scanner, block)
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

        out << text.byteslice(copied, text.bytesize - copied)
      end

      # Move the scanner past the end of an HTML comment that starts right before it
      #
      # @param scanner [StringScanner] scanner placed right after the comment's `<!--`
      # @param block [Boolean] whether the comment starts an HTML block, so that blank lines do not end it
      # @return [Boolean, nil] true when the scanner is past the comment's `-->`, false when it is past the blank
      #   line that ends the paragraph first, nil when the comment has no end
      def skip_comment(scanner, block)
        return scanner.skip_until(COMMENT_END_PATTERN) && true if block
        return unless scanner.skip_until(INLINE_COMMENT_END_PATTERN)

        scanner.string.getbyte(scanner.pos - 1) == COMMENT_END_BYTE
      end

      # Check whether an HTML comment starts an HTML block rather than sitting inside a paragraph
      #
      # @param text [String] markdown content
      # @param start [Integer] byte offset of the comment's `<!--`
      # @return [Boolean] true when only indentation and blockquote or list markers precede it on its line
      def block_comment?(text, start)
        line_start = start
        while line_start.positive? && (byte = text.getbyte(line_start - 1)) != NEWLINE_BYTE
          return false unless BLOCK_COMMENT_PREFIX_BYTES.include?(byte)

          line_start -= 1
        end

        text.byteslice(line_start, start - line_start).match?(BLOCK_COMMENT_PREFIX_PATTERN)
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
