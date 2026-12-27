# frozen_string_literal: true

RSpec.describe LlmDocsBuilder::Transformers::ContentCleanupTransformer do
  subject(:transformer) { described_class.new }

  describe '#transform' do
    context 'with remove_frontmatter option' do
      it 'removes YAML frontmatter' do
        content = <<~MD
          ---
          layout: post
          title: Test
          ---

          # Content
        MD

        result = transformer.transform(content, remove_frontmatter: true)

        expect(result).not_to include('layout: post')
        expect(result).to include('# Content')
      end

      it 'removes TOML frontmatter' do
        content = <<~MD
          +++
          layout = "post"
          title = "Test"
          +++

          # Content
        MD

        result = transformer.transform(content, remove_frontmatter: true)

        expect(result).not_to include('layout = "post"')
        expect(result).to include('# Content')
      end

      it 'preserves content without frontmatter' do
        content = "# No Frontmatter\n\nJust content."
        result = transformer.transform(content, remove_frontmatter: true)

        expect(result).to eq(content)
      end
    end

    context 'with remove_comments option' do
      it 'removes HTML comments' do
        content = <<~MD
          # Title

          <!-- This is a comment -->

          Some content.
        MD

        result = transformer.transform(content, remove_comments: true)

        expect(result).not_to include('<!-- This is a comment -->')
        expect(result).to include('# Title')
        expect(result).to include('Some content.')
      end

      it 'removes multi-line HTML comments' do
        content = <<~MD
          # Title

          <!--
            This is a multi-line
            comment
          -->

          Content.
        MD

        result = transformer.transform(content, remove_comments: true)

        expect(result).not_to include('This is a multi-line')
        expect(result).to include('Content.')
      end
    end

    context 'with remove_badges option' do
      it 'removes badge images' do
        content = '[![Build Status](https://img.shields.io/badge.svg)](https://ci.com)'
        result = transformer.transform(content, remove_badges: true)

        expect(result).not_to include('[![Build Status]')
      end

      it 'removes various badge patterns' do
        content = <<~MD
          [![CI](badge.svg)](https://ci.com)
          [![Version](https://badge.io/v.svg)](https://pkg.com)
          [![License](badge.png)](https://license.com)
        MD

        result = transformer.transform(content, remove_badges: true)

        expect(result).not_to include('[![CI]')
        expect(result).not_to include('[![Version]')
        expect(result).not_to include('[![License]')
      end

      it 'preserves non-badge images' do
        content = '![Diagram](./diagram.png)'
        result = transformer.transform(content, remove_badges: true)

        expect(result).to include('![Diagram](./diagram.png)')
      end

      it 'removes a badge whose alt text holds inline code' do
        content = '[![Build `status` badge](https://img.shields.io/badge.svg)](https://ci.com)'
        result = transformer.transform(content, remove_badges: true)

        expect(result).not_to include('![Build')
      end
    end

    context 'with remove_code_examples option' do
      it 'removes fenced code blocks' do
        content = <<~MD
          # Code

          ```ruby
          def hello
            puts "world"
          end
          ```

          Text after.
        MD

        result = transformer.transform(content, remove_code_examples: true)

        expect(result).not_to include('def hello')
        expect(result).not_to include('```ruby')
        expect(result).to include('# Code')
        expect(result).to include('Text after.')
      end

      it 'removes indented code blocks' do
        content = "# Code\n\n    def hello\n      puts \"world\"\n    end\n\nText after."
        result = transformer.transform(content, remove_code_examples: true)

        expect(result).not_to include('def hello')
        expect(result).to include('# Code')
        expect(result).to include('Text after.')
      end

      it 'keeps nested list items and the content after them' do
        content = <<~MD
          - Topics
              - Consumers
              - Producers

          ## Next section

          Important text.
        MD

        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq(content)
      end

      it 'keeps an indented line inside a numbered list and the content after it' do
        content = <<~MD
          1. Install the gem:

              gem install karafka

          2. Configure it.

          ## Usage

          Text after.
        MD

        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq(content)
      end

      it 'removes only the indented code block, not the rest of the document' do
        content = "Intro.\n\n    code line\n\n- Item\n    continuation\n\nText after."
        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("Intro.\n\n\n\n- Item\n    continuation\n\nText after.")
      end

      it 'removes indented code after a heading that ends a list' do
        content = "- a\n## H\n\n    code\n\nAfter.\n"
        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("- a\n## H\n\n\n\nAfter.\n")
      end

      it 'keeps an indented line after a hash tag line in a list item' do
        content = "- a\n#tag\n\n    para in item\n\nAfter.\n"
        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq(content)
      end

      it 'removes indented code after a fenced block that ends a list' do
        content = "- a\n\n```\nx\n```\n\n    code\n\nAfter.\n"
        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("- a\n\n\n\n\n\nAfter.\n")
      end

      it 'removes indented code after a fenced block right after a list item' do
        content = "- a\n```\nx\n```\n\n    code\n\nAfter.\n"
        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("- a\n\n\n\n\nAfter.\n")
      end

      it 'keeps an indented line after a fence in a blockquote in a list item' do
        content = "- a\n  > ```\n  > x\n  > ```\n    para text\n"
        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("- a\n\n    para text\n")
      end

      it 'keeps a shorter fence inside a fenced block as code' do
        content = "```\nx\n``\ny\n```\nAfter.\n"
        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("\nAfter.\n")
      end

      it 'closes a fenced block with a longer fence' do
        content = "```\nx\n````\nAfter.\n"
        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("\nAfter.\n")
      end

      it 'removes a fenced block in a blockquote indented by spaces' do
        content = " > ```\n > x\n > ```\n\nAfter.\n"
        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("\n\nAfter.\n")
      end

      it 'removes inline code' do
        content = 'Use the `puts` method to output text.'
        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq('Use the  method to output text.')
      end

      it 'removes all code types together' do
        content = "# Examples\n\n```ruby\nputs \"hello\"\n```\n\nUse `method` here.\n\n    indented\n\nDone."
        result = transformer.transform(content, remove_code_examples: true)

        expect(result).not_to include('```ruby')
        expect(result).not_to include('puts "hello"')
        expect(result).not_to include('`method`')
        expect(result).to include('# Examples')
      end
    end

    context 'with remove_images option' do
      it 'removes image syntax' do
        content = '![Diagram](./diagram.png)'
        result = transformer.transform(content, remove_images: true)

        expect(result).not_to include('![Diagram]')
      end

      it 'removes images with various URLs' do
        content = <<~MD
          ![Local](./image.png)
          ![Remote](https://example.com/image.jpg)
          ![Relative](../images/pic.gif)
        MD

        result = transformer.transform(content, remove_images: true)

        expect(result).not_to include('![Local]')
        expect(result).not_to include('![Remote]')
        expect(result).not_to include('![Relative]')
      end

      it 'preserves non-image links' do
        content = '[Link](./page.md)'
        result = transformer.transform(content, remove_images: true)

        expect(result).to include('[Link](./page.md)')
      end
    end

    context 'with remove_blockquotes option' do
      it 'removes blockquote formatting' do
        content = <<~MD
          # Title

          > This is a blockquote
          > with multiple lines

          Regular text.
        MD

        result = transformer.transform(content, remove_blockquotes: true)

        expect(result).not_to match(/^>\s/)
        expect(result).to include('This is a blockquote')
        expect(result).to include('with multiple lines')
        expect(result).to include('Regular text.')
      end

      it 'handles nested blockquotes' do
        content = "> Level 1\n> Level 2"
        result = transformer.transform(content, remove_blockquotes: true)

        expect(result).not_to match(/^>\s/)
        expect(result).to include('Level')
      end

      it 'preserves content without blockquotes' do
        content = "# Title\n\nNormal content."
        result = transformer.transform(content, remove_blockquotes: true)

        expect(result).to eq(content)
      end
    end

    context 'with multiple options combined' do
      it 'applies all cleanup operations' do
        content = <<~MD
          ---
          layout: post
          ---

          # Title

          <!-- Comment -->

          [![Badge](badge.svg)](https://ci.com)

          > Blockquote text

          ```ruby
          code here
          ```

          ![Image](./pic.png)

          Final text.
        MD

        result = transformer.transform(
          content,
          remove_frontmatter: true,
          remove_comments: true,
          remove_badges: true,
          remove_code_examples: true,
          remove_images: true,
          remove_blockquotes: true
        )

        expect(result).not_to include('layout: post')
        expect(result).not_to include('<!-- Comment -->')
        expect(result).not_to include('[![Badge]')
        expect(result).not_to include('code here')
        expect(result).not_to include('![Image]')
        expect(result).not_to match(/^>\s/)
        expect(result).to include('# Title')
        expect(result).to include('Blockquote text')
        expect(result).to include('Final text.')
      end
    end

    context 'with code in the content' do
      {
        remove_comments: ['<!-- keep -->', '<!-- drop -->'],
        remove_badges: ['[![CI](badge.svg)](https://ci.com)', '[![CI](https://img.shields.io/x.svg)](https://ci.com)'],
        remove_images: ['![Diagram](diagram.png)', '![Logo](logo.png)'],
        remove_blockquotes: ['> Note: quoted', '> Outside quote']
      }.each do |option, (inside, outside)|
        context "with #{option} option" do
          it 'keeps the element inside fenced code and removes it outside' do
            code = "```markdown\n#{inside}\n```\n"
            content = "#{outside}\n\n#{code}"

            result = transformer.transform(content, option => true)

            expect(result).to end_with("\n\n#{code}")
            expect(result).not_to include(outside)
          end

          it 'keeps the element inside indented code and removes it outside' do
            code = "    #{inside}\n"
            content = "#{outside}\n\n#{code}"

            result = transformer.transform(content, option => true)

            expect(result).to end_with("\n\n#{code}")
            expect(result).not_to include(outside)
          end

          it 'keeps the element inside inline code' do
            content = "Use `#{inside}` here.\n"

            result = transformer.transform(content, option => true)

            expect(result).to eq(content)
          end
        end
      end

      %i[remove_images remove_badges].each do |option|
        it "does not let #{option} remove code after an unclosed image destination" do
          content = "![a](badge.svg\n\n```\ncode\n```\n\nSee [b](x.svg).\n"

          result = transformer.transform(content, option => true)

          expect(result).to eq(content)
        end
      end

      it 'does not let a linked badge remove code after an unclosed part' do
        content = <<~MD
          [![a](badge

          ```
          first
          ```

          [![b](c.svg)](d)

          [![e](f.svg)](g

          ```
          second
          ```

          See (h).
        MD

        result = transformer.transform(content, remove_badges: true)

        expect(result).to include("```\nfirst\n```", "```\nsecond\n```")
        expect(result).not_to include('[![b]')
      end

      it 'does not end a comment at a closing marker inside code' do
        content = "```html\n<!-- open\n```\n\nText.\n\n```html\nclose -->\n```\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'removes comments outside code before code examples' do
        content = "Use `<!--` here.\n\nKeep this.\n\n```\n-->\n```\n\n<!-- c -->\nEnd.\n"

        result = transformer.transform(content, remove_comments: true, remove_code_examples: true)

        expect(result).to eq("Use  here.\n\nKeep this.\n\n\n\n\nEnd.\n")
      end

      [
        "<!-- note: ` is odd -->\nRun `make` first.\n",
        "<!-- don't use ` here --> Use `make` now.\n"
      ].each do |content|
        it "removes a comment with an odd backtick: #{content.inspect}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).not_to include('<!--', '-->')
          expect(result).to include('`make`')
        end
      end

      it 'removes a comment with an odd backtick before code examples' do
        content = "<!-- note: ` is odd -->\nRun `make` first.\n"

        result = transformer.transform(content, remove_comments: true, remove_code_examples: true)

        expect(result).to eq("\nRun  first.\n")
      end

      it 'scans unclosed comments in linear time' do
        content = Array.new(20_000) { |i| "line #{i} <!-- open `x`\n" }.join
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        result = transformer.transform(content, remove_comments: true)

        expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 1
        expect(result).to eq(content)
      end

      it 'scans unclosed inline comments before a blank line in linear time' do
        lines = Array.new(20_000) { |i| "line #{i} <!-- open\n" }.join
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        result = transformer.transform("#{lines}\n<!-- c -->\n", remove_comments: true)

        expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 1
        expect(result).to eq("#{lines}\n\n")
      end

      it 'scans unclosed inline comments before paragraph-ending lines in linear time' do
        block = Array.new(50) { |i| i.even? ? "- line #{i} <!-- open\n" : "> > line #{i} <!-- open\n" }.join
        times = [40, 160].map do |count|
          content = "#{block * count}\n<!-- c -->\n"
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 8
      end

      it 'scans comments inside an open HTML block in linear time' do
        block = Array.new(50) { |i| "line #{i} <!-- c -->\n" }.join
        times = [40, 160].map do |count|
          content = "<div>\n#{block * count}end\n"
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 8
      end

      it 'scans an unclosed inline comment before many non-interrupting items in linear time' do
        block = "x <!-- open\n#{"10. x\n" * 100}"
        times = [20, 80].map do |count|
          content = block * count
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 8
      end

      it 'scans comments indented past list items in linear time' do
        block = " - item\n      <!-- c -->\n\n  p\n      <!-- d -->\n\n"
        times = [2000, 8000].map do |count|
          content = block * count
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 8
      end

      it 'scans closed multi-line comments in one paragraph in linear time' do
        times = [2000, 8000].map do |count|
          content = "text <!-- a\nb --> c\n" * count
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 8
      end

      it 'scans closed multi-line comments in one list item in linear time' do
        times = [2000, 8000].map do |count|
          middle = "  b --> c\n  text <!-- a\n"
          content = "- text <!-- a\n#{middle * (count - 1)}  b --> c\n"
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 8
      end

      it 'scans unclosed comments whose closer is far away in linear time' do
        times = [32_000, 128_000].map do |count|
          prefix = "text <!-- a\n\n" * count
          content = "#{prefix}end -->\n"
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 5
      end

      it 'scans a line of nested list markers after an unclosed quoted comment in linear time' do
        times = [4000, 16_000].map do |count|
          content = "> x <!-- a\n#{'* ' * count}x\nb --> c\n"
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 8
      end

      it 'scans closed inline comments in an indented run after a quoted fence in linear time' do
        times = [2000, 8000].map do |count|
          content = "- a\n  > ```\n  > x\n  > ```\n#{"    téxt <!-- c --> here\n" * count}"
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 8
      end

      it 'scans closed multi-line comments in the items of one list in linear time' do
        times = [2000, 8000].map do |count|
          content = "- x\n  y <!-- a\n  b --> c\n  <!-- d\n  e -->\n" * count
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 8
      end

      it 'scans closed multi-line comments in one type 6 HTML block in linear time' do
        times = [2000, 8000].map do |count|
          content = "<p>\n#{"text <!-- a\nb --> c\n" * count}</p>\n"
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 8
      end

      it 'scans comments on lines of their own in one list without empty lines in linear time' do
        times = [4000, 16_000].map do |count|
          content = "- x\n\n#{"  - y\n    <!-- a\n    b -->\n" * count}"
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 8
      end

      marker_lines = "#{'* ' * 200}x\n" * 2000
      {
        'closed multi-line ones' => [
          "- x <!-- a\n  b -->",
          "- x\n  <!-- a\n  b -->\n  <!-- c\n  d -->\n  y <!-- e\n  f -->"
        ],
        'one with an empty line in it' => ["<!-- a\n\nb -->", "<!-- a\n\nb --> c\nx <!-- d\ne -->"],
        'one with an empty line far above it' => [
          "<!-- a\n\nb -->\n\n#{marker_lines}\n- x <!-- c\n  d -->",
          "<!-- a\n\nb -->\n\n#{marker_lines}\n- <b>\n  x <!-- c\n  d -->"
        ],
        'a tag named in a text line' => ["Use pre.\n\n- x <!-- a\n  b -->", "Use the <pre> tag.\n\n- x <!-- a\n  b -->"]
      }.each do |name, comments|
        it "does not read the page before a paragraph for its comment after #{name}" do
          times = comments.map do |comment|
            content = "#{comment}\n\n#{marker_lines}\n" * 3
            Array.new(3) do
              started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
              transformer.transform(content, remove_comments: true)
              Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
            end.min
          end

          expect(times[1] / times[0]).to be < 8
        end
      end

      it 'scans many tags named on one line before a comment in linear time' do
        times = [32_000, 128_000].map do |count|
          content = "#{'x <pre> ' * count}\n\ny <!-- a\nb --> c\n"
          Array.new(3) do
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            transformer.transform(content, remove_comments: true)
            Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          end.min
        end

        expect(times[1] / times[0]).to be < 8
      end

      it 'scans many comments on one line in linear time' do
        line = "#{'x <!-- c --> ' * 256_000}<!-- open\n"
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        result = transformer.transform(line, remove_comments: true)

        expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 1
        expect(result).to eq("#{'x  ' * 256_000}<!-- open\n")
      end

      it 'does not end an unclosed inline comment after a blank line' do
        content = "x <!-- open\n\nlater <!-- real --> end\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("x <!-- open\n\nlater  end\n")
      end

      it 'keeps inline code after an unclosed inline comment and a blank line' do
        content = "x <!-- open\n\nSee `<!-- in code -->` here.\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'removes inline code after an unclosed inline comment before code examples' do
        content = "x <!-- open\n\nSee `<!-- in code -->` here.\n"

        result = transformer.transform(content, remove_comments: true, remove_code_examples: true)

        expect(result).to eq("x <!-- open\n\nSee  here.\n")
      end

      {
        'a blank line with spaces and tabs' => "x <!-- a\n  \t \nb --> c\n",
        'a blank line starting with a tab' => "x <!-- a\n\t \nb --> c\n",
        'a blank line in a blockquote' => "> x <!-- open\n>\n> later --> end\n",
        'a CRLF blank line' => "x <!-- open\r\n\r\nlater --> end\r\n"
      }.each do |name, content|
        it "does not end an unclosed inline comment after #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end
      end

      {
        'an ATX heading' => "x <!-- open\n# Head\nlater --> end\n",
        'an ATX heading indented three spaces' => "x <!-- open\n   # Head\nlater --> end\n",
        'an empty ATX heading' => "x <!-- open\n#\nlater --> end\n",
        'an ATX heading in a blockquote' => "> x <!-- open\n> # Head\n> later --> end\n",
        'an ATX heading with CRLF line endings' => "x <!-- open\r\n# Head\r\nlater --> end\r\n",
        'a backtick fence' => "x <!-- open\n```\ncode\n```\nlater --> end\n",
        'a tilde fence' => "x <!-- open\n~~~\ncode\n~~~\nlater --> end\n",
        'a fence in a blockquote' => "> x <!-- open\n> ```\n> code\n> ```\n> later --> end\n",
        'a dash list item' => "x <!-- open\n- b\nlater --> end\n",
        'a plus list item' => "x <!-- open\n+ b\nlater --> end\n",
        'a star list item' => "x <!-- open\n* b\nlater --> end\n",
        'an ordered list item' => "x <!-- open\n1. b\nlater --> end\n",
        'an ordered list item with a parenthesis' => "x <!-- open\n1) b\nlater --> end\n",
        'an ordered list item with a leading zero' => "x <!-- open\n01. b\nlater --> end\n",
        'a list item indented three spaces' => "x <!-- open\n   - b\nlater --> end\n",
        'a list item followed by a tab' => "x <!-- open\n-\tb\nlater --> end\n",
        'a list item with CRLF line endings' => "x <!-- open\r\n- b\r\nlater --> end\r\n",
        'a blockquote line' => "x <!-- open\n> b\nlater --> end\n",
        'a blockquote line without a space' => "x <!-- open\n>b\nlater --> end\n",
        'a blockquote line indented three spaces' => "x <!-- open\n   > b\nlater --> end\n",
        'a blockquote line with CRLF line endings' => "x <!-- open\r\n> b\r\nlater --> end\r\n",
        'a thematic break of three stars' => "x <!-- open\n***\nlater --> end\n",
        'a thematic break of spaced stars' => "x <!-- open\n* * *\nlater --> end\n",
        'a thematic break of underscores' => "x <!-- open\n___\nlater --> end\n",
        'a thematic break of dashes' => "x <!-- open\n---\nlater --> end\n",
        'a thematic break of spaced dashes' => "x <!-- open\n- - -\nlater --> end\n",
        'a thematic break of four stars' => "x <!-- open\n****\nlater --> end\n",
        'a thematic break of paired stars' => "x <!-- open\n** **\nlater --> end\n",
        'a thematic break of four underscores' => "x <!-- open\n____\nlater --> end\n",
        'a thematic break of spaced underscores' => "x <!-- open\n_ _ _\nlater --> end\n",
        'a thematic break with CRLF line endings' => "x <!-- open\r\n***\r\nlater --> end\r\n",
        'a setext underline of equals' => "x <!-- open\n===\nlater --> end\n",
        'a setext underline of one equal' => "x <!-- open\n=\nlater --> end\n",
        'a setext underline of one dash' => "x <!-- open\n-\nlater --> end\n",
        'a setext underline of two dashes' => "x <!-- open\n--\nlater --> end\n",
        'a setext underline with a trailing space' => "x <!-- open\n=== \nlater --> end\n",
        'a setext underline with CRLF line endings' => "x <!-- open\r\n===\r\nlater --> end\r\n",
        'a pre HTML block' => "x <!-- open\n<pre>\nlater --> end\n",
        'a script HTML block' => "x <!-- open\n<script>\nlater --> end\n",
        'a style HTML block' => "x <!-- open\n<style>\nlater --> end\n",
        'a textarea HTML block' => "x <!-- open\n<textarea>\nlater --> end\n",
        'a processing instruction' => "x <!-- open\n<?php\nlater --> end\n",
        'a document type declaration' => "x <!-- open\n<!DOCTYPE html>\nlater --> end\n",
        'a CDATA section' => "x <!-- open\n<![CDATA[\nlater --> end\n",
        'a div HTML block' => "x <!-- open\n<div>\nlater --> end\n",
        'a closing div HTML block' => "x <!-- open\n</div>\nlater --> end\n",
        'a self-closing div HTML block' => "x <!-- open\n<div/>\nlater --> end\n",
        'an uppercase div HTML block with an attribute' => "x <!-- open\n<DIV class=\"a\">\nlater --> end\n",
        'an h2 HTML block' => "x <!-- open\n<h2>\nlater --> end\n",
        'an HTML block with CRLF line endings' => "x <!-- open\r\n<div>\r\nlater --> end\r\n",
        'a thematic break of four stars and a space' => "x <!-- open\n**** \nlater --> end\n",
        'a thematic break of five stars and a space' => "x <!-- open\n***** \nlater --> end\n",
        'a thematic break of five underscores and a space' => "x <!-- open\n_____ \nlater --> end\n",
        'a thematic break of five spaced underscores' => "x <!-- open\n_ _ _ _ _\nlater --> end\n",
        'a thematic break of five spaced dashes' => "x <!-- open\n- - - - -\nlater --> end\n",
        'a thematic break of three star pairs' => "x <!-- open\n** ** **\nlater --> end\n",
        'a thematic break of three underscore pairs' => "x <!-- open\n__ __ __\nlater --> end\n",
        'a thematic break of three dash pairs' => "x <!-- open\n-- -- --\nlater --> end\n",
        'a thematic break of tabbed stars' => "x <!-- open\n*\t*\t*\t*\t\nlater --> end\n",
        'a thematic break of five stars with CRLF line endings' => "x <!-- open\r\n***** \r\nlater --> end\r\n"
      }.each do |name, content|
        it "does not end an unclosed inline comment after #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end
      end

      %w[
        address article aside base basefont blockquote body caption center col colgroup dd details dialog
        dir dl dt fieldset figcaption figure footer form frame frameset h1 h3 h4 h5 h6 head header hr html
        iframe legend li link main menu menuitem nav noframes ol optgroup option p param search section
        summary table tbody td tfoot th thead title tr track ul
      ].each do |tag|
        it "does not end an unclosed inline comment after a #{tag} HTML block" do
          content = "x <!-- open\n<#{tag}>\nlater --> end\n"

          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end
      end

      {
        'closed on its own line' => ["x <!-- a\n<!-- b -->\nc\n", "x <!-- a\n\nc\n"],
        'closed on a later line' => ["x <!-- a\n<!-- b\nc -->\nd\n", "x <!-- a\n\nd\n"],
        'indented three spaces' => ["x <!-- a\n   <!-- b -->\nc\n", "x <!-- a\n   \nc\n"],
        'in a blockquote' => ["> x <!-- a\n> <!-- b -->\n> c\n", "> x <!-- a\n> \n> c\n"]
      }.each do |name, (content, expected)|
        it "does not end an unclosed inline comment at a block comment #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(expected)
        end
      end

      it 'keeps inline code after an unclosed inline comment and a heading' do
        content = "x <!-- open\n# Head\nSee `<!-- in code -->` here.\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'ends an inline comment at a heading-like line indented four spaces' do
        result = transformer.transform("x <!-- a\n    # H\nb --> c\n", remove_comments: true)

        expect(result).to eq("x  c\n")
      end

      it 'ends an inline comment on a heading-like paragraph continuation line indented four spaces' do
        result = transformer.transform("x\n    # H <!-- a\nb --> c\n", remove_comments: true)

        expect(result).to eq("x\n    # H  c\n")
      end

      it 'ends an inline comment at a hash not followed by a space' do
        result = transformer.transform("x <!-- a\n#b --> c\n", remove_comments: true)

        expect(result).to eq("x  c\n")
      end

      {
        'an ordered list item not starting at 1' => "x <!-- a\n2. b\nb --> c\n",
        'an ordered list item starting at 0' => "x <!-- a\n0. b\nb --> c\n",
        'an ordered list item with ten digits' => "x <!-- a\n0000000001. b\nb --> c\n",
        'an empty ordered list item' => "x <!-- a\n1.\nb --> c\n",
        'an empty ordered list item with a trailing space' => "x <!-- a\n1. \nb --> c\n",
        'a lone star' => "x <!-- a\n*\nb --> c\n",
        'a lone plus' => "x <!-- a\n+\nb --> c\n",
        'a dash without a space' => "x <!-- a\n-b\nb --> c\n",
        'an ordinal without a space' => "x <!-- a\n1.b\nb --> c\n",
        'a dash followed by text' => "x <!-- a\n--- b\nb --> c\n",
        'equals split by a space' => "x <!-- a\n== =\nb --> c\n",
        'two stars' => "x <!-- a\n**\nb --> c\n",
        'a span HTML block' => "x <!-- a\n<span>\nb --> c\n",
        'a self-closing pre HTML block' => "x <!-- a\n<pre/>\nb --> c\n",
        'a meta HTML block' => "x <!-- a\n<meta>\nb --> c\n",
        'a divx HTML block' => "x <!-- a\n<divx>\nb --> c\n",
        'a closing pre HTML block' => "x <!-- a\n</pre>\nb --> c\n",
        'a list item indented four spaces' => "x <!-- a\n    - b\nb --> c\n",
        'a blockquote line indented four spaces' => "x <!-- a\n    > b\nb --> c\n",
        'a thematic break indented four spaces' => "x <!-- a\n    ***\nb --> c\n",
        'a setext underline indented four spaces' => "x <!-- a\n    ===\nb --> c\n",
        'an HTML block indented four spaces' => "x <!-- a\n    <div>\nb --> c\n"
      }.each do |name, content|
        it "ends an inline comment at #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq("x  c\n")
        end
      end

      {
        'a sibling ordered item' => "1. x <!-- a\n2. b --> c\n",
        'a lone dash setext underline' => "- x <!-- a\n-\nb --> c\n",
        'a setext underline inside the item' => "- x <!-- a\n  ===\nb --> c\n",
        'a blockquote line' => "1. x <!-- a\n> b --> c\n"
      }.each do |name, content|
        it "does not end an unclosed inline comment in a list item after #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end
      end

      it 'ends an inline comment in a list item at a sibling item indented to its text' do
        result = transformer.transform("1. x <!-- a\n   2. b --> c\n", remove_comments: true)

        expect(result).to eq("1. x  c\n")
      end

      it 'ends an inline comment in a list item at a setext underline left of the item' do
        result = transformer.transform("- x <!-- a\n===\nb --> c\n", remove_comments: true)

        expect(result).to eq("- x  c\n")
      end

      it 'ends an inline comment in a list item at a setext underline indented one space' do
        result = transformer.transform("- x <!-- a\n ===\nb --> c\n", remove_comments: true)

        expect(result).to eq("- x  c\n")
      end

      it 'ends an inline comment in a bullet item at an ordered sibling item indented two spaces' do
        result = transformer.transform("- x <!-- a\n  2. b --> c\n", remove_comments: true)

        expect(result).to eq("- x  c\n")
      end

      {
        'a same-depth quote line' => ["> x <!-- a\n> b --> c\n", "> x  c\n"],
        'a same-depth quote line in a list item' => ["- > x <!-- a\n  > b --> c\n", "- > x  c\n"],
        'a setext underline without a quote marker' => ["> x <!-- a\n===\nb --> c\n", "> x  c\n"]
      }.each do |name, (content, expected)|
        it "ends an inline comment in a blockquote at #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(expected)
        end
      end

      {
        'a list item inside the quote' => "> x <!-- a\n> - b --> c\n",
        'a setext underline inside the quote' => "> x <!-- a\n> ===\n> b --> c\n",
        'a setext underline in a nested quote' => "> x <!-- a\n> > ===\n> b --> c\n",
        'a list item outside the quote' => "> x <!-- a\n- b --> c\n"
      }.each do |name, content|
        it "does not end an unclosed inline comment in a blockquote after #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end
      end

      it 'removes a comment inside an HTML block closed on the same line' do
        result = transformer.transform("<div>\nx <!-- a --> b\n</div>\n", remove_comments: true)

        expect(result).to eq("<div>\nx  b\n</div>\n")
      end

      it 'removes a comment inside an HTML block closed on an earlier line' do
        result = transformer.transform("<div>\nx <!-- a\ny\nz --> b\n</div>\n", remove_comments: true)

        expect(result).to eq("<div>\nx  b\n</div>\n")
      end

      {
        'a sibling ordered item indented one space' => "1. x <!-- a\n 2. b --> c\n",
        'a setext underline three spaces inside the item' => "- x <!-- a\n   ===\nb --> c\n",
        'a nested bullet item' => "- x <!-- a\n    - W1 --> c\n",
        'a nested bullet item under an ordered item' => "1. x <!-- a\n    - W1 --> c\n",
        'a nested bullet item in a quoted list item' => "> - x <!-- a\n>   - W1 --> c\n",
        'a blockquote line inside a list item' => "- x <!-- a\n    > W1 --> c\n",
        'a heading line inside a list item' => "- x <!-- a\n    # W1 --> c\n",
        'a thematic break inside a list item' => "- x <!-- a\n    ***\nW1 --> c\n",
        'an HTML block line inside a list item' => "- x <!-- a\n    <div>\nW1 --> c\n",
        'a blockquote line one space deeper inside a list item' => "- x <!-- a\n     > W1 --> c\n",
        'a sibling item after a wrapped line' => "1. x\n   y <!-- a\n2. b W1 --> c\n",
        'a nested sibling ordered item' => "1. p\n   1. x <!-- a\n   2. W1 --> c\n",
        'a nested sibling bullet item' => "- p\n    - x <!-- a\n    - W1 --> c\n",
        'a quoted list item after a lazily quoted paragraph' => "> p\n    - x <!-- a\n> - W1 --> c\n",
        'an ordinal item indented two spaces after a quoted comment' => "> x <!-- a\n  2. W1 --> c\n",
        'an ordinal item left of a quoted list item' => "> - x <!-- a\n  2. W1 --> c\n",
        'a blockquote line left of a quoted comment in a list item' => "- > x <!-- a\n> W1 --> c\n",
        'a blockquote line inside a nested list item' => "- p\n    - x <!-- a\n    > W1 --> c\n",
        'a setext underline under a lazily quoted list item' => "> p\n- x <!-- a\n  ===\nW1 --> c\n"
      }.each do |name, content|
        it "does not end an unclosed inline comment at #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end
      end

      {
        'a nested ordinal item' => ["1. x <!-- a\n    2. W1 --> c\n", "1. x  c\n"],
        'a nested item indented four spaces past the item' => ["1. x <!-- a\n       - W1 --> c\n", "1. x  c\n"],
        'a bullet item indented four spaces after a paragraph' =>
          ["p\n    - x <!-- a\n    - W1 --> c\n", "p\n    - x  c\n"],
        'an ordinal item after a lazily quoted paragraph' => ["> p\n    - x <!-- a\n> 2. W1 --> c\n",
                                                              "> p\n    - x  c\n"],
        'an ordinal item indented five spaces after a quoted comment' => ["> x <!-- a\n     2. W1 --> c\n", "> x  c\n"],
        'a plain line indented four spaces after a quoted comment' => ["> x <!-- a\n    W1 --> c\n", "> x  c\n"],
        'a setext underline on the quote line of a quoted list item' =>
          ["> - x <!-- a\n> ===\nW1 --> c\n", "> - x  c\n"],
        'a setext underline left of a bullet item after a paragraph' =>
          ["p\n  - x <!-- a\n===\nW1 --> c\n", "p\n  - x  c\n"],
        'a setext underline left of an ordinal item starting at ten' =>
          ["10. x <!-- a\n  ===\nb --> c\n", "10. x  c\n"],
        'a setext underline left of a wrapped line in a list item' =>
          ["- x\n  y <!-- a\n===\nW1 --> c\n", "- x\n  y  c\n"]
      }.each do |name, (content, expected)|
        it "ends an inline comment at #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(expected)
        end
      end

      {
        'an HTML block that ends at a blank line' => "<div>\nx <!-- a\n\nW1 --> c\n",
        'an HTML block opened on the comment line' => "<div>x <!-- a\n\nW1 --> c\n",
        'an HTML block in a blockquote' => "> <div>\n> x <!-- a\n>\n> W1 --> c\n",
        'an HTML block in a list item' => "- <div>\n  x <!-- a\n\n  W1 --> c\n",
        'an HTML block left by leaving its blockquote' => "> <div>\nx <!-- a\n- W1 --> c\n",
        'a type 1 closer before the comment end' => "<pre>\nx <!-- W1\n</pre>\nmore --> c\n",
        'a type 3 closer before the comment end' => "<?php\nx <!-- W1\n?>\nmore --> c\n",
        'a type 4 closer before the comment end' => "<!A\nx <!-- W1\n>\nmore --> c\n",
        'a type 5 closer before the comment end' => "<![CDATA[x\nx <!-- W1\n]]>\nmore --> c\n",
        'a type 7 block ended by the blank line after it' => "<foo bar>\nx <!-- W1\n\nmore --> c\n",
        'a type 7 tag inside a paragraph' => "p\n<foo bar>\nx <!-- W1\n\nmore --> c\n",
        'a deeper blockquote start after a quoted comment' => "> x <!-- a\n> > W1 --> c\n",
        'a comment after non-ASCII text' => "éx <!-- a\n\nW1 --> c\n",
        'an empty list item followed by a blank line' => "-\n\nx <!-- a\n\nW1 --> c\n",
        'a type 1 block closed on the comment line' => "<pre>\nx <!-- a </pre>\nW1 --> c\n",
        'a type 1 block that interrupts a paragraph' => "x\n<pre>\ny <!-- a </pre>\nW1 --> c\n",
        'a script block closed on the comment line' => "<script>\nx <!-- a </script>\nW1 --> c\n",
        'a type 3 block closed on the comment line' => "<?php\nx <!-- a ?>\nW1 --> c\n",
        'a type 4 block closed on the comment line' => "<!DOCTYPE\nx <!-- a >\nW1 --> c\n",
        'a type 5 block closed on the comment line' => "<![CDATA[\nx <!-- a ]]>\nW1 --> c\n",
        'an HTML block left by leaving its list item' => "- <div>\n  x <!-- a\nW1 --> c\n",
        'indented code in a list item' => "- i\n\n      code <!-- a\n  W1 --> c\n",
        'indented code in a list item left by the next line' => "- i\n\n      code <!-- a\nW1 --> c\n",
        'indented code after a paragraph' => "p\n\n    code <!-- a\nW1 --> c\n",
        'a script block' => "<script>\nx <!-- a\n</script>\nW1 --> c\n",
        'a style block' => "<style>\nx <!-- a\n</style>\nW1 --> c\n",
        'a textarea block' => "<textarea>\nx <!-- a\n</textarea>\nW1 --> c\n",
        'an uppercase pre block' => "<PRE>\nx <!-- a\n</PRE>\nW1 --> c\n",
        'a list item left by its empty first lines' => "-\n\n  x <!-- a\n===\nW1 --> c\n",
        'an item left by a quote line' => "- x <!-- a\n> b --> c\n",
        'a quoted paragraph left by a nested quote' => "> x <!-- a\n> > b --> c\n",
        'a quoted paragraph ended by an empty quote line' => "> x <!-- a\n>\n> b --> c\n",
        'an item with emphasis ended by a thematic break' => "- **x** <!-- a\n  ***\n  b --> c\n",
        'an item ended by a nested item at four spaces' => "- x <!-- a\n    - b --> c\n",
        'an item on the closing line of a pre block' => "<pre>\n- x </pre> <!-- a\nW1 --> c\n",
        'an item after a pre block that closes past an empty line' =>
          "- a\n\n<pre>\n\nb\n\n    x <!-- a\n    </pre>\n    W1 --> c\n",
        'indented code after a pre block that holds a list marker' =>
          "<pre>\n\n- z\n</pre>\n\n    x <!-- a\n    W1 --> c\n",
        'indented code in a quote after an empty item' => "- \n>       t <!-- a\n--> c\n",
        'indented code on the marker line of a list item' => "-       t <!-- a\n--> c\n",
        'indented code after a thematic break' => "   ***\n    2. t <!-- a\n--> c\n",
        'a list item before one that starts with a comment' => "x <!-- W1\n- <!-- h\n",
        'indented code after an empty quote line' => "x <!-- a\n>\n   \ty <!-- b\nW1 --> c\n",
        'a list item with a tabbed thematic break before it' => "*\t*\t* \n\t  x <!-- a\nW1 --> c\n",
        'a pre block closed on the comment line after an empty line' => "<pre>\n\ny <!-- a </pre>\nW1 --> c\n",
        'a paragraph after a quoted HTML block and a fence' => "> <pre>\n```\ncode\n```\nx <!-- a\n- W1 --> c\n",
        'a paragraph after a pre block closed in indented lines' =>
          "<pre>\n\n    code\n    </pre>\nx <!-- a\n- W1 --> c\n",
        'a paragraph after a pre block with an empty line' => "<pre>\n\ny\n</pre>\n\nx <!-- a\n- W1 --> c\n",
        'a pre block closed after an empty line' => "<pre>\n\nx <!-- a\n</pre>\nW1 --> c\n",
        'a script block closed after an earlier pre block' =>
          "<pre></pre>\n<script>\n\nx <!-- a\n</script>\nW1 --> c\n",
        'a comment on a space-tab indented line after an empty first line' => "\n \tt <!-- a\nb --> W1\n> z",
        'a comment on a space-tab indented first line' => " \tt <!-- a\nb --> W1\n> z",
        'a type 6 block ended by a spaces-only line' => "<p>\nx <!-- a\n  \nW1 --> c\n",
        'a type 6 block ended by a tab-only line' => "<p>\nx <!-- a\n\t\nW1 --> c\n",
        'a type 6 block ended by a spaces-only line with CRLF line endings' =>
          "<p>\r\nx <!-- a\r\n  \r\nW1 --> c\r\n",
        'a paragraph starting with an inline tag' => "<b>x</b> y <!-- a\n- W1 --> c\n",
        'a type 6 chunk inside an open pre block' => "<pre>\n\n<div>\nx <!-- a </pre>\nW1 --> c\n",
        'a quote line inside an open HTML block' => " <div>\n> <!-- a\n\nW1 --> c\n",
        'a quote line in an open pre block' => "<pre>\n\n> <!-- a\n</pre>\nW1 --> c\n",
        'a quote marker followed by five spaces before a comment' => "- i\n>     <!-- a\nW1 --> c\n",
        'a quote marker indented four spaces after a paragraph' => "p\n    > <!-- a\n\nW1 --> c\n",
        'an indented comment after a heading line in a list item' => "- # h\n      t <!-- a\nW1 --> c\n",
        'a comment on a heading line in a list item' => "- s\n    # h <!-- a\nW1 --> c\n",
        'a type 1 block opened by a tag followed by text in an item' => "- <pre>z\n  x <!-- a\nW1 --> c",
        'a type 6 block opened by a tag followed by text in an item' => "- <div>z\n  x <!-- a\nW1 --> c",
        'a type 7 block opened by a tag alone on an item line' => "- <b>\n  x <!-- a\nW1 --> c",
        'a type 6 block opened in a numbered item' => "1. <div>\n   x <!-- a\nW1 --> c",
        'a type 6 block opened in a quoted paragraph' => "> <div>\n> x <!-- a\nW1 --> c",
        'a comment after a tag in a quote whose first line holds another comment' =>
          "> <details><!-- a\n> <!-- b\n   W0 --> W1",
        'a list item not starting at 1 that starts with a comment after a quote' =>
          "x <!-- a\n> b\n\n10. <!-- z\n--> c\n",
        'a list item that starts with an unclosed comment' => "- <!-- TODO\n- W1",
        'a comment in an item whose closer line is not indented to the item text' => "- <!-- a\n b --> c",
        'a list item that starts with a comment only code closes' =>
          "- <!-- a\n  ```\n  code --> x\n  ```\n- W1 --> c\n",
        'a type 1 block opened in a star item' => "* <pre>z\n  x <!-- a\nW1 --> c\n"
      }.each do |name, content|
        it "keeps an unclosed inline comment in #{name} as text" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end
      end

      {
        'an item whose first line starts the comment and whose indented line holds the closer' =>
          ["- <!-- note\n  more\n  -->\n  Text", "- \n  Text"],
        'an HTML block that closes a list at its first end' =>
          ["<div>\nx <!-- a\n- W1\n--> c\n</div>\n\nBig!news\n", "<div>\nx  c\n</div>\n\nBig!news\n"],
        'a details block inside a list item' => ["- <details><!--\n  - W1\n  --></details>\n",
                                                 "- <details></details>\n"],
        'a same-depth nested quote line' => ["> > x <!-- a\n> > W1 --> c\n", "> > x  c\n"],
        'a lazily quoted list item' => ["> - x\ny <!-- a\n> W1 --> c\n", "> - x\ny  c\n"],
        'a lazily quoted setext underline' => ["> x\ny <!-- a\n===\nW1 --> c\n", "> x\ny  c\n"],
        'a quote line after a lazily quoted paragraph' => ["> x\ny <!-- a\n> W1 --> c\n", "> x\ny  c\n"],
        'an ordinal item that cannot interrupt a paragraph' => ["p\n10. x <!-- a\n2. W1 --> c\n", "p\n10. x  c\n"],
        'a tab-indented list item' => ["-\tx <!-- a\n\tW1 --> c\n", "-\tx  c\n"],
        'a comment closed after non-ASCII text' => ["éx <!-- W1 --> c\n", "éx  c\n"],
        'a block opened by closing span tag' => ["</span>\nx <!-- a\n- W1\n--> c\n", "</span>\nx  c\n"],
        'a block opened by closing tag with a space before its end' =>
          ["</b >\nx <!-- a\n- W1\n--> c\n", "</b >\nx  c\n"],
        'a block opened by closing pre tag' => ["</pre>\nx <!-- a\n- W1\n--> c\n", "</pre>\nx  c\n"],
        'a block opened by closing tag with a hyphen and a digit' =>
          ["</x-y1>\nx <!-- a\n- W1\n--> c\n", "</x-y1>\nx  c\n"],
        'a block opened by self-closing tag' => ["<b/>\nx <!-- a\n- W1\n--> c\n", "<b/>\nx  c\n"],
        'a block opened by tag with an unquoted attribute' => ["<b c=d>\nx <!-- a\n- W1\n--> c\n", "<b c=d>\nx  c\n"],
        'a block opened by tag with a single-quoted attribute' =>
          ["<b c='d'>\nx <!-- a\n- W1\n--> c\n", "<b c='d'>\nx  c\n"],
        'a block opened by tag with a double-quoted attribute' =>
          ["<b c=\"d\">\nx <!-- a\n- W1\n--> c\n", "<b c=\"d\">\nx  c\n"],
        'a block opened by lowercase document type declaration' =>
          ["<!doctype\nx <!-- a\n- W1\n--> c\n", "<!doctype\nx  c\n"],
        'a block opened by a quoted closing tag' =>
          ["> </span>\n> x <!-- a\n> - W1\n> --> c\n", "> </span>\n> x  c\n"],
        'a block opened by a closing tag in a list item' =>
          ["- </span>\n  x <!-- a\n  - W1\n  --> c\n", "- </span>\n  x  c\n"],
        'a processing instruction with a tag end' => ["<?php\nx <!-- a > b\n- W1\n--> c\n?>\n", "<?php\nx  c\n?>\n"],
        'a CDATA section with a tag end' => ["<![CDATA[\nx <!-- a > b\n- W1\n--> c\n]]>\n", "<![CDATA[\nx  c\n]]>\n"],
        'a pre block with a fence' => ["<pre>\nx <!-- a\n```\nW1\n```\n--> c\n</pre>\n", "<pre>\nx  c\n</pre>\n"],
        'a pre block with an empty line' => ["<pre>\n\nx <!-- a\n- W1\n--> c\n</pre>\n", "<pre>\n\nx  c\n</pre>\n"],
        'a script block after a closed pre block' =>
          ["<pre>\n</pre>\n\n<script>\n\nx <!-- a\n- W1\n--> c\n</script>\n",
           "<pre>\n</pre>\n\n<script>\n\nx  c\n</script>\n"],
        'a processing instruction with an empty line' =>
          ["<?php\n\nx <!-- a\n- W1\n--> c\n?>\n", "<?php\n\nx  c\n?>\n"],
        'a CDATA section with an empty line and a tag end' =>
          ["<![CDATA[ >\n\nx <!-- a\n- W1\n--> c\n]]>\n", "<![CDATA[ >\n\nx  c\n]]>\n"],
        'a list item filled on its second line' => ["-\n  p\n\n  x <!-- a\n===\nW1 --> c\n", "-\n  p\n\n  x  c\n"],
        'an HTML block after a closed comment at a line start' =>
          ["<div>\n<!-- z --> q <!-- b\n- W1\n--> c\n", "<div>\n q  c\n"],
        'a paragraph after a closed comment on an indented line' =>
          ["x\n    <!-- z --> q <!-- b\nW1 --> c\n", "x\n     q  c\n"],
        'an HTML block after an earlier comment in it' =>
          ["<div>\n  x <!-- a\n  b -->\n  <!-- W1\n\n  p -->\n</div>\n", "<div>\n  x \n  \n</div>\n"],
        'a list item in a quote with a tab after the quote marker' =>
          ["> - q\n>\n>\tx <!-- a\n> ===\n> W1 --> c\n", "> - q\n>\n>\tx  c\n"],
        'a quoted HTML block after an earlier comment in it' =>
          ["> <div>\n> x <!-- a\n> b -->\n> <!-- W1\n>\n> c -->\n", "> <div>\n> x \n> \n"],
        'an HTML block in a list item after an earlier comment in it' =>
          ["- <div>\n  x <!-- a\n  b -->\n     <!-- W1\n\n  c -->\n", "- <div>\n  x \n     \n"],
        'a paragraph with an earlier comment in it' =>
          ["- x <!-- a\n  b --> y <!-- W1\n  c --> z\n", "- x  y  z\n"],
        'a list item at the end of the content' => ["- x <!-- W1\n  b -->", '- x '],
        'a comment block that starts inside inline code' =>
          ["-     `a\n<!--` b\nx <!-- W1\nd -->\n", "-     `a\n<!--` b\nx \n"],
        'a list item with a tab-indented paragraph' => ["-   q\n\n\tx <!-- W1\n--> c\n", "-   q\n\n\tx  c\n"],
        'a list item not starting at 1 after a quote' =>
          ["  x <!-- a\n> p\n\n2. o\n  x <!-- W1\n--> c\n", "  x <!-- a\n> p\n\n2. o\n  x  c\n"],
        'an HTML block in a list item before a fence' =>
          ["2. <div>\n   x <!-- W1\n   b --> c\n```\ny\n```\n", "2. <div>\n   x  c\n```\ny\n```\n"],
        'a paragraph after a quoted HTML block and a fence' =>
          ["> <pre>\n```\ncode\n```\nx <!-- W1\nb --> c\n", "> <pre>\n```\ncode\n```\nx  c\n"],
        'a paragraph after an HTML block that starts with a comment' =>
          ["<div>\n  <!-- a\n  b -->\n\ny <!-- W1\n2. b --> c\n", "<div>\n  \n\ny  c\n"],
        'a list item after an indented comment in an HTML block' =>
          ["- <div>\n    <!-- a\n    b -->\n\n- z <!-- W1\n  b --> c\n", "- <div>\n    \n\n- z  c\n"],
        'a list item not starting at 1 after a quoted paragraph' =>
          ["  x <!-- a\n> p\n\n2. o <!-- W1\n   b --> c\n", "  x <!-- a\n> p\n\n2. o  c\n"],
        'an item with the closer on its own line' => ["- x <!-- a\n  W1\n  -->\n", "- x \n"],
        'a nested item with the closer on its own line' =>
          ["- i\n  - x <!-- a\n    W1\n    -->\n", "- i\n  - x \n"],
        'an item with emphasis at the start of its lines' =>
          ["- **x** <!-- a\n    *W1* b\n  c --> d\n", "- **x**  d\n"],
        'a quote with the closer on its own line' => ["> x <!-- a\n> W1\n> -->\n", "> x \n"],
        'a quote closed on a lazy line' => ["> x <!-- a\n> b\n    W1 --> c\n", "> x  c\n"],
        'a later nested item after a loose list' =>
          ["- a\n\n  b <!-- c --> d\n\ne\n\n- i\n\n    <!-- W1\n\n    f -->\n", "- a\n\n  b  d\n\ne\n\n- i\n\n    \n"],
        'a quoted list item at the end of the content' => ["> - x <!-- W1\n>   b -->", '> - x '],
        'a list item after two empty lines with CRLF line endings' =>
          ["- i\r\n\r\n\r\n    x <!-- W1\r\n    b --> c\r\n", "- i\r\n\r\n\r\n    x  c\r\n"],
        'a quote in a list item after a comment in an item' =>
          ["1. o\n      <!-- W0\n-->\n\n- > t <!-- W1\n--> c\n", "1. o\n      \n\n- > t  c\n"],
        'a lazy line of nested quotes after an earlier comment' =>
          ["> > - t <!-- a\n   -->\n         <!-- i\n--> c\n", "> > - t \n          c\n"],
        'a comment block that a later comment follows after an empty line' =>
          ["<!-- a\n\n- b --> c\nx <!-- W1\n2. d --> e\n", " c\nx  e\n"],
        'a paragraph with CRLF line endings after an empty line' =>
          ["- a\r\n\r\nx <!-- W1\r\n2. b --> c\r\n", "- a\r\n\r\nx  c\r\n"],
        'nested item text' => ["- i\n  - s\n    x <!-- a\n    W1 --> c\n", "- i\n  - s\n    x  c\n"],
        'a tab-indented item text line' => ["- s\n\tx <!-- a\n\tW1 --> c\n", "- s\n\tx  c\n"],
        'a type 6 block text line' => ["<p>\n  <b>x</b> <!-- a\n  - W1 --> c\n</p>\n", "<p>\n  <b>x</b>  c\n</p>\n"],
        'a type 6 block whose second comment starts on the line the first ends on' =>
          ["<p>\n  <b>x</b> <!-- a\n  - W1 --> c <!-- d\n  x --> y\n</p>\n", "<p>\n  <b>x</b>  c  y\n</p>\n"],
        'a quoted comment block with an empty quote line' => [">    <!-- a\n>\n> W1 --> c\n", ">     c\n"],
        'a quote line in a type 6 block across the empty line that ends it' =>
          ["<p>\n > <!-- a\n\n<p>\nb --> c\n", "<p>\n >  c\n"],
        'an item with an inline tag before the comment on an earlier line' =>
          ["- Use <b>x</b> here\n  Text <!-- a\n  W1 --> end.\n", "- Use <b>x</b> here\n  Text  end.\n"],
        'an item with an autolink before the comment' =>
          ["- See <https://a.b/c> now\n  Text <!-- a\n  W1 --> end.\n", "- See <https://a.b/c> now\n  Text  end.\n"],
        'a second item after an item with an inline tag' =>
          ["- Use <b>x</b> here\n- Text <!-- a\n  W1 --> end.\n", "- Use <b>x</b> here\n- Text  end.\n"],
        'a quote with an inline tag before the comment' =>
          ["> Use <b>x</b> here\n> Text <!-- a\n> W1 --> end.\n", "> Use <b>x</b> here\n> Text  end.\n"],
        'a paragraph with an inline tag before the comment' =>
          ["Use this<br>\nText <!-- a\nW1 --> end.\n", "Use this<br>\nText  end.\n"],
        'an item whose first line starts with a tag followed by text' =>
          ["- <b>Name</b>: words\n  Text <!-- a\n  W1 --> end.\n", "- <b>Name</b>: words\n  Text  end.\n"],
        'an item whose first line is a tag alone' =>
          ["- <b>\n  Text <!-- a\n  W1 --> end.\n", "- <b>\n  Text  end.\n"]
      }.each do |name, (content, expected)|
        it "removes a comment closed inside #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(expected)
        end
      end

      it 'keeps the items after one that starts with an unclosed comment after a wide marker' do
        result = transformer.transform("- x\n    - <!-- TODO\n    - W1\n\nW2 <!-- b --> c", remove_comments: true)

        expect(result).to eq("- x\n    - <!-- TODO\n    - W1\n\nW2  c")
      end

      it 'keeps the items after one that starts with an unclosed comment in a numbered list' do
        result = transformer.transform("10. <!-- TODO\n11. W1\n\nW2 <!-- b --> c", remove_comments: true)

        expect(result).to eq("10. <!-- TODO\n11. W1\n\nW2  c")
      end

      it 'keeps the comment in an HTML block whose hidden code line holds its closer' do
        content = "<pre>\nx <!-- a\n\n    b --> W1\n\n<!-- c --> W2\n</pre>"
        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("<pre>\nx <!-- a\n\n    b --> W1\n\n W2\n</pre>")
      end

      it 'keeps the comment in a type 6 block whose hidden code line holds its closer' do
        result = transformer.transform("<p>x <!-- a\n>     --> W1\n<!-- c --> W2\n</p>", remove_comments: true)

        expect(result).to eq("<p>x <!-- a\n>     --> W1\n W2\n</p>")
      end

      it 'keeps an own-line comment in an HTML block whose hidden code line holds its closer' do
        result = transformer.transform("<pre>\n<!-- a\n\n    b --> W1\n\n<!-- c --> W2\n</pre>", remove_comments: true)

        expect(result).to eq("<pre>\n<!-- a\n\n    b --> W1\n\n W2\n</pre>")
      end

      it 'removes a comment in an HTML block closed past a hidden code line without a closer' do
        result = transformer.transform("<pre>\nx <!-- a\n\n    code\n\n<!-- c --> W2\n</pre>", remove_comments: true)
        expect(result).to eq("<pre>\nx  W2\n</pre>")
      end

      {
        'a tag named in inline code' => "Use `<script>`.\n\n",
        'a tag named in a text line' => "Use the <pre> tag.\n\n",
        'a processing instruction named in a text line' => "Start with <?php here.\n\n",
        'a declaration named in a text line' => "Start with <!DOCTYPE here.\n\n",
        'a pre block that ends with its quote' => "> <pre>\n\n"
      }.each do |name, intro|
        it "removes an own-line comment with a hidden closer after #{name}" do
          content = "#{intro}<!-- a\n\n```html\n<!-- b -->\n```\n\nc\n-->\n\nd\n"

          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq("#{intro}\n\nd\n")
        end
      end

      {
        'in an HTML block with code without a closer' => [
          "<pre>\n<!-- a\n\n    code\n\n--> b\n</pre>\n", "<pre>\n b\n</pre>\n"
        ],
        'in a type 6 block past an earlier hidden closer' => [
          "<div>\nx <!-- a\n>     --> p\ny <!-- b\nz --> c\n", "<div>\nx <!-- a\n>     --> p\ny  c\n"
        ],
        'before a hidden closer that a type 6 block after an empty item holds' => [
          "- \n<div>\nx <!-- a\n  -->\n  ```\n  y --> z\n", "- \n<div>\nx \n  ```\n  y --> z\n"
        ],
        'in an HTML block past an earlier hidden closer' => [
          "<pre>\nx <!-- a\n\n    b --> p\n\ny <!-- c\nz --> d\n</pre>\n",
          "<pre>\nx <!-- a\n\n    b --> p\n\ny  d\n</pre>\n"
        ],
        'past a hidden closer in a type 6 block after a pre block that ends with its quote' => [
          "> <pre>\n\n<div>\n<!-- a\n\n```\n--> b\n```\n--> c\n", "> <pre>\n\n<div>\n c\n"
        ],
        'past a hidden closer in a type 6 block of an item after an earlier comment in it' => [
          "> <pre>\n\n- <div>\n  x <!-- a\n  b -->\n  <!-- c\n  ```\n  y --> z\n  ```\n  --> d\n",
          "> <pre>\n\n- <div>\n  x \n   d\n"
        ],
        'past a hidden closer in a type 6 block that names a tag after a closed pre block' => [
          "<pre>\nw <!-- a\nb -->\n</pre>\n\n<div>\n<pre>\nx <!-- a\ny -->\n<!-- c\n\n```\n--> h\n```\n\n--> d\n",
          "<pre>\nw \n</pre>\n\n<div>\n<pre>\nx \n d\n"
        ],
        'past a hidden closer in the bullet item it starts' => [
          "- <!-- a\n  ```\n  code --> x\n  ```\n  --> y", '-  y'
        ],
        'past two hidden closers in the bullet item it starts' => [
          "- i\n- <!-- a\n\n  ```\n  --> b\n  ```\n\n  c\n\n  ```\n  --> d\n  ```\n  -->\n- e\n", "- i\n- \n- e\n"
        ],
        'past a hidden closer in the numbered item it starts' => [
          "1. <!-- a\n\n   ```sh\n   b --> c\n   ```\n   -->\n2. d\n", "1. \n2. d\n"
        ],
        'past a hidden closer after an item with a pre block' => [
          "- <pre>\n  x <!-- a\n  b -->\n<!-- c\n```\n--> h\n```\n--> d\n", "- <pre>\n  x \n d\n"
        ]
      }.each do |name, (content, expected)|
        it "removes a comment closed #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(expected)
        end
      end

      {
        'a line ending with a two-byte letter' => [
          "- Café\n  - é\n    text <!-- a\n    b --> c\n", "- Café\n  - é\n    text  c\n"
        ],
        'a line ending with an emoji' => [
          "- Café\n  - 😀\n    text <!-- a\n    b --> c\n", "- Café\n  - 😀\n    text  c\n"
        ]
      }.each do |name, (content, expected)|
        it "removes an inline comment in a nested item after #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(expected)
        end
      end

      {
        'a paragraph ending with a two-byte letter' => [
          "Café\n\n  - x <!-- a\n- b --> c\n", "Café\n\n  - x <!-- a\n- b --> c\n"
        ],
        'a paragraph ending with an emoji' => [
          "C😀\n\n  - x <!-- a\n- b --> c\n", "C😀\n\n  - x <!-- a\n- b --> c\n"
        ]
      }.each do |name, (content, expected)|
        it "keeps an unclosed inline comment after #{name} as text" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(expected)
        end
      end

      plain = "```\nputs 1\n```\n\n" * 10
      holds = "```\na --> b\n```\n\n" * 10
      {
        'in the bullet item it starts after ten code blocks' => [
          "#{plain}- <!-- a\n\n  ```\n  c\n  ```\n  -->\n- d\n", "#{plain}- \n- d\n"
        ],
        'in a p block after the eleventh code block' => [
          "#{holds}<p>x <!-- a\n```\nb\n```\n--> d\n", "#{holds}<p>x  d\n"
        ],
        'in a pre block after the eleventh code block' => [
          "#{holds}<pre>\nx <!-- a\n\n```\nb\n```\n--> c\n</pre>\n", "#{holds}<pre>\nx  c\n</pre>\n"
        ]
      }.each do |name, (content, expected)|
        it "removes a comment closed #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(expected)
        end
      end

      it 'keeps a comment in a p block before a hidden closer in the eleventh code block as text' do
        content = "#{plain}<p>x <!-- a\n```\nb --> c\n```\n--> d\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      {
        'an HTML block that the comment line closes' => ["<pre>\n<!-- a </pre>\n"],
        'a CDATA block' => ["<![CDATA[\n<!-- a\n"],
        'a pre block after a tag named in a text line' => ["Use the <pre> tag.\n\n<pre>\n<!-- a\n"],
        'a script block of an ordered item' => ["1) <script>\n   <!-- a\n"],
        'a pre block of a bullet item' => ["- <pre>\n  <!-- a\n"],
        'a pre block of a plus item' => ["+ <pre>\n  <!-- a\n"],
        'a CDATA block after an earlier comment in it' => ["<![CDATA[\nx ", "<!-- a\ny -->", "\n<!-- b\n"],
        'a pre block of an item after an earlier comment in it' => ["- <pre>\n  x ", "<!-- a\n  y -->", "\n  <!-- b\n"]
      }.each do |name, (before, removed, after)|
        it "keeps an own-line comment with a hidden closer in #{name} as text" do
          hidden = "#{after}\n```\n--> c\n```\n--> d\n"

          result = transformer.transform("#{before}#{removed}#{hidden}", remove_comments: true)

          expect(result).to eq("#{before}#{hidden}")
        end
      end

      it 'keeps a comment after text in a CDATA block whose hidden code line holds its closer' do
        content = "<![CDATA[\nx <!-- a\n\n```\n--> b\n```\n--> c\n]]>\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'removes an own-line comment whose closer is hidden in code after an empty line' do
        result = transformer.transform("<!-- a\n\n    b --> W1\n\n<!-- c --> W2\n", remove_comments: true)

        expect(result).to eq(" W2\n")
      end

      {
        'a list marker' => "<!-- z >\n- y --> <!-- a\nW1 --> c\n",
        'text' => "<!-- z > y\nx --> <!-- a\nW1 --> c\n"
      }.each do |name, content|
        it "keeps an unclosed inline comment after a comment block that ends on its line after #{name} as text" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(" <!-- a\nW1 --> c\n")
        end
      end

      it 'keeps a comment indented four spaces after an earlier comment of its paragraph as text' do
        result = transformer.transform("x <!-- a\n    b -->\n    <!-- h\n<pre>\nW1 --> c\n", remove_comments: true)

        expect(result).to eq("x \n    <!-- h\n<pre>\nW1 --> c\n")
      end

      it 'ends a paragraph after an HTML block that starts with a comment on its own lines' do
        result = transformer.transform("<div>\n  <!-- a\n  b -->\n\ny <!-- a\n- W1 --> c\n", remove_comments: true)

        expect(result).to eq("<div>\n  \n\ny <!-- a\n- W1 --> c\n")
      end

      it 'keeps an unclosed comment after a closed one on its line in a list item as text' do
        result = transformer.transform("2. <div>\n   x <!-- c --> <!-- d\n\nW1 --> e\n", remove_comments: true)

        expect(result).to eq("2. <div>\n   x  <!-- d\n\nW1 --> e\n")
      end

      it 'keeps a comment on an indented code line after an empty line and code as text' do
        result = transformer.transform("- ---\n     x\n\ty <!-- c --> <!-- d\n      z --> e\n", remove_comments: true)

        expect(result).to eq("- ---\n     x\n\ty  <!-- d\n      z --> e\n")
      end

      it 'keeps an unclosed comment after a closed one in an HTML block left by leaving its list item as text' do
        result = transformer.transform("- <div>\n  x <!-- a\n  b -->\n  y <!-- c\nW1 --> d\n", remove_comments: true)

        expect(result).to eq("- <div>\n  x \n  y <!-- c\nW1 --> d\n")
      end

      it 'keeps an unclosed comment on the last line of a comment block that ends a paragraph as text' do
        result = transformer.transform("p <!-- q\nr -->\n<!-- z\nx --> <!-- a\nW1 --> c\n", remove_comments: true)

        expect(result).to eq("p \n <!-- a\nW1 --> c\n")
      end

      it 'keeps a comment on an indented lazy line after an earlier comment of a quoted paragraph as text' do
        content = "> q <!-- a\n> b --> c\nplain\n    <!-- i\n- x --> d\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("> q  c\nplain\n    <!-- i\n- x --> d\n")
      end

      it 'keeps a comment on a tab-indented line after a quoted comment block that ends on its line as text' do
        content = ">  <!-- a\n> r --> s\n\tz <!-- a\nb --> c\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(">   s\n\tz <!-- a\nb --> c\n")
      end

      it 'keeps an unclosed comment on the last line of a comment block with an empty line as text' do
        result = transformer.transform("<!-- a\n\nb --> c <!-- d\nW1 --> e\n", remove_comments: true)

        expect(result).to eq(" c <!-- d\nW1 --> e\n")
      end

      it 'keeps an unclosed comment after a comment block that ends on a tag line after an empty line as text' do
        result = transformer.transform("<!-- a\n\n<div> -->\nt <!-- b\n- W1 --> c\n", remove_comments: true)

        expect(result).to eq("\nt <!-- b\n- W1 --> c\n")
      end

      it 'keeps a comment on an indented code line after a comment block closed after an empty line as text' do
        result = transformer.transform("<!-- a\n\n-->\n    t <!-- b\nW1 --> c\n", remove_comments: true)

        expect(result).to eq("\n    t <!-- b\nW1 --> c\n")
      end

      it 'removes a comment after two comment blocks with empty lines, the first with a list marker in it' do
        content = "<!-- a\n\n- x -->\n  <!-- b\n\n  y -->\n  z <!-- c\n     # d --> e\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("\n  \n  z  e\n")
      end

      it 'keeps a comment indented five spaces in an HTML block after an earlier comment in it as text' do
        result = transformer.transform("</div>\nx <!-- a\n2. b -->\n     <!-- c\n\n--> d\n", remove_comments: true)

        expect(result).to eq("</div>\nx \n     <!-- c\n\n--> d\n")
      end

      it 'keeps an unclosed inline comment after a literal code placeholder as text' do
        content = "x <!-- a\n\u00005b\u0000\nb --> c\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("x <!-- a\n\nb --> c\n")
      end

      it 'keeps a comment after a list marker followed by a huge run of spaces as text' do
        content = "- #{' ' * 100_001}<!-- W1\n\nx --> c\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'does not end an unclosed comment on a heading line on the next line' do
        content = "# Head <!-- a\nb --> c\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'does not end an unclosed comment on a blockquote heading line on the next line' do
        content = "> ## Head <!-- a\n> b --> c\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'removes a comment closed on its heading line' do
        result = transformer.transform("# Head <!-- a --> b <!-- c\nd --> e\n", remove_comments: true)

        expect(result).to eq("# Head  b <!-- c\nd --> e\n")
      end

      {
        'four spaces' => "x\n    <!-- a\n\nb -->\nc\n",
        'a tab' => "x\n\t<!-- a\n\nb -->\nc\n",
        'four spaces in a blockquote' => "> x\n>     <!-- a\n>\n> b -->\n",
        'four spaces past a list item' => "- x\n      <!-- a\n\n  b -->\n",
        'four spaces after an indented line' => "x\n  y\n    <!-- c\n\nd -->\ne\n",
        'four spaces after a line indented one space' => " para\n    <!-- c\n\nd -->\ne\n",
        'five spaces after a line indented two spaces' => "  para\n     <!-- c\n\nd -->\ne\n",
        'four spaces past an indented list item continuation' => "- item\n    more\n      <!-- c\n\nd -->\ne\n",
        'four spaces past a closed list' => "- a\n\nfoo\n\n  p\n    <!-- c\n\nd -->\ne\n",
        'four spaces past a list closed by a line indented one space' => "- a\n\n y\n    <!-- c\n\nd -->\ne\n",
        'five spaces past a list whose last item is closed' => "- a\n - c\n\n  p\n     <!-- x\n\ny -->\nz\n",
        'four spaces past a list closed below its indented code' =>
          "- a\n\n      x\n\n y\n    <!-- c\n\nd -->\ne\n"
      }.each do |name, content|
        it "keeps a comment on a paragraph continuation line indented #{name} as inline text" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end
      end

      it 'removes a comment indented two spaces after a blockquote paragraph as a block comment' do
        result = transformer.transform("> x\n>   <!-- a\n>\n> b -->\nc\n", remove_comments: true)

        expect(result).to eq("> x\n>   \nc\n")
      end

      it 'keeps a later comment on the line of a block comment inline' do
        content = "<!-- a --> x <!-- b\n\nc -->\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(" x <!-- b\n\nc -->\n")
      end

      it 'keeps a comment inline after inline code that hides a comment at its line start' do
        content = "-     `a\n<!--`<!-- c\n\nd -->\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      {
        'past a list marker on the second line after an empty first line' => "\n-     <!-- a\n\nb -->\n\n  - c",
        'past a list marker on the first line before a nested list' => "-     <!-- a\n\nb -->\n\n  - c\n",
        'after a blank line in a list item' => "- x\n\n      <!-- c\n\nd -->\ne\n",
        'after a blank line that closes a list with a wide marker' => "-    x\n\n    <!-- c\n\nd -->\ne\n",
        'past a list marker that interrupts a paragraph' => "x\n-     <!-- a\n\nb -->\nc\n",
        'past a nested list marker' => "- a\n  x\n  -     <!-- b\n\nc -->\nd\n",
        'after a blank line that closes a later list' => "- a\n\nq\n\n-    x\n\n    <!-- c\n\nd -->\ne\n",
        'before a list' => "x\n    <!-- a\n\nb -->\n- y\n",
        'after a heading that closes a list' => "- item\n# H\npara\n    <!-- c\n\nd -->\ne\n",
        'after a thematic break that closes a list' => "- item\n---\npara\n    <!-- c\n\nd -->\ne\n",
        'after a four-dash thematic break that closes a list' => "- item\n----\npara\n    <!-- c\n\nd -->\ne\n",
        'after a thematic break inside a list item' => "- item\n  ***\npara\n    <!-- c\n\nd -->\ne\n",
        'after a fence that closes a list' => "- item\n```\ncode\n```\npara\n    <!-- c\n\nd -->\ne\n",
        'after an HTML block that closes a list' => "- item\n<div>\npara\n    <!-- c\n\nd -->\ne\n",
        'after a heading that closes a list in a blockquote' =>
          "> - item\n> # H\n> para\n>     <!-- c\n>\n> d -->\ne\n",
        'after a heading in a list item' => "- item\n  # H\npara\n    <!-- c\n\nd -->\ne\n",
        'after a fence in a list item' => "- item\n  ```\n  x\n  ```\npara\n    <!-- c\n\nd -->\ne\n",
        'past a list item that holds a heading' => "- item\n  # H\n  para\n      <!-- c\n\nd -->\ne\n",
        'after a fence that closes a list before a paragraph line' =>
          "- item\n```\nx\n```\n  p\n    <!-- c\n\nd -->\ne\n",
        'after a heading that closes a list before a paragraph line' => "- item\n# H\n  p\n    <!-- c\n\nd -->\ne\n"
      }.each do |name, content|
        it "keeps a comment indented as code #{name} as text" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end
      end

      it 'keeps an indented comment as text below a list closed after an earlier indented comment' do
        content = " - item\n      <!-- c\n\nx -->\n\n  p\n      <!-- d\n\ne -->\nf\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(" - item\n      \n\n  p\n      <!-- d\n\ne -->\nf\n")
      end

      it 'keeps an indented comment as text below a list that an earlier indented comment was in' do
        content = "- a\n  x\n      <!-- c -->\n\n y\n    <!-- d\n\ne -->\nf\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n  x\n      \n\n y\n    <!-- d\n\ne -->\nf\n")
      end

      it 'removes an indented comment in the list item that an earlier indented comment was in' do
        content = "- a\n\n  x\n      <!-- c -->\n\n  y\n    <!-- d\n\ne -->\nf\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n\n  x\n      \n\n  y\n    \nf\n")
      end

      it 'does not end an unclosed inline comment at a fence in a list item with a wide marker' do
        content = "1.  x <!-- a\n    ```\n    code\n    ```\n    later --> end\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'keeps a comment indented four spaces past a list marker on the first line as text' do
        content = "-     <!-- a\n\nb -->\n\nc\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      {
        'in a list item' => ["- x\n    <!-- a\n\nb -->\nc\n", "- x\n    \nc\n"],
        'after a setext underline that leaves a list open' =>
          ["- item\n===\n    <!-- c\n\nd -->\ne\n", "- item\n===\n    \ne\n"],
        'after a blank line in a list item' => ["- x\n\n    <!-- a\n\nb -->\nc\n", "- x\n\n    \nc\n"],
        'after a line of spaces in a list item' => ["- x\n \n     <!-- a\n\n  b -->\n", "- x\n \n     \n"],
        'with a tab in a list item' => ["- x\n   \t<!-- a\n\nb -->\nc\n", "- x\n   \t\nc\n"],
        'in a list item in a blockquote' => ["> - x\n>     <!-- a\n>\n> b -->\nc\n", "> - x\n>     \nc\n"],
        'after a lazy continuation line' => ["- item\nlazy\n    <!-- c\n\nd -->\ne\n", "- item\nlazy\n    \ne\n"],
        'in a second list item paragraph' => ["- a\n\n  para\n    <!-- c\n\nd -->\ne\n", "- a\n\n  para\n    \ne\n"],
        'after a fence in a nested list item' => [
          "- a\n  - b\n    ```\n    x\n    ```\n    <!-- c\n\nd -->\ne\n",
          "- a\n  - b\n    ```\n    x\n    ```\n    \ne\n"
        ],
        'after a fence and a paragraph line in an ordered list item' => [
          "1. Step\n   ```\n   x\n   ```\n   more\n    <!-- c\n\nd -->\ne\n",
          "1. Step\n   ```\n   x\n   ```\n   more\n    \ne\n"
        ],
        'after a fence in a list item' => [
          "- a\n  ```\n  x\n  ```\n    <!-- c\n\nd -->\ne\n", "- a\n  ```\n  x\n  ```\n    \ne\n"
        ],
        'after a fence and a paragraph line in a list item' => [
          "- a\n  ```\n  x\n  ```\n  para\n    <!-- c\n\nd -->\ne\n", "- a\n  ```\n  x\n  ```\n  para\n    \ne\n"
        ],
        'after a fence in a list item in a blockquote' => [
          "> - a\n>   ```\n>   x\n>   ```\n>     <!-- c\n>\n> d -->\ne\n", "> - a\n>   ```\n>   x\n>   ```\n>     \ne\n"
        ],
        'after a fence in a blockquote in a list item' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\nd -->\ne\n", "- a\n  > ```\n  > x\n  > ```\n    \ne\n"
        ],
        'after a tilde fence in a blockquote in a list item' => [
          "- a\n  > ~~~\n  > x\n  > ~~~\n    <!-- c\n\nd -->\ne\n", "- a\n  > ~~~\n  > x\n  > ~~~\n    \ne\n"
        ],
        'after a paragraph and a fence in a blockquote in a list item' => [
          "- a\n  > q\n  > ```\n  > x\n  > ```\n    <!-- c\n\nd -->\ne\n",
          "- a\n  > q\n  > ```\n  > x\n  > ```\n    \ne\n"
        ],
        'after a fence in a blockquote in an ordered list item' => [
          "1. a\n   > ```\n   > x\n   > ```\n     <!-- c\n\nd -->\ne\n", "1. a\n   > ```\n   > x\n   > ```\n     \ne\n"
        ],
        'after a fence in a blockquote in a list item with CRLF line endings' => [
          "- a\r\n  > ```\r\n  > x\r\n  > ```\r\n    <!-- c\r\n\r\nd -->\r\ne\r\n",
          "- a\r\n  > ```\r\n  > x\r\n  > ```\r\n    \r\ne\r\n"
        ],
        'after a paragraph in a blockquote in a list item' => [
          "- a\n  > p\n    <!-- c\n\nd -->\ne\n", "- a\n  > p\n    \ne\n"
        ],
        'after a fence in a blockquote in a nested list item' => [
          "- a\n  - b\n    > ```\n    > x\n    > ```\n      <!-- c\n\nd -->\ne\n",
          "- a\n  - b\n    > ```\n    > x\n    > ```\n      \ne\n"
        ],
        'after a fence in a blockquote in a list item with a wide marker' => [
          "1.  a\n    > ```\n    > x\n    > ```\n      <!-- c\n\nd -->\ne\n",
          "1.  a\n    > ```\n    > x\n    > ```\n      \ne\n"
        ],
        'after a tab-indented fence in a list item' => [
          "- a\n\n\t```\n\tx\n\t```\n    <!-- c\n\nd -->\ne\n", "- a\n\n\t```\n\tx\n\t```\n    \ne\n"
        ],
        'after a blank line in an ordered list item with a parenthesis' => [
          "1) a\n\n    <!-- c\n\nd -->\ne\n", "1) a\n\n    \ne\n"
        ],
        'after a comment line that closes a list' => [
          "- item\n<!-- z -->\npara\n    <!-- c\n\nd -->\ne\n", "- item\n\npara\n    <!-- c\n\nd -->\ne\n"
        ],
        'after a blank line in a list item in a blockquote' => [
          "> - x\n>\n>     <!-- a\n>\n> b -->\nc\n", "> - x\n>\n>     \nc\n"
        ],
        'after two blank lines in a list item' => [
          "- a\n\n\n  para\n    <!-- c\n\nd -->\ne\n", "- a\n\n\n  para\n    \ne\n"
        ],
        'in a list item that interrupts a paragraph after a closed list' => [
          "- a\n\nq\n- b\n    <!-- c\n\nd -->\ne\n", "- a\n\nq\n- b\n    \ne\n"
        ],
        'after a wide list marker' => ["-   x\n      <!-- c\n\nd -->\ne\n", "-   x\n      \ne\n"],
        'in a later paragraph after a nested list' => [
          "- a\n  - b\n\n  para\n    <!-- c\n\nd -->\ne\n", "- a\n  - b\n\n  para\n    \ne\n"
        ]
      }.each do |name, (content, expected)|
        it "removes a comment indented four spaces #{name} as a block comment" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(expected)
        end
      end

      it 'removes a comment indented at the item text column after a fence in a blockquote in the item' do
        content = "- a\n  > ```\n  > x\n  > ```\n  <!-- c\n\nd -->\ne\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n  > ```\n  > x\n  > ```\n  \ne\n")
      end

      it 'removes a comment indented one column past the item text after a fence in a blockquote in the item' do
        content = "- a\n  > ```\n  > x\n  > ```\n   <!-- c\n\nd -->\ne\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n  > ```\n  > x\n  > ```\n   \ne\n")
      end

      it 'removes a comment indented three columns past the item text after a fence in a blockquote in the item' do
        content = "- a\n  > ```\n  > x\n  > ```\n     <!-- c\n\nd -->\ne\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n  > ```\n  > x\n  > ```\n     \ne\n")
      end

      it 'removes a one-line comment indented past a fence in a blockquote in a list item' do
        content = "- a\n  > ```\n  > x\n  > ```\n    <!-- c -->\ne\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n  > ```\n  > x\n  > ```\n    \ne\n")
      end

      it 'keeps a comment indented four columns past a list item after a fence in a blockquote in the item' do
        content = "- a\n  > ```\n  > x\n  > ```\n      <!-- c\n\nd -->\ne\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'keeps a comment indented past a fence in a nested blockquote in a list item' do
        content = "- a\n  > q\n  > > ```\n  > > x\n  > > ```\n      <!-- c\n\nd -->\ne\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      {
        'after a paragraph in a blockquote in a list item' => [
          "- a\n  > p\n  >\n  >     code <!-- c -->\n  > e\n",
          "- a\n  > p\n  >\n\n  > e\n"
        ],
        'after a heading in a blockquote in a list item' => [
          "- a\n  > # H\n  >\n  >     code <!-- c -->\n  > e\n",
          "- a\n  > # H\n  >\n\n  > e\n"
        ],
        'after a fence in a blockquote in a list item' => [
          "- a\n  > ```\n  > x\n  > ```\n  >\n  >     code <!-- c -->\n  > e\n",
          "- a\n\n  >\n\n  > e\n"
        ],
        'after a blank line and a blockquote in a list item' => [
          "- a\n\n  > note\n  >\n  >     html <!-- keep me -->\n",
          "- a\n\n  > note\n  >\n\n"
        ],
        'after a blockquote indented less than the item text' => [
          "- a\n\n > quote\n\n    code <!-- keep me -->\n",
          "- a\n\n > quote\n\n\n"
        ],
        'after a heading in a blockquote indented less than the item text' => [
          "- a\n > # H\n\n    code <!-- c -->\n\nend\n",
          "- a\n > # H\n\n\n\nend\n"
        ],
        'after a fence in a blockquote indented less than the item text' => [
          "- a\n\n > ```\n > x\n > ```\n\n    code <!-- c -->\n\nend\n",
          "- a\n\n\n\n\n\nend\n"
        ],
        'after a blockquote in an ordered list item, indented less than the item text' => [
          "1. a\n\n  > note\n\n    code <!-- c -->\n\nend\n",
          "1. a\n\n  > note\n\n\n\nend\n"
        ],
        'after a blockquote in a list item with a two-digit marker, indented less than the item text' => [
          "10. a\n\n   > note\n\n    code <!-- c -->\n\nend\n",
          "10. a\n\n   > note\n\n\n\nend\n"
        ],
        'four columns past the item text after a blockquote in the item' => [
          "- a\n\n  > note\n\n      code <!-- c -->\n\nend\n",
          "- a\n\n  > note\n\n\n\nend\n"
        ]
      }.each do |name, (content, code_expected)|
        it "keeps a comment in indented code #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end

        it "removes the indented code #{name}" do
          result = transformer.transform(content, remove_code_examples: true)

          expect(result).to eq(code_expected)
        end
      end

      # A run of indented lines that would become code is kept as text when it is the text of the
      # innermost open list item: its first line is indented four columns or more but no more than
      # three columns past the item's text, and the run is plain item text, a whole comment, or a
      # comment whose closer comes later in the item or on a following line. Any other run stays
      # code.
      {
        'on two tabs after the quote closes' => [
          "- a\n  > ```\n  > x\n  > ```\n\t\tHID <!-- X -->\n",
          "- a\n\n"
        ],
        'after a blank line outside a reopened quote' => [
          "> - a\n>   > ```\n>   > x\n>   > ```\n>\n\n    HID <!-- X -->\n",
          "> - a\n\n>\n\n\n"
        ],
        'after a lazy paragraph line' => [
          "- a\n  > ```\n  > x\n  > ```\n\n para\n\n    HID <!-- X -->\n",
          "- a\n\n\n para\n\n\n"
        ],
        'after a lazy quote at the item column' => [
          "- a\n  > ```\n  > x\n  > ```\n > r\n\n    HID <!-- X -->\n",
          "- a\n\n > r\n\n\n"
        ],
        'after a thematic break on the run' => [
          "- a\n  > ```\n  > x\n  > ```\n\n    ---\n      HID <!-- X -->\n",
          "- a\n\n\n    ---\n\n"
        ],
        'after a heading in the run' => [
          "- a\n  > ```\n  > x\n  > ```\n\n    para\n    # H\n      HID <!-- X -->\n",
          "- a\n\n\n    para\n    # H\n\n"
        ],
        'inside an indented fence opened in the run' => [
          "- a\n  > ```\n  > x\n  > ```\n\n    ```\n    x\n\n    HID <!-- X -->\n\n    y\n    ```\n",
          "- a\n\n\n\n\n\n\n\n"
        ],
        'inside a quote fence opened in the run' => [
          "- a\n  > ```\n  > x\n  > ```\n\n    > ```\n    > HID <!-- X -->\n    > ```\n",
          "- a\n\n\n\n"
        ],
        'after an HTML block in the run' => [
          "- a\n  > ```\n  > x\n  > ```\n\n    <pre>\n    x</pre>\n      HID <!-- X -->\n",
          "- a\n\n\n\n"
        ],
        'after a thematic break before the quote' => [
          "* * *\n  > q\n\n    HID <!-- X -->\n",
          "* * *\n  > q\n\n\n"
        ],
        'inside a fence opened by the item' => [
          "- ```\n  > q\n\n    HID <!-- X -->\n  ```\n",
          "- ```\n  > q\n\n\n"
        ],
        'after a numbered item that follows text' => [
          "text\n2. a\n   > q\n\n    HID <!-- X -->\n",
          "text\n2. a\n   > q\n\n\n"
        ],
        'after an empty item' => [
          "-\n\n  > q\n\n    HID <!-- X -->\n",
          "-\n\n  > q\n\n\n"
        ],
        'after an unclosed HTML block' => [
          "<div>\n- a\n\n  > q\n\n    HID <!-- X -->\n```\n",
          "<div>\n- a\n\n  > q\n\n\n"
        ],
        'after a fence closed by an indented line' => [
          "```\nx\n    ```\n- a\n  > q\n\n    HID <!-- X -->\n```\n",
          "\n- a\n  > q\n\n\n"
        ],
        'after a fence closed lazily' => [
          "- a\n  ```\n  x\ny\n```\n- b\n  > q\n\n    HID <!-- X -->\n```\n",
          "- a\n\n- b\n  > q\n\n\n"
        ],
        'after a fence inside an unclosed HTML block' => [
          "<div>\n```\nx\n\ny\n```\n\n- a\n  > q\n\n    HID <!-- X -->\n```\n",
          "<div>\n\n\n- a\n  > q\n\n\n"
        ],
        'after an HTML block at the item indent' => [
          "- a\n  > q\n\n  <pre>\n\n    x</pre>\n      HID <!-- X -->\n",
          "- a\n  > q\n\n  <pre>\n\n\n"
        ],
        'after a comment opened shallower than the run' => [
          "- a\n  > ```\n  > x\n  > ```\n\n  <!-- c\n\n    d -->\n      HID <!-- X -->\n",
          "- a\n\n\n  <!-- c\n\n\n"
        ],
        'after a setext underline in the run' => [
          "- a\n  > ```\n  > x\n  > ```\n\n    para\n    ===\n      HID <!-- X -->\n",
          "- a\n\n\n\n"
        ],
        'in a quote reopened past a nested quote' => [
          "- x\n  > - a\n  >   > q\n>\n  >     HID <!-- X -->\n",
          "- x\n  > - a\n  >   > q\n>\n\n"
        ]
      }.each do |name, (content, code_expected)|
        it "keeps a comment in indented code #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end

        it "removes the indented code #{name}" do
          result = transformer.transform(content, remove_code_examples: true)

          expect(result).to eq(code_expected)
        end
      end

      {
        'after a quote closed by a blank line' => [
          "- a\n\n  > q\n\n    HID <!-- X -->\n",
          "- a\n\n  > q\n\n    HID \n"
        ],
        'after a heading in the item quote' => [
          "- a\n  > # H\n\n    HID <!-- X -->\n",
          "- a\n  > # H\n\n    HID \n"
        ],
        'six columns past a numbered item' => [
          "1. a\n   > q\n\n      HID <!-- X -->\n",
          "1. a\n   > q\n\n      HID \n"
        ],
        'beside the second numbered item' => [
          "1. a\n2. b\n   > q\n\n     HID <!-- X -->\n",
          "1. a\n2. b\n   > q\n\n     HID \n"
        ],
        'on a lazily continued item in a quote' => [
          "> - b\npara\n>     code <!-- c -->\n",
          "> - b\npara\n>     code \n"
        ]
      }.each do |name, (content, comment_expected)|
        it "removes a comment in item text #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(comment_expected)
        end

        it "keeps the item text #{name} with remove_code_examples" do
          result = transformer.transform(content, remove_code_examples: true)

          expect(result).to eq(content)
        end
      end

      {
        'that spans to a line outside the item' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\nd -->\ne\n",
          "- a\n  > ```\n  > x\n  > ```\n    \ne\n",
          "- a\n\n    <!-- c\n\nd -->\ne\n"
        ],
        'after a quote fence left unclosed' => [
          "- a\n  > ```\n  > x\n    HID <!-- X -->\n",
          "- a\n  > ```\n  > x\n    HID \n",
          "- a\n\n    HID <!-- X -->\n"
        ],
        'on a tab after the quote closes' => [
          "- a\n  > ```\n  > x\n  > ```\n\tHID <!-- X -->\n",
          "- a\n  > ```\n  > x\n  > ```\n\tHID \n",
          "- a\n\n\tHID <!-- X -->\n"
        ],
        'on the item text and a deeper line' => [
          "- a\n  > ```\n  > x\n  > ```\n    para\n      HID <!-- X -->\n",
          "- a\n  > ```\n  > x\n  > ```\n    para\n      HID \n",
          "- a\n\n    para\n      HID <!-- X -->\n"
        ],
        'after a second quoted fence' => [
          "- a\n  > ```\n  > x\n  > ```\n\n  > ```\n  > x\n  > ```\n    <!-- c -->\ne\n",
          "- a\n  > ```\n  > x\n  > ```\n\n  > ```\n  > x\n  > ```\n    \ne\n",
          "- a\n\n\n\n    <!-- c -->\ne\n"
        ],
        'in a quote reopened inside the item' => [
          "> - a\n>   > ```\n>   > x\n>   > ```\n>\n>     HID <!-- X -->\n",
          "> - a\n>   > ```\n>   > x\n>   > ```\n>\n>     HID \n",
          "> - a\n\n>\n>     HID <!-- X -->\n"
        ],
        'as a comment closed inside the item' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n      d -->\ne\n",
          "- a\n  > ```\n  > x\n  > ```\n    \ne\n",
          "- a\n\n    <!-- c\n      d -->\ne\n"
        ],
        'with carriage returns' => [
          "- a\r\n  > ```\r\n  > x\r\n  > ```\r\n    <!-- c\r\n\r\nd -->\r\ne\r\n",
          "- a\r\n  > ```\r\n  > x\r\n  > ```\r\n    \r\ne\r\n",
          "- a\r\n\r\n    <!-- c\r\n\r\nd -->\r\ne\r\n"
        ],
        'on a nested item after a sibling item' => [
          "- a\n  > ```\n  > x\n  > ```\n- b\n    - c\n\n        HID <!-- X -->\n",
          "- a\n  > ```\n  > x\n  > ```\n- b\n    - c\n\n        HID \n",
          "- a\n\n- b\n    - c\n\n        HID <!-- X -->\n"
        ],
        'after an indented fence line' => [
          "- a\n  > ```\n  > x\n  > ```\n\n    ```\n\nHID <!-- X -->\n",
          "- a\n  > ```\n  > x\n  > ```\n\n    ```\n\nHID \n",
          "- a\n\n\n\n\nHID <!-- X -->\n"
        ]
      }.each do |name, (content, comment_expected, code_expected)|
        it "removes a comment in item text #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(comment_expected)
        end

        it "keeps the item text #{name} with remove_code_examples" do
          result = transformer.transform(content, remove_code_examples: true)

          expect(result).to eq(code_expected)
        end
      end

      it 'keeps the text around a comment whose closer leaves the item' do
        content = "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\nfoo\n\n    d -->\n\nImportant.\n\n<!-- other -->\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\nfoo\n\n    d -->\n\nImportant.\n\n\n")
      end

      it 'keeps the text around a comment whose closer leaves the item with remove_code_examples' do
        content = "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\nfoo\n\n    d -->\n\nImportant.\n\n<!-- other -->\n"

        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("- a\n\n\nfoo\n\n\n\nImportant.\n\n<!-- other -->\n")
      end

      it 'keeps a comment after an unclosed comment whose closer line opens a new one' do
        content = "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\nHID <!-- X -->\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\nHID \n")
      end

      it 'keeps a comment after an unclosed comment whose closer line opens a new one with remove_code_examples' do
        content = "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\nHID <!-- X -->\n"

        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("- a\n\n\nHID <!-- X -->\n")
      end

      it 'keeps a comment after an unclosed comment interrupted by a fence' do
        content = "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\n  ```\n  x -->\n  ```\n\nHID <!-- X -->\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\n  ```\n  x -->\n  ```\n\nHID \n")
      end

      it 'keeps a comment after an unclosed comment interrupted by a fence with remove_code_examples' do
        content = "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\n  ```\n  x -->\n  ```\n\nHID <!-- X -->\n"

        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("- a\n\n\n\n\nHID <!-- X -->\n")
      end

      it 'removes a comment after a heading in the run even with inline code around it' do
        content = "- a\n  > ```\n  > x\n  > ```\n\n    # H `x\n  a <!-- X --> `b`\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n  > ```\n  > x\n  > ```\n\n    # H `x\n  a  `b`\n")
      end

      it 'removes the heading run with inline code around the comment with remove_code_examples' do
        content = "- a\n  > ```\n  > x\n  > ```\n\n    # H `x\n  a <!-- X --> `b`\n"

        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("- a\n\n\n\n  a <!-- X --> \n")
      end

      it 'keeps a comment in indented code with a closed comment and a deeper line' do
        content = "- a\n  > ```\n  > x\n  > ```\n    <!-- c -->\n      code <!-- X -->\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n  > ```\n  > x\n  > ```\n    \n      code <!-- X -->\n")
      end

      it 'removes the indented code with a closed comment and a deeper line' do
        content = "- a\n  > ```\n  > x\n  > ```\n    <!-- c -->\n      code\n"

        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("- a\n\n    <!-- c -->\n\n")
      end

      # What the scan does with the lines a kept comment reaches: the closer line is passed as text
      # and the line after it is scanned again, so a fence there opens code and indented lines past
      # the item become code. Each entry pins both modes.
      {
        'a fence after the closer line of a comment that spans the item text' => [
          "- a\n  > q\n\n    <!-- c\n    w1 `x\nd2 -->\n```\nw4\n",
          "- a\n  > q\n\n    \n```\nw4\n",
          "- a\n  > q\n\n    <!-- c\n    w1 `x\nd2 -->\n\n"
        ],
        'a list item after a passed closer line' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c -->\n- b1\n  </pre>\n\n    d4 -->\n  - b5\n",
          "- a\n  > ```\n  > x\n  > ```\n    \n- b1\n  </pre>\n\n    d4 -->\n  - b5\n",
          "- a\n\n    <!-- c -->\n- b1\n  </pre>\n\n    d4 -->\n  - b5\n"
        ],
        'indented code after a blank line that follows a closed comment run' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c -->\n\n      w2\n",
          "- a\n  > ```\n  > x\n  > ```\n    \n\n      w2\n",
          "- a\n\n    <!-- c -->\n\n\n"
        ],
        'a refused run closed by its own line ends the item' => [
          "- a\n  > q\n\n      w0\n    - b1\n    ---\n\n\n    - b5\n",
          "- a\n  > q\n\n      w0\n    - b1\n    ---\n\n\n    - b5\n",
          "- a\n  > q\n\n\n\n\n\n"
        ],
        'an HTML block opened before the list ends at its blank line' => [
          "<div>\n\n- a\n  > q\n\n    HID1 <!-- X -->\n",
          "<div>\n\n- a\n  > q\n\n    HID1 \n",
          "<div>\n\n- a\n  > q\n\n    HID1 <!-- X -->\n"
        ],
        'an HTML comment block opened before the list ends at its closer' => [
          "<!-- c\nd -->\n- a\n  > q\n\n    HID1 <!-- X -->\n",
          "\n- a\n  > q\n\n    HID1 \n",
          "<!-- c\nd -->\n- a\n  > q\n\n    HID1 <!-- X -->\n"
        ],
        'a run whose comment nests another opener' => [
          "- a\n  > q\n\n    <!-- c\n    <!-- c -->\n",
          "- a\n  > q\n\n    <!-- c\n    <!-- c -->\n",
          "- a\n  > q\n\n\n"
        ],
        'a closer line outside the quote depth of the comment' => [
          "> - a\n>   > ```\n>   > x\n>   > ```\n>     <!-- c0\n\n    d2 -->\n",
          "> - a\n>   > ```\n>   > x\n>   > ```\n>     <!-- c0\n\n    d2 -->\n",
          "> - a\n\n\n\n"
        ],
        'a fence line that carries the comment closer' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\n``` -->\nHID1 <!-- X -->\n```\nend\n",
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\n``` -->\nHID1 <!-- X -->\n```\nend\n",
          "- a\n\n\n\nend\n"
        ],
        'a line that opens a new comment before the closer' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\n  <!-- e\n  d -->\nend\n",
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\n  \nend\n",
          "- a\n\n\n  <!-- e\n  d -->\nend\n"
        ],
        'a quoted line inside an open comment run' => [
          "- a\n  > ```\n  > x\n    <!-- c0\n  > w1\nd -->\n",
          "- a\n  > ```\n  > x\n    <!-- c0\n  > w1\nd -->\n",
          "- a\n\n  > w1\nd -->\n"
        ],
        'a plain text run with an unclosed inline comment' => [
          "- a\n  > ```\n  > x\n  > ```\n    para <!-- c\n\nw1 -->\n",
          "- a\n  > ```\n  > x\n  > ```\n    para <!-- c\n\nw1 -->\n",
          "- a\n\n\nw1 -->\n"
        ],
        'a heading line deeper than the item column' => [
          "- a\n  > ```\n  > x\n  > ```\n    para\n      # H\n      HID1 <!-- X -->\n",
          "- a\n  > ```\n  > x\n  > ```\n    para\n      # H\n      HID1 \n",
          "- a\n\n    para\n      # H\n      HID1 <!-- X -->\n"
        ],
        'a fence opened on the line after a closed comment run' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c -->\n```sh\nmake HID <!-- X -->\n```\n\nAfter one.\n",
          "- a\n  > ```\n  > x\n  > ```\n    \n```sh\nmake HID <!-- X -->\n```\n\nAfter one.\n",
          "- a\n\n    <!-- c -->\n\n\nAfter one.\n"
        ],
        'a fence opened after the closer of a comment run' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\nd -->\n```sh\nmake HID <!-- X -->\n```\n\nAfter one.\n",
          "- a\n  > ```\n  > x\n  > ```\n    \n```sh\nmake HID <!-- X -->\n```\n\nAfter one.\n",
          "- a\n\n    <!-- c\n\nd -->\n\n\nAfter one.\n"
        ],
        'indented code after a passed closer outside the item' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\nd -->\n\n    code HID <!-- X -->\n\nend\n",
          "- a\n  > ```\n  > x\n  > ```\n    \n\n    code HID <!-- X -->\n\nend\n",
          "- a\n\n    <!-- c\n\nd -->\n\n\n\nend\n"
        ],
        'a deeper code line right after a closed comment run' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c -->\n      code HID <!-- X -->\n",
          "- a\n  > ```\n  > x\n  > ```\n    \n      code HID <!-- X -->\n",
          "- a\n\n    <!-- c -->\n\n"
        ],
        'indented code after text and a blank line past a closed comment run' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c -->\nout\n\n    code HID <!-- X -->\n",
          "- a\n  > ```\n  > x\n  > ```\n    \nout\n\n    code HID <!-- X -->\n",
          "- a\n\n    <!-- c -->\nout\n\n\n"
        ],
        'an indented fence after a closer line that settles the run' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\n    d -->\n    ```sh\n    " \
          "make HID <!-- X -->\n    ```\n\nAfter one.\n",
          "- a\n  > ```\n  > x\n  > ```\n    \n    ```sh\n    make HID <!-- X -->\n    ```\n\nAfter one.\n",
          "- a\n\n    <!-- c\n\n    d -->\n\n\nAfter one.\n"
        ],
        'a closer line that opens a list item' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n- b -->\n\n    HID <!-- X -->\n",
          "- a\n  > ```\n  > x\n  > ```\n    \n\n    HID \n",
          "- a\n\n    <!-- c\n- b -->\n\n    HID <!-- X -->\n"
        ],
        'an indented text line right after a passed closer' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\nd -->\n    HID <!-- X -->\n",
          "- a\n  > ```\n  > x\n  > ```\n    \n    HID \n",
          "- a\n\n    <!-- c\n\nd -->\n    HID <!-- X -->\n"
        ],
        'a closer line carrying a backtick run' => [
          "- a\n  > ```\n  > x\n  > ```\n    <!-- c\n\n    it`s -->\ne\n",
          "- a\n  > ```\n  > x\n  > ```\n    \ne\n",
          "- a\n\n    <!-- c\n\n    it`s -->\ne\n"
        ],
        'a deeper thematic break line after a paragraph line, as on master' => [
          "- a\n  > ```\n  > x\n  > ```\n    para\n         ---\n    HID1 <!-- X -->\n",
          "- a\n  > ```\n  > x\n  > ```\n    para\n         ---\n    HID1 <!-- X -->\n",
          "- a\n\n"
        ]
      }.each do |name, (content, comment_expected, code_expected)|
        it "keeps the comment run #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(comment_expected)
        end

        it "removes the indented code #{name}" do
          result = transformer.transform(content, remove_code_examples: true)

          expect(result).to eq(code_expected)
        end
      end

      it 'keeps a comment in indented code after a comment that spans the item start' do
        content = "<!--\n\n- a\n  x -->\n  > q\n\n    HID <!-- X -->\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("\n  > q\n\n    HID <!-- X -->\n")
      end

      it 'removes the indented code after a comment that spans the item start' do
        content = "<!--\n\n- a\n  x -->\n  > q\n\n    HID <!-- X -->\n"

        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("<!--\n\n- a\n  x -->\n  > q\n\n\n")
      end

      it 'removes a comment after a fence in a blockquote in a list item in a blockquote' do
        content = "> - a\n>   > ```\n>   > x\n>   > ```\n>     <!-- c -->\n> e\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("> - a\n>   > ```\n>   > x\n>   > ```\n>     \n> e\n")
      end

      it 'keeps the line after a fence in a blockquote in a list item in a blockquote' do
        content = "> - a\n>   > ```\n>   > x\n>   > ```\n>     <!-- c -->\n> e\n"

        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("> - a\n\n>     <!-- c -->\n> e\n")
      end

      it 'keeps a paragraph line after a fence in a blockquote in a list item in a blockquote' do
        content = "> - a\n>   > ```\n>   > x\n>   > ```\n>     para\n> e\n"

        result = transformer.transform(content, remove_code_examples: true)

        expect(result).to eq("> - a\n\n>     para\n> e\n")
      end

      it 'removes a comment after a fence in a blockquote in a list item with a two-digit marker' do
        content = "10. a\n    > ```\n    > x\n    > ```\n      <!-- c\n\nd -->\ne\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("10. a\n    > ```\n    > x\n    > ```\n      \ne\n")
      end

      it 'removes a comment after a fence in a nested blockquote in a list item' do
        content = "- a\n  > > ```\n  > > x\n  > > ```\n  > <!-- c\n\nd -->\ne\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n  > > ```\n  > > x\n  > > ```\n  > \ne\n")
      end

      it 'keeps a comment in indented code after a heading in a list item in a blockquote' do
        content = "> - a\n> # H\n>\n>     code <!-- c -->\n> e\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'keeps a comment in indented code after a fence in a list item in a blockquote' do
        content = "> - a\n> ```\n> x\n> ```\n>\n>     code <!-- c -->\n> e\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'removes a comment on a tab-indented item line after a blank line' do
        content = "- a\n\n\tx\n\n    code <!-- c -->\ne\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n\n\tx\n\n    code \ne\n")
      end

      it 'keeps a comment in indented code after a blank line ends the list' do
        content = "- a\n\npara\n\n    code <!-- c -->\ne\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'keeps a comment in indented code in a blockquote reopened after a shallower one' do
        content = "> > - a\n\n> x\n\n> >\n> >     code <!-- c -->\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it "removes a comment at a wide item's text after a nested list and a blank line" do
        content = "> q\n-   x\n    - c\n\n    <!-- c -->\n> - b\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("> q\n-   x\n    - c\n\n    \n> - b\n")
      end

      it 'removes a comment on a line shallower than the item that only continues it lazily' do
        content = "> - b\n para\n >     code <!-- c -->\n > e\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("> - b\n para\n >     code \n > e\n")
      end

      it 'keeps a comment in code after a heading interrupts a lazily continued item' do
        content = "  > - b\n# H\n >     code <!-- c -->\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      it 'keeps a comment in a fence that interrupts a lazily continued item' do
        content = "> - b\n para\n > ```\n > <!-- c -->\n > ```\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq(content)
      end

      {
        'in a blockquote' => "> Type <!-- open.\n>\n> Write `<!-- note -->` here.\n",
        'with CRLF line endings' => "Type <!-- open.\r\n\r\nWrite `<!-- note -->` here.\r\n"
      }.each do |name, content|
        it "keeps inline code after an unclosed inline comment #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end
      end

      ["-<!-- a\n\nb -->\n", "-- <!-- a\n\nb -->\n"].each do |content|
        it "does not treat a comment after a marker-like prefix as a block comment: #{content.inspect}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end
      end

      it 'ends an inline comment on a later line of its paragraph' do
        result = transformer.transform("x <!-- a\nb --> c\n", remove_comments: true)

        expect(result).to eq("x  c\n")
      end

      {
        'at the start of a line' => ["<!-- a\n\nb -->\nc\n", "\nc\n"],
        'after an unclosed inline comment' => ["x <!-- a\n<!-- b\n\nc -->\nd\n", "x <!-- a\n\nd\n"],
        'in a list item' => ["- <!-- a\n\n  b -->\n- c\n", "- \n- c\n"],
        'in a blockquote' => ["> <!-- a\n\n> b -->\nc\n", "> \nc\n"],
        'in an ordered list item' => ["1. <!-- a\n\n   b -->\n2. c\n", "1. \n2. c\n"]
      }.each do |name, (content, expected)|
        it "removes a block comment #{name} across a blank line" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(expected)
        end
      end

      it 'removes a comment after an escaped backtick' do
        result = transformer.transform("\\`<!-- a --> `b`\n", remove_comments: true)

        expect(result).to eq("\\` `b`\n")
      end

      it 'keeps a comment inside inline code that starts first' do
        content = "Use `<!-- -->` here.\n<!-- x -->\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("Use `<!-- -->` here.\n\n")
      end

      {
        'an inline image' => [{ remove_images: true }, 'Text ![oops', 'See ![img](i.png)'],
        'a reference image alt text' => [{ remove_images: true }, 'Text ![oops', 'See ![img][ref]'],
        'a reference image label' => [{ remove_images: true }, 'Text ![a][oops', 'See ![img][ref]'],
        'a badge' => [{ remove_badges: true }, 'Text ![oops', 'See ![b](https://img.shields.io/x.svg)'],
        'a linked badge' => [
          { remove_badges: true }, 'Text [![oops', 'See [![b](https://img.shields.io/x.svg)](https://ci.com)'
        ]
      }.each do |name, (options, opening, image)|
        it "does not let #{name} cross a code block" do
          code = "```ruby\na = [1]\n```\n"
          content = "#{opening}\n\n#{code}\n#{image}\n"

          result = transformer.transform(content, options)

          expect(result).to eq("#{opening}\n\n#{code}\nSee \n")
        end
      end

      it 'removes an image whose alt text holds inline code with a bracket' do
        result = transformer.transform("![a `]` b](i.png) x\n", remove_images: true)

        expect(result).to eq(" x\n")
      end

      it 'removes a comment around a code block with the code' do
        content = "<!--\n```\ncode\n```\n-->\nText.\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("\nText.\n")
      end

      it 'removes one quote level from code inside a blockquote' do
        content = "> Note:\n>\n> ```markdown\n> > quoted\n> <!-- keep -->\n>\n> ```\n"

        result = transformer.transform(content, remove_blockquotes: true, remove_comments: true)

        expect(result).to eq("Note:\n```markdown\n> quoted\n<!-- keep -->\n\n```\n")
      end

      # A quoted item's column must not leak out of its quote, so the line after the closed quote is
      # measured against the outer content.
      {
        'after a quote closed by a blank line' => [
          "> - a\n\n  > q\n\n    code <!-- c -->\n", "> - a\n\n  > q\n\n\n"
        ],
        'after a quote closed by a blank line and a heading' => [
          "> - a\n\n  > q\n\n  > # H\n\n    code <!-- c -->\n", "> - a\n\n  > q\n\n  > # H\n\n\n"
        ],
        'after an ordered item in a quote closed by a blank line' => [
          "> 1. a\n\n   > q\n\n     code <!-- c -->\n", "> 1. a\n\n   > q\n\n\n"
        ],
        'from a deeper quote back to the outer level' => [
          "> - a\n>   > ```\n>   > x\n>   > ```\n\n    HID <!-- X -->\n", "> - a\n\n\n\n"
        ],
        'after a heading on the item column following the quote' => [
          "- a\n  > ```\n  > x\n  > ```\n\n    # H\n      HID <!-- X -->\n", "- a\n\n\n    # H\n\n"
        ]
      }.each do |name, (content, without_examples)|
        it "keeps a comment in indented code #{name}" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(content)
        end

        it "removes the indented code #{name} with remove_code_examples" do
          result = transformer.transform(content, remove_code_examples: true)

          expect(result).to eq(without_examples)
        end
      end

      # Nested list text stays list text, both when the comment is removed and when code examples
      # are.
      {
        'in a nested item inside its quote' => [
          "> - a\n>     - b\n>\n>         HID <!-- X -->\n", "> - a\n>     - b\n>\n>         HID \n"
        ],
        'in a 4-space nested item' => [
          "- a\n   - b\n\n        text <!-- c -->\n", "- a\n   - b\n\n        text \n"
        ],
        'in an item after an empty item' => [
          "-\n  a\n\n     text <!-- c -->\n", "-\n  a\n\n     text \n"
        ],
        'in the outer item after a nested one' => [
          "- a\n  - b\n\n  back\n\n    text <!-- c -->\n", "- a\n  - b\n\n  back\n\n    text \n"
        ],
        'in a loose nested item' => [
          "- a\n\n    - b\n\n        - c <!-- c -->\n", "- a\n\n    - b\n\n        - c \n"
        ],
        'in an item after a tab-indented item' => [
          "-\ta\n\n      text <!-- c -->\n", "-\ta\n\n      text \n"
        ],
        'in the fourth level of 2-space nesting' => [
          "- a\n  - b\n    - c\n      - d\n\n        text <!-- c -->\n",
          "- a\n  - b\n    - c\n      - d\n\n        text \n"
        ],
        'in a 4-space nested item after a blank line' => [
          "- a\n    - b\n\n      HID <!-- X -->\n", "- a\n    - b\n\n      HID \n"
        ],
        'in a deeply nested item of another marker' => [
          "* a\n    * b\n        * c\n\n            HID <!-- X -->\n",
          "* a\n    * b\n        * c\n\n            HID \n"
        ]
      }.each do |name, (content, with_comment_removed)|
        it "removes a comment #{name} as a block comment" do
          result = transformer.transform(content, remove_comments: true)

          expect(result).to eq(with_comment_removed)
        end

        it "keeps the nested list text #{name} with remove_code_examples" do
          result = transformer.transform(content, remove_code_examples: true)

          expect(result).to eq(content)
        end
      end

      it 'removes a comment in a quote one level below a quote that held a closed fence' do
        content = "- a\n  > ```\n  > x\n  > ```\n  >   - b\n  >     > q\n  >         HID <!-- X -->\n"

        result = transformer.transform(content, remove_comments: true)

        expect(result).to eq("- a\n  > ```\n  > x\n  > ```\n  >   - b\n  >     > q\n  >         HID \n")
      end
    end

    context 'with a block' do
      let(:content) { "<!-- c -->\n[a](a.md)\n\n```\n<!-- kept --> [b](b.md)\n```\n" }

      it 'runs the block on cleaned content with code hidden and restores the code' do
        seen = nil

        result = transformer.transform(content, remove_comments: true) do |text|
          seen = text
          text.sub('a.md', 'x.md')
        end

        expect(seen).not_to include('<!--', 'b.md')
        expect(result).to eq("\n[a](x.md)\n\n```\n<!-- kept --> [b](b.md)\n```\n")
      end

      it 'runs the block when no removal applies' do
        result = transformer.transform(content) { |text| text.sub('a.md', 'x.md') }

        expect(result).to eq(content.sub('a.md', 'x.md'))
      end

      it 'runs the block after code examples are removed' do
        result = transformer.transform(content, remove_code_examples: true) { |text| "#{text}end\n" }

        expect(result).to eq("<!-- c -->\n[a](a.md)\n\n\nend\n")
      end
    end

    context 'with no options' do
      it 'returns content unchanged' do
        content = <<~MD
          ---
          layout: post
          ---

          # Title

          <!-- Comment -->

          Content.
        MD

        result = transformer.transform(content)

        expect(result).to eq(content)
      end
    end
  end
end
