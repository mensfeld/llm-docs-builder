# frozen_string_literal: true

RSpec.describe 'generate command' do
  let(:cli_path) { File.expand_path('../../bin/llm-docs-builder', __dir__) }
  let(:temp_dir) { Dir.mktmpdir }

  after do
    FileUtils.rm_rf(temp_dir)
  end

  def run_cli(*args)
    cmd = "bundle exec #{cli_path} #{args.join(' ')}"
    stdout, stderr, status = Open3.capture3(cmd)
    [stdout, stderr, status]
  end

  def run_cli_in(dir, *args, env: {})
    cmd = "bundle exec #{cli_path} #{args.join(' ')}"
    env = { 'BUNDLE_GEMFILE' => File.expand_path('../../Gemfile', __dir__) }.merge(env)
    stdout, stderr, status = Open3.capture3(env, cmd, chdir: dir)
    [stdout, stderr, status]
  end

  it 'generates llms.txt from documentation directory' do
    # Create sample documentation
    File.write(File.join(temp_dir, 'README.md'), <<~MD)
      # Test Project

      This is a test project for CLI integration testing.

      ## Features
      - Easy to use
      - Well tested
    MD

    File.write(File.join(temp_dir, 'api.md'), <<~MD)
      # API Reference

      Complete API documentation.
    MD

    # Create config file
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{temp_dir}
      output: #{output_file}
      title: Test Project
      description: This is a test project for CLI integration testing.
    YAML

    # Run generate command
    stdout, _stderr, status = run_cli('generate', '--config', config_file)

    # Verify success
    expect(status.success?).to be true
    expect(stdout).to include("Successfully generated #{output_file}")
    expect(File.exist?(output_file)).to be true

    # Verify content
    content = File.read(output_file)
    expect(content).to include('# Test Project')
    expect(content).to include('## Documentation')
    expect(content).to include('README')
    expect(content).to include('API Reference')
  end

  it 'generates with base URL for absolute links' do
    # Create documentation
    File.write(File.join(temp_dir, 'README.md'), "# Project\n\nDocumentation here")
    File.write(File.join(temp_dir, 'guide.md'), "# Guide\n\nGuide content")

    # Create config with base URL
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{temp_dir}
      base_url: https://example.com
      output: #{output_file}
    YAML

    # Run generate command
    _, _stderr, status = run_cli('generate', '--config', config_file)

    # Verify URLs are absolute
    expect(status.success?).to be true
    content = File.read(output_file)
    expect(content).to include('https://example.com/README.md')
    expect(content).to include('https://example.com/guide.md')
  end

  it 'percent-encodes file paths in llms.txt links' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'my docs'))
    File.write(File.join(docs_dir, 'my docs', 'a b.md'), "# AB\n\nSpaced name")
    File.write(File.join(docs_dir, 'zażółć #1 100%.md'), "# Special\n\nSpecial name")

    encoded_paths = [
      'my%20docs/a%20b.md',
      'za%C5%BC%C3%B3%C5%82%C4%87%20%231%20100%25.md'
    ]

    [nil, 'https://myproject.io/docs/'].each do |base_url|
      config_file = File.join(temp_dir, 'config.yml')
      output_file = File.join(temp_dir, 'llms.txt')

      File.write(config_file, <<~YAML)
        docs: #{docs_dir}
        output: #{output_file}
        #{"base_url: #{base_url}" if base_url}
      YAML

      _, _stderr, status = run_cli('generate', '--config', config_file)

      expect(status.success?).to be true
      content = File.read(output_file)
      encoded_paths.each do |path|
        expect(content).to include("](#{base_url}#{path})")
      end
      expect(content).not_to include('my docs/')
    end
  end

  it 'fails when docs path does not exist' do
    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: /nonexistent/path
      output: #{File.join(temp_dir, 'llms.txt')}
    YAML

    stdout, stderr, status = run_cli('generate', '--config', config_file)

    expect(status.success?).to be false
    expect(status.exitstatus).to eq(1)
    expect(stderr).to include('Documentation path not found')
    expect(stdout).to be_empty
  end

  it 'excludes files based on config excludes patterns' do
    # Create documentation with files to be excluded
    File.write(File.join(temp_dir, 'README.md'), "# Project\n\nMain documentation")
    File.write(File.join(temp_dir, 'guide.md'), "# Guide\n\nUser guide")
    File.write(File.join(temp_dir, 'draft.md'), "# Draft\n\nDraft content")
    File.write(File.join(temp_dir, 'internal.md'), "# Internal\n\nInternal notes")

    # Create config with excludes
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{temp_dir}
      output: #{output_file}
      excludes:
        - draft.md
        - internal.md
    YAML

    # Run generate command
    _, _stderr, status = run_cli('generate', '--config', config_file)

    # Verify success
    expect(status.success?).to be true

    # Verify content excludes the specified files
    content = File.read(output_file)
    expect(content).to include('Project')
    expect(content).to include('Guide')
    expect(content).not_to include('Draft')
    expect(content).not_to include('Internal')
  end

  it 'excludes files in directories matching glob patterns' do
    # Create directory structure
    private_dir = File.join(temp_dir, 'private')
    FileUtils.mkdir_p(private_dir)

    File.write(File.join(temp_dir, 'README.md'), "# Project\n\nDocumentation")
    File.write(File.join(private_dir, 'secret.md'), "# Secret\n\nSecret content")
    File.write(File.join(private_dir, 'internal.md'), "# Internal\n\nInternal docs")

    # Create config excluding private directory
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{temp_dir}
      output: #{output_file}
      excludes:
        - "**/private/**"
    YAML

    # Run generate command
    _, _stderr, status = run_cli('generate', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(output_file)
    expect(content).to include('Project')
    expect(content).not_to include('Secret')
    expect(content).not_to include('Internal')
  end

  it 'excludes files matching wildcard patterns' do
    File.write(File.join(temp_dir, 'README.md'), "# Project\n\nDocumentation")
    File.write(File.join(temp_dir, 'draft-proposal.md'), "# Draft Proposal\n\nDraft")
    File.write(File.join(temp_dir, 'draft-notes.md'), "# Draft Notes\n\nNotes")
    File.write(File.join(temp_dir, 'final.md'), "# Final\n\nFinal version")

    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{temp_dir}
      output: #{output_file}
      excludes:
        - "draft-*.md"
    YAML

    _, _stderr, status = run_cli('generate', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(output_file)
    expect(content).to include('Project')
    expect(content).to include('Final')
    expect(content).not_to include('Draft Proposal')
    expect(content).not_to include('Draft Notes')
  end

  it 'excludes hidden directories by default' do
    # Create hidden directories
    lint_dir = File.join(temp_dir, '.lint')
    gh_dir = File.join(temp_dir, '.gh')
    FileUtils.mkdir_p([lint_dir, gh_dir])

    File.write(File.join(temp_dir, 'README.md'), "# Project\n\nMain documentation")
    File.write(File.join(temp_dir, 'guide.md'), "# Guide\n\nUser guide")
    File.write(File.join(lint_dir, 'draft.md'), "# Draft\n\nDraft content")
    File.write(File.join(gh_dir, 'workflow.md'), "# Workflow\n\nWorkflow")

    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{temp_dir}
      output: #{output_file}
    YAML

    _, _stderr, status = run_cli('generate', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(output_file)
    expect(content).to include('Project')
    expect(content).to include('Guide')
    expect(content).not_to include('Draft')
    expect(content).not_to include('Workflow')
  end

  it 'includes hidden directories when include_hidden is true' do
    lint_dir = File.join(temp_dir, '.lint')
    FileUtils.mkdir_p(lint_dir)

    File.write(File.join(temp_dir, 'README.md'), "# Project\n\nMain documentation")
    File.write(File.join(lint_dir, 'draft.md'), "# Draft\n\nDraft content")

    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{temp_dir}
      output: #{output_file}
      include_hidden: true
    YAML

    _, _stderr, status = run_cli('generate', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(output_file)
    expect(content).to include('Project')
    expect(content).to include('Draft')
  end

  it 'excludes common hidden directories like .git, .github, .lint, .vscode' do
    # Create common hidden directories
    ['.git', '.github', '.lint', '.vscode'].each do |dir_name|
      dir_path = File.join(temp_dir, dir_name)
      FileUtils.mkdir_p(dir_path)
      File.write(File.join(dir_path, 'file.md'), "# #{dir_name} File\n\nContent")
    end

    File.write(File.join(temp_dir, 'README.md'), "# Project\n\nMain documentation")

    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{temp_dir}
      output: #{output_file}
    YAML

    _, _stderr, status = run_cli('generate', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(output_file)
    expect(content).to include('Project')
    expect(content).not_to include('.git File')
    expect(content).not_to include('.github File')
    expect(content).not_to include('.lint File')
    expect(content).not_to include('.vscode File')
  end

  it 'calculates token count from transformed content when transformations are enabled' do
    # Create single file with lots of comments that will be removed
    test_file = File.join(temp_dir, 'test.md')
    File.write(test_file, <<~MD)
      # Test Document

      <!-- This is a very long comment that adds many tokens but should be removed during transformation process -->
      <!-- Another long comment here that also adds to the token count unnecessarily and makes the file bigger -->
      <!-- Yet another comment to ensure significant difference in token count after transformation happens -->
      <!-- One more comment just to be absolutely sure we have enough tokens to see a meaningful difference here -->

      This is the actual content that matters for the documentation.

      <!-- More comments in the middle of the content to add even more tokens -->
      <!-- These should all be removed when transformations are enabled in the configuration -->

      Additional content paragraph here.
    MD

    # Generate without transformations
    config_no_transform = File.join(temp_dir, 'config_no_transform.yml')
    output_no_transform = File.join(temp_dir, 'llms_no_transform.txt')

    File.write(config_no_transform, <<~YAML)
      docs: #{test_file}
      output: #{output_no_transform}
      include_metadata: true
      include_tokens: true
      remove_comments: false
      normalize_whitespace: false
      remove_badges: false
      remove_frontmatter: false
    YAML

    run_cli('generate', '--config', config_no_transform)
    content_no_transform = File.read(output_no_transform)

    # Extract token count (format is "tokens:XX")
    tokens_no_transform = content_no_transform.match(/tokens:(\d+)/)[1].to_i

    # Generate with transformations
    config_with_transform = File.join(temp_dir, 'config_with_transform.yml')
    output_with_transform = File.join(temp_dir, 'llms_with_transform.txt')

    File.write(config_with_transform, <<~YAML)
      docs: #{test_file}
      output: #{output_with_transform}
      include_metadata: true
      include_tokens: true
      remove_comments: true
    YAML

    run_cli('generate', '--config', config_with_transform)
    content_with_transform = File.read(output_with_transform)

    tokens_with_transform = content_with_transform.match(/tokens:(\d+)/)[1].to_i

    # Token count should be significantly lower after removing comments
    expect(tokens_with_transform).to be < tokens_no_transform
    expect(tokens_no_transform - tokens_with_transform).to be >= 20
  end

  it 'formats metadata according to llms.txt spec with parentheses and commas' do
    test_file = File.join(temp_dir, 'test.md')
    File.write(test_file, <<~MD)
      # Test Document

      This is test documentation content.
    MD

    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{test_file}
      output: #{output_file}
      include_metadata: true
      include_tokens: true
      include_timestamps: true
      include_priority: true
    YAML

    run_cli('generate', '--config', config_file)
    content = File.read(output_file)

    # Verify spec-compliant format: - [title](url): description (metadata)
    # Should match: (tokens:XX, updated:YYYY-MM-DD, priority:high)
    expect(content).to match(
      /\[Test Document\]\([^)]+\):\s+[^(]+\(tokens:\d+, updated:\d{4}-\d{2}-\d{2}, priority:\w+\)/
    )

    # Verify metadata is in parentheses with comma separators
    expect(content).to include('tokens:')
    expect(content).to include('updated:')
    expect(content).to include('priority:')
    expect(content).to match(/\([^)]*tokens:\d+[^)]*\)/) # tokens in parentheses
  end

  it 'organizes documents into multiple sections based on priority' do
    # Create files with different priorities
    File.write(File.join(temp_dir, 'README.md'), "# README\n\nMain doc")
    File.write(File.join(temp_dir, 'getting-started.md'), "# Getting Started\n\nQuick start")
    File.write(File.join(temp_dir, 'tutorial.md'), "# Tutorial\n\nStep by step")
    File.write(File.join(temp_dir, 'reference.md'), "# Reference\n\nReference docs")

    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{temp_dir}
      output: #{output_file}
      excludes:
        - config.yml
        - "*.txt"
    YAML

    run_cli('generate', '--config', config_file)
    content = File.read(output_file)

    # Verify multiple sections exist
    expect(content).to include('## Documentation')
    expect(content).to include('## Examples')
    expect(content).to include('## Optional')

    # Verify correct categorization
    # Priority 1-2 (README, getting-started) should be in Documentation
    doc_section_start = content.index('## Documentation')
    examples_section_start = content.index('## Examples')
    optional_section_start = content.index('## Optional')

    expect(doc_section_start).to be < examples_section_start
    expect(examples_section_start).to be < optional_section_start

    doc_section = content[doc_section_start...examples_section_start]
    examples_section = content[examples_section_start...optional_section_start]
    optional_section = content[optional_section_start..]

    expect(doc_section).to include('README')
    expect(doc_section).to include('Getting Started')
    expect(examples_section).to include('Tutorial')
    expect(optional_section).to include('Reference')
  end

  it 'puts ordinary pages and API docs in Documentation and only reference and advanced pages in Optional' do
    File.write(File.join(temp_dir, 'README.md'), "# README\n\nMain doc")
    File.write(File.join(temp_dir, 'configuration.md'), "# Configuration\n\nSettings")
    File.write(File.join(temp_dir, 'api.md'), "# API\n\nPublic API")
    File.write(File.join(temp_dir, 'examples.md'), "# Code Examples\n\nExample code")
    File.write(File.join(temp_dir, 'advanced.md'), "# Advanced Topics\n\nDeep dive")
    File.write(File.join(temp_dir, 'reference.md'), "# Reference\n\nReference docs")

    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{temp_dir}
      output: #{output_file}
      include_metadata: true
      include_priority: true
      excludes:
        - config.yml
        - "*.txt"
    YAML

    run_cli('generate', '--config', config_file)
    content = File.read(output_file)

    sections = content.split(/^## /).drop(1).to_h do |section|
      name, *lines = section.lines.map(&:chomp).reject(&:empty?)
      [name, lines.sort]
    end

    expect(sections).to eq(
      'Documentation' => [
        '- [API](api.md): Public API (priority:medium)',
        '- [Configuration](configuration.md): Settings (priority:medium)',
        '- [README](README.md): Main doc (priority:high)'
      ],
      'Examples' => [
        '- [Code Examples](examples.md): Example code (priority:medium)'
      ],
      'Optional' => [
        '- [Advanced Topics](advanced.md): Deep dive (priority:low)',
        '- [Reference](reference.md): Reference docs (priority:low)'
      ]
    )
  end

  it 'includes body content when specified in config' do
    File.write(File.join(temp_dir, 'README.md'), "# Project\n\nMain doc")

    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{temp_dir}
      output: #{output_file}
      title: My Project
      description: A test project
      body: |
        This is custom body content that provides additional context.
        It appears between the description and documentation sections.
      excludes:
        - config.yml
        - "*.txt"
    YAML

    run_cli('generate', '--config', config_file)
    content = File.read(output_file)

    # Verify body content is present
    expect(content).to include('This is custom body content that provides additional context.')
    expect(content).to include('It appears between the description and documentation sections.')

    # Verify order: title -> description -> body -> sections
    title_index = content.index('# My Project')
    desc_index = content.index('> A test project')
    body_index = content.index('This is custom body content')
    section_index = content.index('## Documentation')

    expect(title_index).to be < desc_index
    expect(desc_index).to be < body_index
    expect(body_index).to be < section_index
  end

  it 'writes each description on one line without cutting a link' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(docs_dir)

    badge = '[![Gem Version](https://badge.fury.io/rb/x.svg)](https://rubygems.org/gems/llm-docs-builder)'
    nested = '[see [docs]](https://example.com/docs/page.md)'
    File.write(File.join(docs_dir, 'badge.md'), "# Badge\n\nThe tool turns docs\ninto #{'x' * 124} #{badge} tail\n")
    File.write(File.join(docs_dir, 'nested.md'), "# Nested\n\n#{'a' * 170}\n#{nested} tail more text\n")
    File.write(File.join(docs_dir, 'plain.md'), "# Plain\n\n#{'p' * 150}\n#{'q' * 150}\n")

    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      output: #{output_file}
    YAML

    _, _stderr, status = run_cli('generate', '--config', config_file)

    expect(status.success?).to be true
    lines = File.readlines(output_file, chomp: true)

    expect(lines).to include("- [Badge](badge.md): The tool turns docs into #{'x' * 124}")
    expect(lines).to include("- [Nested](nested.md): #{'a' * 170}")
    expect(lines).to include("- [Plain](plain.md): #{'p' * 150} #{'q' * 49}")
  end

  it 'skips excluded nested directories and hidden directories' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'private', 'sub'))
    FileUtils.mkdir_p(File.join(docs_dir, '.github'))

    File.write(File.join(docs_dir, 'README.md'), "# README\n\nContent")
    File.write(File.join(docs_dir, 'private', 'a.md'), "# A\n\nPrivate")
    File.write(File.join(docs_dir, 'private', 'sub', 'b.md'), "# B\n\nPrivate")
    File.write(File.join(docs_dir, '.github', 'c.md'), "# C\n\nHidden")

    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')

    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      output: #{output_file}
      excludes:
        - "**/private/**"
    YAML

    _, _stderr, status = run_cli('generate', '--config', config_file)

    expect(status.success?).to be true
    links = File.readlines(output_file, chomp: true).grep(/\A- \[/)
    expect(links).to eq(['- [README](README.md): Content'])
  end

  it 'fails without writing llms.txt when the config file does not exist' do
    File.write(File.join(temp_dir, 'README.md'), "# README\n\nContent")

    stdout, stderr, status = run_cli_in(temp_dir, 'generate', '--config', 'missing.yml')

    expect(status.exitstatus).to eq(1)
    expect(stderr).to include('Config file not found: missing.yml')
    expect(stdout).to be_empty
    expect(File.exist?(File.join(temp_dir, 'llms.txt'))).to be false
  end

  it 'does not mix in llm-docs-builder.yml when --config names another file' do
    FileUtils.mkdir_p(File.join(temp_dir, 'docs'))
    File.write(File.join(temp_dir, 'docs', 'api.md'), "# API\n\nThe api.")

    File.write(File.join(temp_dir, 'llm-docs-builder.yml'), <<~YAML)
      docs: ./docs
      title: Main Site
      description: Main docs
      base_url: https://main.example
      body: Main body
    YAML
    File.write(File.join(temp_dir, 'other.yml'), <<~YAML)
      docs: ./docs
      output: other-llms.txt
    YAML

    _, _stderr, status = run_cli_in(temp_dir, 'generate', '--config', 'other.yml')

    expect(status.success?).to be true
    content = File.read(File.join(temp_dir, 'other-llms.txt'))
    expect(content).to start_with("# #{File.basename(temp_dir)}\n")
    expect(content).not_to include('Main')
    expect(content).to include('- [API](api.md): The api.')
  end

  it 'matches the README body content example' do
    FileUtils.mkdir_p(File.join(temp_dir, 'docs'))
    File.write(File.join(temp_dir, 'docs', 'guide.md'), "# Guide\n")

    File.write(File.join(temp_dir, 'config.yml'), <<~YAML)
      title: My Project
      description: Brief description
      body: |
        This framework is built on Ruby and focuses on performance.
        Key concepts: streaming, batching, and parallel processing.
      docs: ./docs
      output: llms.txt
    YAML
    File.write(File.join(temp_dir, 'no-description.yml'), <<~YAML)
      title: My Project
      docs: ./docs
      output: no-description.txt
    YAML

    _, _stderr, status = run_cli_in(temp_dir, 'generate', '--config', 'config.yml')

    expect(status.success?).to be true
    expect(File.read(File.join(temp_dir, 'llms.txt'))).to eq(<<~MD)
      # My Project

      > Brief description

      This framework is built on Ruby and focuses on performance.
      Key concepts: streaming, batching, and parallel processing.

      ## Documentation

      - [Guide](guide.md)
    MD

    _, _stderr, status = run_cli_in(temp_dir, 'generate', '--config', 'no-description.yml')

    expect(status.success?).to be true
    expect(File.read(File.join(temp_dir, 'no-description.txt'))).to eq(<<~MD)
      # My Project

      ## Documentation

      - [Guide](guide.md)
    MD
  end

  it 'takes page titles and descriptions from front matter' do
    FileUtils.mkdir_p(File.join(temp_dir, 'docs'))
    File.write(File.join(temp_dir, 'docs', 'README.md'), <<~MD)
      ---
      title: My Project
      description: The project summary
      ---

      # README Title

      README first paragraph.
    MD
    File.write(File.join(temp_dir, 'docs', 'getting-started.md'), <<~MD)
      ---
      title: Install guide
      description: How to install
      ---

      # Installation

      Run gem install.
    MD
    File.write(File.join(temp_dir, 'docs', 'guide.md'), <<~MD)
      ---
      title: Setup
      ---
      Some setup text.
    MD
    File.write(File.join(temp_dir, 'docs', 'tutorial.md'), <<~MD)
      ---
      # draft: true
      layout: page
      ---

      # Deploy

      Ship it.
    MD
    File.write(File.join(temp_dir, 'docs', 'reference.md'), <<~MD)
      # Plain Reference

      No front matter here.
    MD

    File.write(File.join(temp_dir, 'config.yml'), <<~YAML)
      docs: ./docs
      output: llms.txt
    YAML
    File.write(File.join(temp_dir, 'keep-frontmatter.yml'), <<~YAML)
      docs: ./docs
      output: kept-llms.txt
      remove_frontmatter: false
    YAML

    _, _stderr, status = run_cli_in(temp_dir, 'generate', '--config', 'config.yml')

    expect(status.success?).to be true
    expect(File.read(File.join(temp_dir, 'llms.txt'))).to eq(<<~MD)
      # My Project

      > The project summary

      ## Documentation

      - [My Project](README.md): The project summary
      - [Install guide](getting-started.md): How to install
      - [Setup](guide.md): Some setup text.

      ## Examples

      - [Deploy](tutorial.md): Ship it.

      ## Optional

      - [Plain Reference](reference.md): No front matter here.
    MD

    _, _stderr, status = run_cli_in(temp_dir, 'generate', '--config', 'keep-frontmatter.yml')

    expect(status.success?).to be true
    expect(File.read(File.join(temp_dir, 'kept-llms.txt'))).to eq(File.read(File.join(temp_dir, 'llms.txt')))
  end

  it 'lists non-ASCII front matter values next to other pages when the default encoding is not UTF-8' do
    FileUtils.mkdir_p(File.join(temp_dir, 'docs'))
    File.binwrite(File.join(temp_dir, 'docs', 'README.md'), <<~'MD'.encode('ISO-8859-1'))
      ---
      title: Café
      description: "Présenté \u2014 déjà"
      ---
    MD
    File.binwrite(File.join(temp_dir, 'docs', 'guide.md'), <<~MD.encode('ISO-8859-1'))
      # Présentation

      Été.
    MD
    File.write(File.join(temp_dir, 'config.yml'), <<~YAML)
      docs: ./docs
      output: llms.txt
    YAML

    _, _stderr, status = run_cli_in(
      temp_dir, 'generate', '--config', 'config.yml', env: { 'RUBYOPT' => '-EISO-8859-1' }
    )

    expect(status.success?).to be true
    expect(File.read(File.join(temp_dir, 'llms.txt'), encoding: 'ISO-8859-1:UTF-8')).to eq(<<~MD)
      # Café

      > Présenté ? déjà

      ## Documentation

      - [Café](README.md): Présenté ? déjà
      - [Présentation](guide.md): Été.
    MD
  end
end
