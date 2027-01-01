# frozen_string_literal: true

require 'llm_docs_builder/generator'
require 'tempfile'
require 'fileutils'

RSpec.describe LlmDocsBuilder::Generator do
  let(:temp_dir) { Dir.mktmpdir }

  after do
    FileUtils.rm_rf(temp_dir)
  end

  describe '#initialize' do
    it 'sets docs_path and options' do
      gen = described_class.new('/path/to/docs', title: 'Test')
      expect(gen.docs_path).to eq('/path/to/docs')
      expect(gen.options).to eq({ title: 'Test' })
    end
  end

  describe '#generate' do
    it 'generates llms.txt content from directory' do
      File.write(File.join(temp_dir, 'README.md'), "# Test Project\n\nA test project")
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n\nA helpful guide")

      gen = described_class.new(temp_dir)
      content = gen.generate

      expect(content).to include('# Test Project')
      expect(content).to include('## Documentation')
      expect(content).to include('[Test Project](README.md)')
      expect(content).to include('[Guide](guide.md)')
    end

    it 'generates llms.txt with base_url' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n\nA guide")

      gen = described_class.new(temp_dir, base_url: 'https://example.com')
      content = gen.generate

      expect(content).to include('https://example.com/guide.md')
    end

    it 'percent-encodes paths with spaces in llms.txt entries' do
      FileUtils.mkdir_p(File.join(temp_dir, 'my docs'))
      File.write(File.join(temp_dir, 'my docs', 'a b.md'), "# AB\n\nSpaced")

      expect(described_class.new(temp_dir).generate).to include('- [AB](my%20docs/a%20b.md)')

      gen = described_class.new(temp_dir, base_url: 'https://example.com/docs/')
      expect(gen.generate).to include('- [AB](https://example.com/docs/my%20docs/a%20b.md)')
    end

    it 'writes to output file when specified' do
      File.write(File.join(temp_dir, 'README.md'), "# Project\n\nDescription")
      output_path = File.join(temp_dir, 'llms.txt')

      gen = described_class.new(temp_dir, output: output_path)
      content = gen.generate

      expect(File.exist?(output_path)).to be true
      expect(File.read(output_path)).to eq(content)
    end

    it 'uses custom title and description when provided' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n\nA guide")

      gen = described_class.new(temp_dir, title: 'Custom Title', description: 'Custom description')
      content = gen.generate

      expect(content).to include('# Custom Title')
      expect(content).to include('> Custom description')
    end

    it 'separates the body from the sections with one blank line' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n")

      gen = described_class.new(temp_dir, title: 'Project', description: 'Brief', body: "Line one.\nLine two.\n")

      expect(gen.generate).to eq(<<~MD)
        # Project

        > Brief

        Line one.
        Line two.

        ## Documentation

        - [Guide](guide.md)
      MD
    end

    it 'separates a body with several trailing newlines from the sections with one blank line' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n")

      gen = described_class.new(temp_dir, title: 'Project', description: 'Brief', body: "Line one.\n\n\n")

      expect(gen.generate).to eq(<<~MD)
        # Project

        > Brief

        Line one.

        ## Documentation

        - [Guide](guide.md)
      MD
    end

    it 'adds no body lines for a newline-only body' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n")

      gen = described_class.new(temp_dir, title: 'Project', description: 'Brief', body: "\n")

      expect(gen.generate).to eq(<<~MD)
        # Project

        > Brief

        ## Documentation

        - [Guide](guide.md)
      MD
    end

    it 'puts one blank line after the title when there is no description' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n")

      gen = described_class.new(temp_dir, title: 'Project')

      expect(gen.generate).to eq(<<~MD)
        # Project

        ## Documentation

        - [Guide](guide.md)
      MD
    end

    it 'handles single file path' do
      file_path = File.join(temp_dir, 'single.md')
      File.write(file_path, "# Single File\n\nContent here")

      gen = described_class.new(file_path)
      content = gen.generate

      expect(content).to include('[Single File](single.md)')
    end

    it 'handles non-existent path' do
      gen = described_class.new('/nonexistent/path')
      content = gen.generate

      expect(content).to include('# llm-docs-builder')
      expect(content.lines.count).to be < 10 # No files listed
    end

    describe 'page priority' do
      def section_and_label(filename)
        File.write(File.join(temp_dir, filename), "# Page\n\nPage text")
        content = described_class.new(temp_dir, include_metadata: true, include_priority: true).generate

        [content[/^## (.+)$/, 1], content[/priority:\w+/]]
      end

      {
        'README.md' => ['Documentation', 'priority:high'],
        'readme.md' => ['Documentation', 'priority:high'],
        'getting-started.md' => ['Documentation', 'priority:high'],
        'user-guide.md' => ['Documentation', 'priority:medium'],
        'api.md' => ['Documentation', 'priority:medium'],
        'api-reference.md' => ['Documentation', 'priority:medium'],
        'configuration.md' => ['Documentation', 'priority:medium'],
        'random-file.md' => ['Documentation', 'priority:medium'],
        'tutorial.md' => ['Examples', 'priority:medium'],
        'examples.md' => ['Examples', 'priority:medium'],
        'command-reference.md' => ['Optional', 'priority:low'],
        'advanced.md' => ['Optional', 'priority:low']
      }.each do |filename, (section, label)|
        it "puts #{filename} in #{section} with #{label}" do
          expect(section_and_label(filename)).to eq([section, label])
        end
      end
    end
  end

  describe 'title extraction' do
    it 'uses the first H1 header as the page title' do
      File.write(File.join(temp_dir, 'file.md'), "# My Title\n\nSome content")

      expect(described_class.new(temp_dir).generate).to include('- [My Title](file.md)')
    end

    it 'strips whitespace from the extracted title' do
      File.write(File.join(temp_dir, 'file.md'), "#   Title With Spaces   \n\nContent")

      expect(described_class.new(temp_dir).generate).to include('- [Title With Spaces](file.md)')
    end

    it 'generates a title from the filename when there is no H1 header' do
      File.write(File.join(temp_dir, 'my-awesome_file.md'), "Some content without a header\n")

      expect(described_class.new(temp_dir).generate).to include('- [My Awesome File](my-awesome_file.md)')
    end
  end

  describe 'description extraction' do
    def description_for(content)
      File.write(File.join(temp_dir, 'file.md'), content)

      described_class.new(temp_dir).generate[/^- \[Title\]\(file\.md\): (.*)$/, 1]
    end

    it 'extracts the first paragraph after the title' do
      content = "# Title\n\nThis is the description.\nIt continues here.\n\nSecond paragraph"

      description = description_for(content)
      expect(description).to eq('This is the description. It continues here.')
    end

    it 'skips empty lines before the description' do
      content = "# Title\n\n\n\nDescription here"

      description = description_for(content)
      expect(description).to eq('Description here')
    end

    it 'truncates the description to 200 characters' do
      long_text = 'a' * 300
      content = "# Title\n\n#{long_text}"

      description = description_for(content)
      expect(description.length).to eq(200)
    end

    it 'joins a multi-line paragraph into a single line' do
      content = "# Title\n\n1. up: [up](../intro.md)\n2. self: [self](#self)\n"

      description = description_for(content)
      expect(description).to eq('1. up: [up](../intro.md) 2. self: [self](#self)')
    end

    it 'does not cut a link at the 200 character limit' do
      content = "# Title\n\n#{'a' * 180} [anchor](https://example.com/guide.md#anchor) tail"

      description = description_for(content)
      expect(description).to eq('a' * 180)
    end

    it 'does not cut an image at the 200 character limit' do
      content = "# Title\n\n#{'a' * 180} ![logo](https://example.com/logo.png) tail"

      description = description_for(content)
      expect(description).to eq('a' * 180)
    end

    it 'keeps a link that ends within the 200 character limit' do
      link = '[guide](https://example.com/guide.md)'
      content = "# Title\n\n#{'a' * (199 - link.length)} #{link} #{'b' * 50}"

      description = description_for(content)
      expect(description).to eq("#{'a' * (199 - link.length)} #{link}")
    end

    it 'does not cut a linked image at the 200 character limit' do
      badge = '[![Gem Version](https://badge.fury.io/rb/x.svg)](https://rubygems.org/gems/x)'
      content = "# Title\n\n#{'a' * 150} #{badge} tail"

      description = description_for(content)
      expect(description).to eq('a' * 150)
    end

    it 'does not cut a link with nested brackets at the 200 character limit' do
      content = "# Title\n\n#{'a' * 170} [see [docs]](https://example.com/docs/page.md) tail"

      description = description_for(content)
      expect(description).to eq('a' * 170)
    end

    it 'does not cut a link whose URL contains parentheses' do
      link = '[Foo](https://en.wikipedia.org/wiki/Foo_(bar))'
      content = "# Title\n\n#{'a' * (200 - link.length)} #{link} tail"

      description = description_for(content)
      expect(description).to eq('a' * (200 - link.length))
    end

    it 'does not cut a reference link at the 200 character limit' do
      content = "# Title\n\n#{'a' * 190} [anchor text][ref-label] tail"

      description = description_for(content)
      expect(description).to eq('a' * 190)
    end

    it 'does not treat an unclosed bracket as a link' do
      content = "# Title\n\nRanges use half-open notation [start, end) everywhere. #{'a' * 250}"

      description = description_for(content)
      expect(description).to eq("Ranges use half-open notation [start, end) everywhere. #{'a' * 250}".slice(0, 200))
    end

    it 'does not treat a link with an unclosed URL as reaching the 200 character limit' do
      content = "# Title\n\nSee [docs](http://x.com for more. #{'a' * 250}"

      description = description_for(content)
      expect(description).to eq("See [docs](http://x.com for more. #{'a' * 250}".slice(0, 200))
    end
  end

  describe 'front matter' do
    def entry_for(content)
      File.write(File.join(temp_dir, 'file.md'), content)

      described_class.new(temp_dir).generate[/^- \[.*\]\(file\.md\).*$/, 0]
    end

    it 'uses the front matter title and description' do
      content = "---\ntitle: FM Title\ndescription: FM description\n---\n\n# H1 Title\n\nBody text."

      expect(entry_for(content)).to eq('- [FM Title](file.md): FM description')
    end

    it 'falls back to the H1 and the first paragraph when only the title is set' do
      content = "---\ntitle: FM Title\n---\n\n# H1 Title\n\nBody text."

      expect(entry_for(content)).to eq('- [FM Title](file.md): Body text.')
    end

    it 'falls back to the H1 and the first paragraph when only the description is set' do
      content = "---\ndescription: FM description\n---\n\n# H1 Title\n\nBody text."

      expect(entry_for(content)).to eq('- [H1 Title](file.md): FM description')
    end

    it 'falls back to the filename when the front matter has a title and the page has no H1' do
      content = "---\ntitle: FM Title\n---\nSome text."

      expect(entry_for(content)).to eq('- [FM Title](file.md): Some text.')
    end

    it 'falls back to the filename when the front matter has a description and the page has no H1' do
      content = "---\ndescription: FM description\n---\nSome text."

      expect(entry_for(content)).to eq('- [File](file.md): FM description')
    end

    it 'strips an empty block and reads no keys' do
      content = "---\n---\n\n# Title\n\nText."

      expect(entry_for(content)).to eq('- [Title](file.md): Text.')
    end

    it 'strips a comments-only block and reads no keys' do
      content = "---\n# draft: true\n---\n\n# Title\n\nText."

      expect(entry_for(content)).to eq('- [Title](file.md): Text.')
    end

    it 'strips an invalid YAML block and reads no keys' do
      content = "---\ntitle: Foo: bar\n---\n\n# Title\n\nText."

      expect(entry_for(content)).to eq('- [Title](file.md): Text.')
    end

    it 'reads keys after a list or nested hash value' do
      content = "---\ntitle: T\ntags:\n  - a\nmeta:\n  key: value\ndescription: D\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [T](file.md): D')
    end

    it 'reads a title before a trailing list value' do
      content = "---\ntitle: T\ntags:\n  - a\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [T](file.md): Body.')
    end

    it 'ignores the value of an explicit key' do
      content = "---\ntitle: ~\n? [k]\n: v\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [H1](file.md): Body.')
    end

    it 'reads a key after an aliased value' do
      content = "---\nanchor: base\nalias_key: *anchor\ntitle: T\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [T](file.md): Body.')
    end

    it 'ignores a title key nested in a flow map or a list' do
      content = "---\nx: {title: no}\ntags:\n  - title: z\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [H1](file.md): Body.')
    end

    it 'keeps the first value of a repeated key' do
      content = "---\ntitle: A\ntitle: B\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [A](file.md): Body.')
    end

    it 'strips a block with trailing spaces on its delimiter lines' do
      content = "--- \ntitle: T\n--- \n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [T](file.md): Body.')
    end

    it 'does not treat a four-dash line as the closing line' do
      content = "---\ntitle: T\n----\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [H1](file.md): Body.')
    end

    it 'reads only the first YAML document of a block' do
      content = "---\ntitle: A\n...\ndescription: B\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [A](file.md): Body.')
    end

    it 'keeps a thematic break and its title' do
      content = "---\n\n# Title\n\nText.\n---"

      expect(entry_for(content)).to eq('- [Title](file.md): ---')
    end

    it 'keeps a block with a blank line after the opening on a CRLF page' do
      content = "---\r\n\r\n---\r\n\r\n# Title\r\n\r\nText.\r\n"

      expect(entry_for(content)).to eq('- [Title](file.md): ---')
    end

    it 'keeps a block with a spaces-only line after the opening' do
      content = "---\n \n---\n\n# Title\n\nText."

      expect(entry_for(content)).to eq('- [Title](file.md): ---')
    end

    it 'keeps a block with a blank line after an opening line with trailing spaces' do
      content = "---  \n\n---\n\n# Title\n\nText."

      expect(entry_for(content)).to eq('- [Title](file.md): ---')
    end

    it 'keeps page text between thematic breaks that parses as a mapping' do
      content = "---\n\n# Project\n\nStatus: beta\n\n---\n\n# Install\n\nIntro text."

      expect(entry_for(content)).to eq('- [Project](file.md): ---')
    end

    it 'keeps a mapping after a blank line whose title is blank' do
      content = "---\n\n# Project\n\ntitle:\n\n---\n\nIntro text."

      expect(entry_for(content)).to eq('- [Project](file.md): ---')
    end

    it 'reads a title after a blank line' do
      content = "---\n\ntitle: FM Title\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [FM Title](file.md): Body.')
    end

    it 'reads a description after a blank line' do
      content = "---\n\n# draft: true\ndescription: FM description\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [H1](file.md): FM description')
    end

    it 'reads an escaped title key after a blank line' do
      content = "---\n\n\"\\x74itle\": FM Title\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [FM Title](file.md): Body.')
    end

    it 'strips a mapping without a title or description' do
      content = "---\nlayout: page\n---\n\n# Title\n\nText."

      expect(entry_for(content)).to eq('- [Title](file.md): Text.')
    end

    it 'keeps a block that opens with a four-dash line' do
      content = "----\ntitle: X\n---\n\n# Title\n\nBody."

      expect(entry_for(content)).to eq('- [Title](file.md): ---- title: X ---')
    end

    it 'keeps a block whose YAML root is a scalar' do
      content = "---\njust text\n---\n\n# Title\n\nBody."

      expect(entry_for(content)).to eq('- [Title](file.md): --- just text ---')
    end

    it 'keeps a block whose YAML root is a list' do
      content = "---\n- a\n- b\n---\n\n# Title\n\nBody."

      expect(entry_for(content)).to eq('- [Title](file.md): --- - a - b ---')
    end

    it 'strips a TOML block and reads no keys' do
      content = "+++\ntitle = 'X'\n+++\n\n# Title\n\nText."

      expect(entry_for(content)).to eq('- [Title](file.md): Text.')
    end

    it 'keeps an unclosed block' do
      content = "---\ntitle: X\n\n# Title\n\nBody."

      expect(entry_for(content)).to eq('- [Title](file.md): --- title: X')
    end

    it 'uses a number title as written' do
      content = "---\ntitle: 1.10\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [1.10](file.md): Body.')
    end

    it 'uses a date title as written' do
      content = "---\ntitle: 2024-01-01\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [2024-01-01](file.md): Body.')
    end

    it 'falls back on plain null values' do
      content = "---\ntitle: ~\ndescription: null\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [H1](file.md): Body.')
    end

    it 'falls back on capitalized plain null values' do
      content = "---\ntitle: Null\ndescription: NULL\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [H1](file.md): Body.')
    end

    it 'falls back on an empty or blank value' do
      content = "---\ntitle:\ndescription: \"  \"\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [H1](file.md): Body.')
    end

    it 'falls back on a list or nested hash value' do
      content = "---\ntitle:\n  - a\n  - b\ndescription:\n  key: value\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [H1](file.md): Body.')
    end

    it 'falls back on an aliased value' do
      content = "---\nanchor: text\ntitle: *anchor\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [H1](file.md): Body.')
    end

    it 'uses a quoted null title as text' do
      content = "---\ntitle: \"null\"\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [null](file.md): Body.')
    end

    it 'squishes a folded description to one line' do
      content = "---\ndescription: >\n  line one\n  line two\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [H1](file.md): line one line two')
    end

    it 'squishes a literal description to one line' do
      content = "---\ndescription: |\n  line one\n  line two\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [H1](file.md): line one line two')
    end

    it 'squishes a folded title to one line' do
      content = "---\ntitle: >\n  two\n  words\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [two words](file.md): Body.')
    end

    it 'squishes a literal title to one line' do
      content = "---\ntitle: |\n  two\n  words\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [two words](file.md): Body.')
    end

    it 'truncates a front matter description to 200 characters' do
      content = "---\ndescription: #{'a' * 300}\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq("- [H1](file.md): #{'a' * 200}")
    end

    it 'drops a front matter link cut by the 200 character limit' do
      text = "#{'a' * 180} [anchor](https://example.com/guide.md#anchor) tail"
      content = "---\ndescription: #{text}\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq("- [H1](file.md): #{'a' * 180}")
    end

    it 'reads front matter from a CRLF page' do
      content = "---\r\ntitle: FM Title\r\n---\r\n\r\n# H1\r\n\r\nBody.\r\n"

      expect(entry_for(content)).to eq('- [FM Title](file.md): Body.')
    end

    it 'uses the H1 for a page with invalid YAML and still lists the other pages' do
      File.write(File.join(temp_dir, 'bad.md'), "---\ntitle: Foo: bar\n---\n\n# One\n\nFirst.")
      File.write(File.join(temp_dir, 'good.md'), "# Two\n\nSecond.")

      content = described_class.new(temp_dir).generate

      expect(content).to include('- [One](bad.md): First.')
      expect(content).to include('- [Two](good.md): Second.')
    end

    it 'uses the title beside a date and a tagged value' do
      content = "---\ntitle: FM Title\ndate: 2024-01-01\nobj: !ruby/object Object {}\n---\n\n# H1\n\nBody."

      expect(entry_for(content)).to eq('- [FM Title](file.md): Body.')
    end

    it 'counts front matter in token estimates without transformations' do
      File.write(File.join(temp_dir, 'guide.md'), "---\ntitle: FM\n---\n\n# Guide\n\nBody.")
      with = described_class.new(temp_dir, include_metadata: true, include_tokens: true).generate

      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n\nBody.")
      without = described_class.new(temp_dir, include_metadata: true, include_tokens: true).generate

      expect(with[/tokens:(\d+)/, 1].to_i).to be > without[/tokens:(\d+)/, 1].to_i
    end
  end

  describe 'project title detection' do
    it 'uses the README title when a README exists' do
      File.write(File.join(temp_dir, 'README.md'), "# My Project\n\nMain doc")
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n\nA guide")

      expect(described_class.new(temp_dir).generate).to start_with("# My Project\n")
    end

    it 'uses the current directory name when no README exists' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n\nA guide")

      expect(described_class.new(temp_dir).generate).to start_with("# #{File.basename(Dir.pwd)}\n")
    end

    it 'finds the README case insensitively' do
      File.write(File.join(temp_dir, 'Readme.md'), "# Project Title\n\nMain doc")

      expect(described_class.new(temp_dir).generate).to start_with("# Project Title\n")
    end

    it 'uses the README front matter title' do
      File.write(File.join(temp_dir, 'README.md'), "---\ntitle: FM Project\n---\n\n# README Title\n\nMain doc")

      expect(described_class.new(temp_dir).generate).to start_with("# FM Project\n")
    end

    it 'prefers the configured title over the README front matter title' do
      File.write(File.join(temp_dir, 'README.md'), "---\ntitle: FM Project\n---\n\n# README Title\n\nMain doc")

      gen = described_class.new(temp_dir, title: 'Config Title')

      expect(gen.generate).to start_with("# Config Title\n")
    end
  end

  describe 'project description detection' do
    it 'uses the README description when the README has one' do
      File.write(File.join(temp_dir, 'README.md'), "# Project\n\nA great project")

      expect(described_class.new(temp_dir).generate).to include('> A great project')
    end

    it 'writes an empty description line when the README has no description' do
      File.write(File.join(temp_dir, 'README.md'), "# Project\n")

      expect(described_class.new(temp_dir).generate.lines).to include("> \n")
    end

    it 'writes no description line when no README exists' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n\nA guide")

      expect(described_class.new(temp_dir).generate).not_to include('>')
    end

    it 'uses the README front matter description' do
      File.write(File.join(temp_dir, 'README.md'), "---\ndescription: FM summary\n---\n\n# Project\n\nMain doc")

      expect(described_class.new(temp_dir).generate).to include('> FM summary')
    end

    it 'prefers the configured description over the README front matter description' do
      File.write(File.join(temp_dir, 'README.md'), "---\ndescription: FM summary\n---\n\n# Project\n\nMain doc")

      gen = described_class.new(temp_dir, description: 'Config summary')

      expect(gen.generate).to include('> Config summary')
      expect(gen.generate).not_to include('> FM summary')
    end
  end

  describe 'URL building' do
    it 'uses the relative path when no base_url is provided' do
      FileUtils.mkdir_p(File.join(temp_dir, 'sub'))
      File.write(File.join(temp_dir, 'sub', 'guide.md'), "# Guide\n\nA guide")

      expect(described_class.new(temp_dir).generate).to include('- [Guide](sub/guide.md)')
    end

    it 'percent-encodes spaces, parentheses and non-ASCII characters per segment' do
      FileUtils.mkdir_p(File.join(temp_dir, 'my docs'))
      File.write(File.join(temp_dir, 'my docs', 'zażółć (1).md'), "# Page\n\nText")

      expect(described_class.new(temp_dir).generate)
        .to include('- [Page](my%20docs/za%C5%BC%C3%B3%C5%82%C4%87%20%281%29.md)')
    end

    it 'leaves safe characters unchanged' do
      FileUtils.mkdir_p(File.join(temp_dir, 'guides', 'sub_dir'))
      File.write(File.join(temp_dir, 'guides', 'sub_dir', 'page-1.v2~x.md'), "# Page\n\nText")

      expect(described_class.new(temp_dir).generate).to include('- [Page](guides/sub_dir/page-1.v2~x.md)')
    end
  end

  describe 'llms.txt output' do
    it 'lists a page with its title, URL and description under Documentation' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n\nA guide")

      content = described_class.new(temp_dir).generate

      expect(content).to include('## Documentation')
      expect(content).to include('- [Guide](guide.md): A guide')
    end

    it 'writes no description for a page without one' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n")

      content = described_class.new(temp_dir).generate

      expect(content).to include("- [Guide](guide.md)\n")
      expect(content).not_to match(/\[Guide\].*:/)
    end

    it 'handles an empty documentation directory' do
      content = described_class.new(temp_dir).generate

      expect(content).to start_with("# #{File.basename(Dir.pwd)}\n")
      expect(content.lines.count).to be < 10
    end

    it 'formats metadata with parentheses and commas' do
      file_path = File.join(temp_dir, 'guide.md')
      File.write(file_path, "# Guide\n\nA guide")
      File.utime(Time.new(2025, 10, 13), Time.new(2025, 10, 13), file_path)

      gen = described_class.new(temp_dir, include_metadata: true, include_tokens: true, include_timestamps: true)

      expect(gen.generate).to match(/^- \[Guide\]\(guide\.md\): A guide \(tokens:\d+, updated:2025-10-13\)$/)
    end

    it 'formats metadata without a description using a colon' do
      file_path = File.join(temp_dir, 'api.md')
      File.write(file_path, "# API\n")
      File.utime(Time.new(2025, 10, 12), Time.new(2025, 10, 12), file_path)

      gen = described_class.new(temp_dir, include_metadata: true, include_tokens: true, include_timestamps: true)

      expect(gen.generate).to match(/^- \[API\]\(api\.md\): \(tokens:\d+, updated:2025-10-12\)$/)
    end

    it 'separates docs into Documentation, Examples and Optional sections in order' do
      pages = {
        'README.md' => 'README',
        'getting-started.md' => 'Getting Started',
        'guide.md' => 'User Guide',
        'tutorial.md' => 'Tutorial',
        'examples.md' => 'Examples',
        'advanced.md' => 'Advanced',
        'reference.md' => 'Reference'
      }
      pages.each { |name, title| File.write(File.join(temp_dir, name), "# #{title}\n\n#{title} text") }

      content = described_class.new(temp_dir).generate

      doc_index = content.index('## Documentation')
      examples_index = content.index('## Examples')
      optional_index = content.index('## Optional')

      expect(doc_index).to be < examples_index
      expect(examples_index).to be < optional_index

      doc_section = content[doc_index...examples_index]
      expect(doc_section).to include('- [README](README.md)')
      expect(doc_section).to include('- [Getting Started](getting-started.md)')
      expect(doc_section).to include('- [User Guide](guide.md)')

      examples_section = content[examples_index...optional_index]
      expect(examples_section).to include('- [Tutorial](tutorial.md)')
      expect(examples_section).to include('- [Examples](examples.md)')

      optional_section = content[optional_index..]
      expect(optional_section).to include('- [Advanced](advanced.md)')
      expect(optional_section).to include('- [Reference](reference.md)')
    end

    it 'skips empty sections when categorizing' do
      File.write(File.join(temp_dir, 'README.md'), "# README\n\nMain doc")
      File.write(File.join(temp_dir, 'advanced.md'), "# Advanced\n\nAdvanced topics")

      content = described_class.new(temp_dir).generate

      expect(content).to include('## Documentation')
      expect(content).not_to include('## Examples')
      expect(content).to include('## Optional')
    end
  end

  describe 'file discovery' do
    it 'finds markdown files recursively' do
      FileUtils.mkdir_p(File.join(temp_dir, 'subdir'))
      File.write(File.join(temp_dir, 'file1.md'), "# File 1\n\nContent")
      File.write(File.join(temp_dir, 'subdir', 'file2.md'), "# File 2\n\nContent")

      content = described_class.new(temp_dir).generate

      expect(content).to include('- [File 1](file1.md)')
      expect(content).to include('- [File 2](subdir/file2.md)')
    end

    it 'skips hidden files' do
      File.write(File.join(temp_dir, 'visible.md'), "# Visible\n\nContent")
      File.write(File.join(temp_dir, '.hidden.md'), "# Hidden\n\nContent")

      content = described_class.new(temp_dir).generate

      expect(content).to include('- [Visible](visible.md)')
      expect(content).not_to include('Hidden')
    end

    it 'skips bulk-transformed files' do
      File.write(File.join(temp_dir, 'README.md'), "# Readme\n")
      File.write(File.join(temp_dir, 'README.llm.md'), "# Readme\n")

      content = described_class.new(temp_dir).generate

      expect(content).to include('- [Readme](README.md)')
      expect(content).not_to include('.llm.md')
    end

    it 'skips bulk-transformed files with a custom suffix' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n")
      File.write(File.join(temp_dir, 'guide.ai.md'), "# Guide\n")

      content = described_class.new(temp_dir, suffix: '.ai').generate

      expect(content).to include('- [Guide](guide.md)')
      expect(content).not_to include('.ai.md')
    end

    it 'skips nothing with an empty suffix' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n")
      File.write(File.join(temp_dir, 'guide.llm.md'), "# Guide llm\n")

      content = described_class.new(temp_dir, suffix: '').generate

      expect(content).to include('- [Guide](guide.md)')
      expect(content).to include('- [Guide llm](guide.llm.md)')
    end

    it 'sorts files by priority' do
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n")
      File.write(File.join(temp_dir, 'README.md'), "# Readme\n")
      File.write(File.join(temp_dir, 'advanced.md'), "# Advanced\n")
      File.write(File.join(temp_dir, 'Api.md'), "# Api\n")

      content = described_class.new(temp_dir).generate

      readme_index = content.index('- [Readme](README.md)')
      api_index = content.index('- [Api](Api.md)')
      guide_index = content.index('- [Guide](guide.md)')
      advanced_index = content.index('- [Advanced](advanced.md)')

      expect(readme_index).to be < api_index
      expect(readme_index).to be < guide_index
      expect(api_index).to be < advanced_index
      expect(guide_index).to be < advanced_index
    end
  end

  describe 'token counting with transformations' do
    def token_count(generated)
      generated[/tokens:(\d+)/, 1].to_i
    end

    it 'counts tokens from the raw content when no transformations are enabled' do
      content = "# A\n\nSee [b](b.md) and [c](c.md) and [d](d.md).\n"
      File.write(File.join(temp_dir, 'test.md'), content)

      generated = described_class.new(
        temp_dir,
        base_url: 'https://example.com/docs',
        include_metadata: true,
        include_tokens: true
      ).generate

      expect(generated).to include("(tokens:#{LlmDocsBuilder::TokenEstimator.estimate(content)})")
    end

    it 'counts tokens from the transformed content when remove_comments is enabled' do
      content = "# Test\n\n<!-- This is a long comment that adds many tokens to the page -->\n\nContent"
      File.write(File.join(temp_dir, 'test.md'), content)

      without = described_class.new(temp_dir, include_metadata: true, include_tokens: true).generate
      with = described_class.new(
        temp_dir,
        include_metadata: true,
        include_tokens: true,
        remove_comments: true
      ).generate

      expect(token_count(with)).to be < token_count(without)
    end

    it 'counts tokens from the transformed content when remove_badges is enabled' do
      File.write(File.join(temp_dir, 'test.md'), "# Test\n\n[![CI](https://example.com/ci.svg)](https://example.com/ci)\n\nContent")

      without = described_class.new(temp_dir, include_metadata: true, include_tokens: true).generate
      with = described_class.new(
        temp_dir,
        include_metadata: true,
        include_tokens: true,
        remove_badges: true
      ).generate

      expect(token_count(with)).to be < token_count(without)
    end

    it 'counts tokens from the transformed content when remove_stopwords is enabled' do
      content = "# Test\n\nThis is a document about the new API for the users of the system\n\nContent"
      File.write(File.join(temp_dir, 'test.md'), content)

      without = described_class.new(temp_dir, include_metadata: true, include_tokens: true).generate
      with = described_class.new(
        temp_dir,
        include_metadata: true,
        include_tokens: true,
        remove_stopwords: true
      ).generate

      expect(token_count(with)).to be < token_count(without)
    end

    it 'counts tokens from the transformed content when normalize_whitespace is enabled' do
      content = "# Test\n\nContent with trailing spaces         \n\n\n\n\nMore content\n"
      File.write(File.join(temp_dir, 'test.md'), content)

      without = described_class.new(temp_dir, include_metadata: true, include_tokens: true).generate
      with = described_class.new(
        temp_dir,
        include_metadata: true,
        include_tokens: true,
        normalize_whitespace: true
      ).generate

      expect(token_count(with)).to be < token_count(without)
    end

    it 'counts tokens from the transformed content when remove_frontmatter is enabled' do
      content = "---\ntitle: Test Document\ntags:\n  - guide\n  - tutorial\n---\n\n# Test\n\nContent"
      File.write(File.join(temp_dir, 'test.md'), content)

      without = described_class.new(temp_dir, include_metadata: true, include_tokens: true).generate
      with = described_class.new(
        temp_dir,
        include_metadata: true,
        include_tokens: true,
        remove_frontmatter: true
      ).generate

      expect(token_count(with)).to be < token_count(without)
    end

    it 'counts tokens from the transformed content when remove_code_examples is enabled' do
      content = "# Test\n\n```ruby\ndef example\n  puts 'a long line of code'\nend\n```\n\nContent"
      File.write(File.join(temp_dir, 'test.md'), content)

      without = described_class.new(temp_dir, include_metadata: true, include_tokens: true).generate
      with = described_class.new(
        temp_dir,
        include_metadata: true,
        include_tokens: true,
        remove_code_examples: true
      ).generate

      expect(token_count(with)).to be < token_count(without)
    end

    it 'counts tokens from the transformed content when remove_images is enabled' do
      content = "# Test\n\n![A descriptive alt text for the architecture diagram](images/architecture.png)\n\nContent"
      File.write(File.join(temp_dir, 'test.md'), content)

      without = described_class.new(temp_dir, include_metadata: true, include_tokens: true).generate
      with = described_class.new(
        temp_dir,
        include_metadata: true,
        include_tokens: true,
        remove_images: true
      ).generate

      expect(token_count(with)).to be < token_count(without)
    end

    it 'counts tokens from the transformed content when simplify_links is enabled' do
      content = "# Test\n\n[click here to the installation guide](https://example.com/guide) to learn more.\n\nContent"
      File.write(File.join(temp_dir, 'test.md'), content)

      without = described_class.new(temp_dir, include_metadata: true, include_tokens: true).generate
      with = described_class.new(
        temp_dir,
        include_metadata: true,
        include_tokens: true,
        simplify_links: true
      ).generate

      expect(token_count(with)).to be < token_count(without)
    end

    it 'counts tokens from the transformed content when remove_blockquotes is enabled' do
      content = "# Test\n\n> This is a quoted line number one\n> This is a quoted line number two\n" \
                "> This is a quoted line number three\n> This is a quoted line number four\n" \
                "> This is a quoted line number five\n> This is a quoted line number six\n\nContent"
      File.write(File.join(temp_dir, 'test.md'), content)

      without = described_class.new(temp_dir, include_metadata: true, include_tokens: true).generate
      with = described_class.new(
        temp_dir,
        include_metadata: true,
        include_tokens: true,
        remove_blockquotes: true
      ).generate

      expect(token_count(with)).to be < token_count(without)
    end

    it 'counts tokens from the transformed content when remove_duplicates is enabled' do
      content = "# Test\n\nThis paragraph is repeated later in the document.\n\n" \
                "Unique middle content goes here.\n\nThis paragraph is repeated later in the document.\n\nContent"
      File.write(File.join(temp_dir, 'test.md'), content)

      without = described_class.new(temp_dir, include_metadata: true, include_tokens: true).generate
      with = described_class.new(
        temp_dir,
        include_metadata: true,
        include_tokens: true,
        remove_duplicates: true
      ).generate

      expect(token_count(with)).to be < token_count(without)
    end
  end

  describe 'excludes integration' do
    it 'filters out excluded files during generation' do
      File.write(File.join(temp_dir, 'README.md'), "# Project\n\nDescription")
      File.write(File.join(temp_dir, 'draft.md'), "# Draft\n\nDraft content")
      File.write(File.join(temp_dir, 'guide.md'), "# Guide\n\nGuide content")

      gen = described_class.new(temp_dir, excludes: ['**/draft.md'])
      content = gen.generate

      expect(content).to include('README')
      expect(content).to include('Guide')
      expect(content).not_to include('Draft')
    end

    it 'filters out files in excluded directories' do
      private_dir = File.join(temp_dir, 'private')
      FileUtils.mkdir_p(private_dir)
      File.write(File.join(temp_dir, 'README.md'), "# Project\n\nDescription")
      File.write(File.join(private_dir, 'secret.md'), "# Secret\n\nSecret content")

      gen = described_class.new(temp_dir, excludes: ['**/private/**'])
      content = gen.generate

      expect(content).to include('Project')
      expect(content).not_to include('Secret')
    end

    it 'filters out files nested below excluded directories' do
      FileUtils.mkdir_p(File.join(temp_dir, 'private', 'sub'))
      File.write(File.join(temp_dir, 'README.md'), "# Project\n\nDescription")
      File.write(File.join(temp_dir, 'private', 'a.md'), "# Secret\n\nSecret content")
      File.write(File.join(temp_dir, 'private', 'sub', 'b.md'), "# Nested\n\nNested content")

      gen = described_class.new(temp_dir, excludes: ['**/private/**'])
      content = gen.generate

      expect(content).to include('Project')
      expect(content).not_to include('Secret')
      expect(content).not_to include('Nested')
    end
  end

  describe 'hidden directory exclusion' do
    it 'excludes hidden directories by default' do
      lint_dir = File.join(temp_dir, '.lint')
      gh_dir = File.join(temp_dir, '.gh')
      FileUtils.mkdir_p([lint_dir, gh_dir])

      File.write(File.join(temp_dir, 'README.md'), "# Project\n\nDescription")
      File.write(File.join(lint_dir, 'draft.md'), "# Draft\n\nDraft content")
      File.write(File.join(gh_dir, 'workflow.md'), "# Workflow\n\nWorkflow content")

      gen = described_class.new(temp_dir)
      content = gen.generate

      expect(content).to include('Project')
      expect(content).not_to include('Draft')
      expect(content).not_to include('Workflow')
    end

    it 'includes hidden directories when include_hidden is true' do
      lint_dir = File.join(temp_dir, '.lint')
      FileUtils.mkdir_p(lint_dir)

      File.write(File.join(temp_dir, 'README.md'), "# Project\n\nDescription")
      File.write(File.join(lint_dir, 'draft.md'), "# Draft\n\nDraft content")

      gen = described_class.new(temp_dir, include_hidden: true)
      content = gen.generate

      expect(content).to include('Project')
      expect(content).to include('Draft')
    end

    it 'excludes nested hidden directories' do
      docs_dir = File.join(temp_dir, 'docs')
      lint_dir = File.join(docs_dir, '.lint')
      FileUtils.mkdir_p(lint_dir)

      File.write(File.join(temp_dir, 'README.md'), "# Project\n\nDescription")
      File.write(File.join(docs_dir, 'guide.md'), "# Guide\n\nGuide content")
      File.write(File.join(lint_dir, 'draft.md'), "# Draft\n\nDraft content")

      gen = described_class.new(temp_dir)
      content = gen.generate

      expect(content).to include('Project')
      expect(content).to include('Guide')
      expect(content).not_to include('Draft')
    end

    it 'still excludes hidden files even in non-hidden directories' do
      File.write(File.join(temp_dir, 'README.md'), "# Project\n\nDescription")
      File.write(File.join(temp_dir, '.hidden.md'), "# Hidden\n\nHidden content")

      gen = described_class.new(temp_dir)
      content = gen.generate

      expect(content).to include('Project')
      expect(content).not_to include('Hidden')
    end

    it 'excludes common hidden directories like .git, .github, .lint' do
      ['.git', '.github', '.lint', '.vscode'].each do |dir_name|
        dir_path = File.join(temp_dir, dir_name)
        FileUtils.mkdir_p(dir_path)
        File.write(File.join(dir_path, 'file.md'), "# #{dir_name}\n\nContent")
      end

      File.write(File.join(temp_dir, 'README.md'), "# Project\n\nDescription")

      gen = described_class.new(temp_dir)
      content = gen.generate

      expect(content).to include('Project')
      expect(content).not_to include('.git')
      expect(content).not_to include('.github')
      expect(content).not_to include('.lint')
      expect(content).not_to include('.vscode')
    end
  end
end
