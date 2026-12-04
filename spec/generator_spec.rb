# frozen_string_literal: true

require 'llm_docs_builder/generator'
require 'tempfile'
require 'fileutils'

RSpec.describe LlmDocsBuilder::Generator do
  let(:temp_dir) { Dir.mktmpdir }
  let(:generator) { described_class.new(temp_dir) }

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

  describe 'private methods' do

    describe '#extract_title' do
      it 'extracts title from H1 header' do
        content = "# My Title\n\nSome content"
        file_path = File.join(temp_dir, 'file.md')

        title = generator.send(:extract_title, content, file_path)
        expect(title).to eq('My Title')
      end

      it 'strips whitespace from extracted title' do
        content = "#   Title With Spaces   \n\nContent"
        file_path = File.join(temp_dir, 'file.md')

        title = generator.send(:extract_title, content, file_path)
        expect(title).to eq('Title With Spaces')
      end

      it 'generates title from filename when no H1 header' do
        content = "Some content without a header\n"
        file_path = File.join(temp_dir, 'my-awesome_file.md')

        title = generator.send(:extract_title, content, file_path)
        expect(title).to eq('My Awesome File')
      end
    end

    describe '#extract_description' do
      it 'extracts first paragraph after title' do
        content = "# Title\n\nThis is the description.\nIt continues here.\n\nSecond paragraph"

        description = generator.send(:extract_description, content)
        expect(description).to include('This is the description')
        expect(description).to include('It continues here')
      end

      it 'skips empty lines before description' do
        content = "# Title\n\n\n\nDescription here"

        description = generator.send(:extract_description, content)
        expect(description).to eq('Description here')
      end

      it 'truncates description to 200 characters' do
        long_text = 'a' * 300
        content = "# Title\n\n#{long_text}"

        description = generator.send(:extract_description, content)
        expect(description.length).to eq(200)
      end

      it 'joins a multi-line paragraph into a single line' do
        content = "# Title\n\n1. up: [up](../intro.md)\n2. self: [self](#self)\n"

        description = generator.send(:extract_description, content)
        expect(description).to eq('1. up: [up](../intro.md) 2. self: [self](#self)')
      end

      it 'does not cut a link at the 200 character limit' do
        content = "# Title\n\n#{'a' * 180} [anchor](https://example.com/guide.md#anchor) tail"

        description = generator.send(:extract_description, content)
        expect(description).to eq('a' * 180)
      end

      it 'does not cut an image at the 200 character limit' do
        content = "# Title\n\n#{'a' * 180} ![logo](https://example.com/logo.png) tail"

        description = generator.send(:extract_description, content)
        expect(description).to eq('a' * 180)
      end

      it 'keeps a link that ends within the 200 character limit' do
        link = '[guide](https://example.com/guide.md)'
        content = "# Title\n\n#{'a' * (199 - link.length)} #{link} #{'b' * 50}"

        description = generator.send(:extract_description, content)
        expect(description).to eq("#{'a' * (199 - link.length)} #{link}")
      end

      it 'does not cut a linked image at the 200 character limit' do
        badge = '[![Gem Version](https://badge.fury.io/rb/x.svg)](https://rubygems.org/gems/x)'
        content = "# Title\n\n#{'a' * 150} #{badge} tail"

        description = generator.send(:extract_description, content)
        expect(description).to eq('a' * 150)
      end

      it 'does not cut a link with nested brackets at the 200 character limit' do
        content = "# Title\n\n#{'a' * 170} [see [docs]](https://example.com/docs/page.md) tail"

        description = generator.send(:extract_description, content)
        expect(description).to eq('a' * 170)
      end

      it 'does not cut a link whose URL contains parentheses' do
        link = '[Foo](https://en.wikipedia.org/wiki/Foo_(bar))'
        content = "# Title\n\n#{'a' * (200 - link.length)} #{link} tail"

        description = generator.send(:extract_description, content)
        expect(description).to eq('a' * (200 - link.length))
      end

      it 'does not cut a reference link at the 200 character limit' do
        content = "# Title\n\n#{'a' * 190} [anchor text][ref-label] tail"

        description = generator.send(:extract_description, content)
        expect(description).to eq('a' * 190)
      end

      it 'does not treat an unclosed bracket as a link' do
        content = "# Title\n\nRanges use half-open notation [start, end) everywhere. #{'a' * 250}"

        description = generator.send(:extract_description, content)
        expect(description).to eq("Ranges use half-open notation [start, end) everywhere. #{'a' * 250}".slice(0, 200))
      end

      it 'does not treat a link with an unclosed URL as reaching the 200 character limit' do
        content = "# Title\n\nSee [docs](http://x.com for more. #{'a' * 250}"

        description = generator.send(:extract_description, content)
        expect(description).to eq("See [docs](http://x.com for more. #{'a' * 250}".slice(0, 200))
      end

      it 'returns empty string when no description' do
        content = "# Title\n\n"

        description = generator.send(:extract_description, content)
        expect(description).to eq('')
      end
    end

    describe '#detect_project_title' do
      it 'returns README title when README exists' do
        docs = [
          { path: 'README.md', title: 'My Project' },
          { path: 'guide.md', title: 'Guide' }
        ]

        title = generator.send(:detect_project_title, docs)
        expect(title).to eq('My Project')
      end

      it 'returns directory name when no README' do
        docs = [{ path: 'guide.md', title: 'Guide' }]

        title = generator.send(:detect_project_title, docs)
        expect(title).to be_a(String)
        expect(title).not_to be_empty
      end

      it 'finds README with case insensitive match' do
        docs = [
          { path: 'readme.md', title: 'Project Title' },
          { path: 'guide.md', title: 'Guide' }
        ]

        title = generator.send(:detect_project_title, docs)
        expect(title).to eq('Project Title')
      end
    end

    describe '#detect_project_description' do
      it 'returns description when readme has one' do
        docs = [{ path: 'readme.md', description: 'A great project' }]
        description = generator.send(:detect_project_description, docs)
        expect(description).to eq('A great project')
      end

      it 'returns nil when readme has no description' do
        docs = [{ path: 'readme.md', description: nil }]
        description = generator.send(:detect_project_description, docs)
        expect(description).to be_nil
      end

      it 'returns empty string when readme has empty description' do
        docs = [{ path: 'readme.md', description: '' }]
        description = generator.send(:detect_project_description, docs)
        expect(description).to eq('')
      end

      it 'returns nil when no readme found' do
        docs = [{ path: 'guide.md', description: 'A guide' }]
        description = generator.send(:detect_project_description, docs)
        expect(description).to be_nil
      end
    end

    describe '#build_url' do
      it 'returns path when base_url not provided' do
        generator_without_url = described_class.new(temp_dir)
        url = generator_without_url.send(:build_url, 'docs/guide.md')
        expect(url).to eq('docs/guide.md')
      end

      it 'joins base_url with path when provided' do
        generator_with_url = described_class.new(temp_dir, base_url: 'https://example.com')
        url = generator_with_url.send(:build_url, 'docs/guide.md')
        expect(url).to eq('https://example.com/docs/guide.md')
      end

      it 'percent-encodes spaces, parentheses and non-ASCII characters per segment' do
        url = generator.send(:build_url, 'my docs/zażółć (1).md')
        expect(url).to eq('my%20docs/za%C5%BC%C3%B3%C5%82%C4%87%20%281%29.md')
      end

      it 'leaves safe characters unchanged' do
        url = generator.send(:build_url, 'guides/sub_dir/page-1.v2~x.md')
        expect(url).to eq('guides/sub_dir/page-1.v2~x.md')
      end
    end

    describe '#build_llms_txt' do
      it 'builds content with title and documentation section' do
        docs = [
          { path: 'guide.md', title: 'Guide', description: 'A guide', priority: 3 }
        ]

        content = generator.send(:build_llms_txt, docs)

        expect(content).to include('## Documentation')
        expect(content).to include('[Guide](guide.md)')
        expect(content).to include('A guide')
      end

      it 'includes description when provided' do
        gen = described_class.new(temp_dir, description: 'Project description')
        docs = []

        content = gen.send(:build_llms_txt, docs)

        expect(content).to include('> Project description')
      end

      it 'omits description line when not provided' do
        docs = []

        content = generator.send(:build_llms_txt, docs)

        expect(content).not_to include('>')
      end

      it 'handles docs without descriptions' do
        docs = [
          { path: 'guide.md', title: 'Guide', description: '', priority: 3 }
        ]

        content = generator.send(:build_llms_txt, docs)

        expect(content).to include('[Guide](guide.md)')
        expect(content).not_to match(/\[Guide\].*:/)
      end

      it 'handles empty docs array' do
        docs = []

        content = generator.send(:build_llms_txt, docs)

        expect(content).to include('# llm-docs-builder')
        expect(content.lines.count).to be < 10
      end

      it 'formats metadata with parentheses and commas' do
        docs = [
          { path: 'guide.md', title: 'Guide', description: 'A guide', priority: 3,
            tokens: 450, updated: '2025-10-13' }
        ]

        gen = described_class.new(temp_dir, include_metadata: true, include_tokens: true, include_timestamps: true)
        content = gen.send(:build_llms_txt, docs)

        expect(content).to include('- [Guide](guide.md): A guide (tokens:450, updated:2025-10-13)')
      end

      it 'formats metadata without description using colon' do
        docs = [
          { path: 'api.md', title: 'API', description: '', priority: 5,
            tokens: 1200, updated: '2025-10-12' }
        ]

        gen = described_class.new(temp_dir, include_metadata: true, include_tokens: true, include_timestamps: true)
        content = gen.send(:build_llms_txt, docs)

        expect(content).to include('- [API](api.md): (tokens:1200, updated:2025-10-12)')
      end

      it 'separates docs into Documentation, Examples, and Optional sections' do
        docs = [
          { path: 'README.md', title: 'README', description: 'Main doc', priority: 1 },
          { path: 'getting-started.md', title: 'Getting Started', description: 'Get started', priority: 2 },
          { path: 'guide.md', title: 'User Guide', description: 'Guide', priority: 3 },
          { path: 'tutorial.md', title: 'Tutorial', description: 'Tutorial', priority: 4 },
          { path: 'examples.md', title: 'Examples', description: 'Examples', priority: 5 },
          { path: 'advanced.md', title: 'Advanced', description: 'Advanced topics', priority: 6 },
          { path: 'reference.md', title: 'Reference', description: 'API reference', priority: 7 }
        ]

        content = generator.send(:build_llms_txt, docs)

        expect(content).to include('## Documentation')
        expect(content).to include('## Examples')
        expect(content).to include('## Optional')

        # Check order: Documentation section appears first
        doc_index = content.index('## Documentation')
        examples_index = content.index('## Examples')
        optional_index = content.index('## Optional')

        expect(doc_index).to be < examples_index
        expect(examples_index).to be < optional_index

        # Verify correct categorization
        doc_section = content[doc_index...examples_index]
        expect(doc_section).to include('README')
        expect(doc_section).to include('Getting Started')
        expect(doc_section).to include('User Guide')

        examples_section = content[examples_index...optional_index]
        expect(examples_section).to include('Tutorial')
        expect(examples_section).to include('Examples')

        optional_section = content[optional_index..]
        expect(optional_section).to include('Advanced')
        expect(optional_section).to include('Reference')
      end

      it 'skips empty sections when categorizing' do
        docs = [
          { path: 'README.md', title: 'README', description: 'Main doc', priority: 1 },
          { path: 'advanced.md', title: 'Advanced', description: 'Advanced topics', priority: 6 }
        ]

        content = generator.send(:build_llms_txt, docs)

        expect(content).to include('## Documentation')
        expect(content).not_to include('## Examples')
        expect(content).to include('## Optional')
      end

      it 'includes body content between description and sections' do
        docs = [
          { path: 'guide.md', title: 'Guide', description: 'A guide', priority: 3 }
        ]

        gen = described_class.new(temp_dir, body: 'This is additional context for LLMs.')
        content = gen.send(:build_llms_txt, docs)

        expect(content).to include('This is additional context for LLMs.')

        # Verify order: body comes after description but before sections
        desc_index = content.index('>')
        body_index = content.index('This is additional context')
        section_index = content.index('## Documentation')

        expect(desc_index).to be < body_index if desc_index
        expect(body_index).to be < section_index
      end

      it 'omits body content when not provided' do
        docs = [
          { path: 'guide.md', title: 'Guide', description: 'A guide', priority: 3 }
        ]

        content = generator.send(:build_llms_txt, docs)

        # Should not contain the word 'additional' or 'context' from body
        expect(content).not_to include('additional')
        expect(content).not_to include('context for LLMs')
      end
    end

    describe '#find_markdown_files_in_directory' do
      it 'finds markdown files recursively' do
        subdir = File.join(temp_dir, 'subdir')
        FileUtils.mkdir_p(subdir)
        File.write(File.join(temp_dir, 'file1.md'), "# File 1\n\nContent")
        File.write(File.join(subdir, 'file2.md'), "# File 2\n\nContent")

        files = generator.send(:find_markdown_files_in_directory)

        expect(files.length).to eq(2)
        expect(files.map { |f| f[:title] }).to include('File 1', 'File 2')
      end

      it 'skips hidden files' do
        File.write(File.join(temp_dir, 'visible.md'), "# Visible\n\nContent")
        File.write(File.join(temp_dir, '.hidden.md'), "# Hidden\n\nContent")

        files = generator.send(:find_markdown_files_in_directory)

        expect(files.length).to eq(1)
        expect(files.first[:title]).to eq('Visible')
      end

      it 'skips bulk-transformed files' do
        File.write(File.join(temp_dir, 'README.md'), "# Readme\n")
        File.write(File.join(temp_dir, 'README.llm.md'), "# Readme\n")

        files = generator.send(:find_markdown_files_in_directory)

        expect(files.map { |f| f[:path] }).to eq(['README.md'])
      end

      it 'skips bulk-transformed files with a custom suffix' do
        File.write(File.join(temp_dir, 'guide.md'), "# Guide\n")
        File.write(File.join(temp_dir, 'guide.ai.md'), "# Guide\n")
        gen = described_class.new(temp_dir, suffix: '.ai')

        files = gen.send(:find_markdown_files_in_directory)

        expect(files.map { |f| f[:path] }).to eq(['guide.md'])
      end

      it 'skips nothing with an empty suffix' do
        File.write(File.join(temp_dir, 'guide.md'), "# Guide\n")
        File.write(File.join(temp_dir, 'guide.llm.md'), "# Guide\n")
        gen = described_class.new(temp_dir, suffix: '')

        files = gen.send(:find_markdown_files_in_directory)

        expect(files.map { |f| f[:path] }).to contain_exactly('guide.md', 'guide.llm.md')
      end

      it 'sorts files by priority' do
        File.write(File.join(temp_dir, 'guide.md'), "# Guide\n")
        File.write(File.join(temp_dir, 'README.md'), "# Readme\n")
        File.write(File.join(temp_dir, 'advanced.md'), "# Advanced\n")
        File.write(File.join(temp_dir, 'other.md'), "# Other\n")

        files = generator.send(:find_markdown_files_in_directory)

        expect(files.first[:path]).to eq('README.md')
        expect(files.last[:path]).to eq('advanced.md')
      end
    end

    describe '#analyze_file' do
      it 'extracts metadata from file' do
        file_path = File.join(temp_dir, 'test.md')
        File.write(file_path, "# Test Title\n\nTest description")

        metadata = generator.send(:analyze_file, file_path)

        expect(metadata[:path]).to eq('test.md')
        expect(metadata[:title]).to eq('Test Title')
        expect(metadata[:description]).to include('Test description')
        expect(metadata[:priority]).to eq(3)
      end

      it 'handles single file with correct relative path' do
        file_path = File.join(temp_dir, 'single.md')
        File.write(file_path, "# Single\n\nContent")
        gen = described_class.new(file_path)

        metadata = gen.send(:analyze_file, file_path)

        expect(metadata[:path]).to eq('single.md')
      end
    end

    describe '#has_transformations?' do
      it 'returns false when no transformation options are set' do
        gen = described_class.new(temp_dir)
        expect(gen.send(:has_transformations?)).to be false
      end

      it 'returns true when remove_comments is enabled' do
        gen = described_class.new(temp_dir, remove_comments: true)
        expect(gen.send(:has_transformations?)).to be true
      end

      it 'returns true when remove_badges is enabled' do
        gen = described_class.new(temp_dir, remove_badges: true)
        expect(gen.send(:has_transformations?)).to be true
      end

      it 'returns true when any transformation option is enabled' do
        gen = described_class.new(temp_dir, remove_stopwords: true)
        expect(gen.send(:has_transformations?)).to be true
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

    describe 'token counting with transformations' do
      it 'uses raw content for token count when no transformations are enabled' do
        file_path = File.join(temp_dir, 'test.md')
        File.write(file_path, "# Test\n\n<!-- Comment -->\n\nContent")

        gen = described_class.new(temp_dir, include_metadata: true, include_tokens: true)
        metadata = gen.send(:analyze_file, file_path)

        # Raw content should include the comment
        expect(metadata[:tokens]).to be > 5
      end

      it 'uses transformed content for token count when transformations are enabled' do
        file_path = File.join(temp_dir, 'test.md')
        File.write(file_path, "# Test\n\n<!-- This is a long comment that adds many tokens -->\n\nContent")

        gen_without = described_class.new(temp_dir, include_metadata: true, include_tokens: true)
        metadata_without = gen_without.send(:analyze_file, file_path)

        gen_with = described_class.new(temp_dir,
                                        include_metadata: true,
                                        include_tokens: true,
                                        remove_comments: true)
        metadata_with = gen_with.send(:analyze_file, file_path)

        # Token count should be lower when comments are removed
        expect(metadata_with[:tokens]).to be < metadata_without[:tokens]
      end
    end
  end
end
