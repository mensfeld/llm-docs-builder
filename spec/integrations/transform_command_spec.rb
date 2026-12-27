# frozen_string_literal: true

RSpec.describe 'transform command' do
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

  def run_cli_in(dir, *args)
    cmd = "bundle exec #{cli_path} #{args.join(' ')}"
    env = { 'BUNDLE_GEMFILE' => File.expand_path('../../Gemfile', __dir__) }
    stdout, stderr, status = Open3.capture3(env, cmd, chdir: dir)
    [stdout, stderr, status]
  end

  it 'transforms markdown file with base URL expansion' do
    # Create markdown file with relative links
    input_file = File.join(temp_dir, 'test.md')
    File.write(input_file, <<~MD)
      # Test Document

      Check out the [API docs](./api.md) and [guide](docs/guide.md).

      Also see https://example.com/page.html
    MD

    # Create config with base URL
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(config_file, <<~YAML)
      base_url: https://mysite.com
    YAML

    # Run transform command
    stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    # Verify success
    expect(status.success?).to be true
    expect(stdout).to include("Transformed content saved to #{output_file}")
    expect(File.exist?(output_file)).to be true

    # Verify transformed content
    content = File.read(output_file)
    expect(content).to include('[API docs](https://mysite.com/api.md)')
    expect(content).to include('[guide](https://mysite.com/docs/guide.md)')
  end

  it 'matches the README compression example with default options' do
    input_file = File.join(temp_dir, 'test.md')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      ---
      layout: docs
      ---

      # API Documentation

      [![Build](badge.svg)](https://ci.com)

      > Important: This is a note

      [Click here to see the complete API documentation](./api.md)

      api = API.new
    MD

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      # API Documentation


      > Important: This is a note

      [Click here to see the complete API documentation](./api.md)

      api = API.new
    MD
  end

  it 'keeps code blocks unchanged when cleaning comments, badges, images and blockquotes' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      # Embedding

      <!-- outside comment -->
      [![Build](https://img.shields.io/badge/build-passing.svg)](https://ci.example)
      ![Diagram](diagram.png)

      > Note: outside quote

      ```html
      <!-- analytics: keep this comment, the loader reads it -->
      <div id="app"></div>
      ```

      ```markdown
      [![Build](https://img.shields.io/badge/build-passing.svg)](https://ci.example)
      ![Diagram](diagram.png)
      > Note: quoted text
      ```
    MD

    File.write(config_file, <<~YAML)
      remove_comments: true
      remove_badges: true
      remove_images: true
      remove_blockquotes: true
    YAML

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      # Embedding


      Note: outside quote

      ```html
      <!-- analytics: keep this comment, the loader reads it -->
      <div id="app"></div>
      ```

      ```markdown
      [![Build](https://img.shields.io/badge/build-passing.svg)](https://ci.example)
      ![Diagram](diagram.png)
      > Note: quoted text
      ```
    MD
  end

  it 'keeps an unclosed inline comment and later inline code when cleaning comments' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      Type <!-- to start a comment.

      Write `<!-- note -->` to add one. <!-- drop -->

      <!-- block

      comment -->
      End.
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      Type <!-- to start a comment.

      Write `<!-- note -->` to add one.


      End.
    MD
  end

  it 'keeps an unclosed inline comment as text when a heading, a comment line or a fence ends its paragraph' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      Type <!-- to start a comment.
      # Usage <!-- open heading
      Close it with --> later.
      Write <!-- here
      <!-- block -->
      Then <!-- there
      ```html
      <p>
      ```
      Last --> line.
      Intro
          <!-- continued

      text --> end.
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      Type <!-- to start a comment.
      # Usage <!-- open heading
      Close it with --> later.
      Write <!-- here

      Then <!-- there
      ```html
      <p>
      ```
      Last --> line.
      Intro
          <!-- continued

      text --> end.
    MD
  end

  it 'keeps unclosed inline comments that end at a paragraph end' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      List <!-- open
      - item
      later --> end.

      Quote <!-- open
      > quoted
      later --> end.

      Break <!-- open
      ***
      later --> end.

      Setext <!-- open
      ===
      later --> end.

      Html <!-- open
      <div>
      later --> end.

      1. one <!-- open
      2. two --> end.

      Text <!-- a
      2. item
      b --> c
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      List <!-- open
      - item
      later --> end.

      Quote <!-- open
      > quoted
      later --> end.

      Break <!-- open
      ***
      later --> end.

      Setext <!-- open
      ===
      later --> end.

      Html <!-- open
      <div>
      later --> end.

      1. one <!-- open
      2. two --> end.

      Text  c
    MD
  end

  it 'removes a comment after a fenced block in a blockquote in a list item' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      - a
        > ```
        > x
        > ```
          <!-- hidden

          gone -->
      Keep.
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq("- a\n  > ```\n  > x\n  > ```\n\nKeep.\n")
  end

  it 'keeps nested list text and expands its links with base_url and remove_comments' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      - Install
          - On Linux

              Run the [installer](setup.md) first. <!-- todo -->

          - On macOS

              - Use Homebrew
    MD

    File.write(config_file, <<~YAML)
      remove_comments: true
      base_url: https://mysite.com
    YAML

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      - Install
          - On Linux

              Run the [installer](https://mysite.com/setup.md) first.

          - On macOS

              - Use Homebrew
    MD
  end

  it 'keeps nested list text with remove_code_examples' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      - Install
          - On Linux

              Run the [installer](setup.md) first. <!-- todo -->

          - On macOS

              - Use Homebrew
    MD

    File.write(config_file, <<~YAML)
      remove_comments: false
      remove_code_examples: true
    YAML

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      - Install
          - On Linux

              Run the [installer](setup.md) first. <!-- todo -->

          - On macOS

              - Use Homebrew
    MD
  end

  it 'keeps an indented line after a fenced block in a blockquote in a list item' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      - a
        > ```
        > x
        > ```
          para text
    MD

    File.write(config_file, "remove_code_examples: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq("- a\n\n    para text\n")
  end

  it 'keeps a comment in indented code in a blockquote in a list item' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      - a

        > note
        >
        >     html <!-- keep me -->
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq("- a\n\n  > note\n  >\n  >     html <!-- keep me -->\n")
  end

  it 'keeps a comment in indented code after a blockquote indented less than the item text' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      - a

       > quote

          code <!-- keep me -->
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq("- a\n\n > quote\n\n    code <!-- keep me -->\n")
  end

  it 'removes a comment after a fence in a blockquote in a list item in a blockquote' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      > - a
      >   > ```
      >   > x
      >   > ```
      >     <!-- hidden -->
      > e
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq("> - a\n>   > ```\n>   > x\n>   > ```\n>\n> e\n")
  end

  it 'keeps the line after a fence in a blockquote in a list item in a blockquote' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      > - a
      >   > ```
      >   > x
      >   > ```
      >     para
      > e
    MD

    File.write(config_file, "remove_code_examples: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq("> - a\n\n>     para\n> e\n")
  end

  it 'keeps item text after a fence in a blockquote in a list item with remove_code_examples' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      - Setup
        > ```
        > yaml
        > ```
      - Config
          - Details

              See the [guide](guide.md). <!-- todo -->
    MD

    File.write(config_file, <<~YAML)
      remove_comments: false
      remove_code_examples: true
    YAML

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      - Setup

      - Config
          - Details

              See the [guide](guide.md). <!-- todo -->
    MD
  end

  it 'keeps the text after an unclosed comment in a list item after a quoted fence' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      - Step 1
        > ```
        > config
        > ```
          <!-- note

          fix me -->

      Important text stays.
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq("- Step 1\n  > ```\n  > config\n  > ```\n\n\nImportant text stays.\n")
  end

  it 'keeps the text after a fence that follows a kept comment in a list item with remove_code_examples' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      Step:

      - Edit the config:

        > Note: back it up.

          <!-- TODO: screenshot -->
      ```sh
      make install
      ```

      Then restart.
    MD

    File.write(config_file, <<~YAML)
      remove_comments: false
      remove_code_examples: true
    YAML

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expected = <<~MD
      Step:

      - Edit the config:

        > Note: back it up.

          <!-- TODO: screenshot -->


      Then restart.
    MD

    expect(File.read(output_file)).to eq(expected)
  end

  it 'ends unclosed inline comments at HTML block and lazy blockquote ends' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      Intro <!-- open
      - item
      later --> end.

      <p align="center"><!--
      <div>gone</div>
      --></p>

      </span>
      Tag <!-- gone
      - gone
      --> end.

      Rule <!-- open
      _ _ _ _ _
      later --> end.

      <pre>
      Code <!-- open </pre>
      later --> end.

      - <div>
        Item <!-- open
      later --> end.

      > Quote <!-- open
      lazy line
      > later --> end.

      <div>
      Block <!-- open

      after --> end.
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      Intro <!-- open
      - item
      later --> end.

      <p align="center"></p>

      </span>
      Tag  end.

      Rule <!-- open
      _ _ _ _ _
      later --> end.

      <pre>
      Code <!-- open </pre>
      later --> end.

      - <div>
        Item <!-- open
      later --> end.

      > Quote  end.

      <div>
      Block <!-- open

      after --> end.
    MD
  end

  it 'removes closed inline comments in nested items, HTML block text lines and quotes' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      - item
        - sub
          Text <!-- note
          more --> end.

      <p align="center">
        <b>x</b> <!-- note
        more --> end.

      > <!-- note
      > more
      > --> end.
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      - item
        - sub
          Text  end.

      <p align="center">
        <b>x</b>  end.

      >  end.
    MD
  end

  it 'removes a comment with code in it after a page names a raw HTML tag' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      Put code in a `<script>` tag.

      <!-- Old section:

      ```html
      <!-- example -->
      ```

      Old text.
      -->

      End.
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      Put code in a `<script>` tag.


      End.
    MD
  end

  it 'removes a comment with code in it that starts a list item' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      1. One
      2. <!-- Hidden until 2.0:

         ```html
         <!-- example -->
         ```

         More steps.
         -->
         Two
      3. Three
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq("1. One\n2.\n   Two\n3. Three\n")
  end

  it 'removes a comment in a nested item on a page with non-ASCII text' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      # Menü

      - Café
        - Thé
          vert <!-- note
          cachée --> chaud
    MD

    File.write(config_file, "remove_comments: true\n")

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      # Menü

      - Café
        - Thé
          vert  chaud
    MD
  end

  it 'cleans and expands links outside code with base_url' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      <!-- outside -->
      See [guide](guide.md).

      ```markdown
      <!-- inside -->
      See [guide](guide.md).
      ```
    MD

    File.write(config_file, <<~YAML)
      base_url: https://mysite.com
    YAML

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      See [guide](https://mysite.com/guide.md).

      ```markdown
      <!-- inside -->
      See [guide](guide.md).
      ```
    MD
  end

  it 'matches the README simplify_links example' do
    input_file = File.join(temp_dir, 'test.md')
    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'output.md')

    File.write(input_file, <<~MD)
      [Click here to see the docs](./docs.md)

      [Click here to see the complete API guide](./api.md)
    MD

    File.write(config_file, <<~YAML)
      simplify_links: true
    YAML

    _stdout, _stderr, status = run_cli(
      'transform',
      '--docs', input_file,
      '--output', output_file,
      '--config', config_file
    )

    expect(status.success?).to be true
    expect(File.read(output_file)).to eq(<<~MD)
      [docs](./docs.md)

      [complete API guide](./api.md)
    MD
  end

  it 'ends the output file with a newline' do
    input_file = File.join(temp_dir, 'test.md')
    output_file = File.join(temp_dir, 'output.md')
    File.write(input_file, "# Title\n\nThe api.\n")

    _stdout, _stderr, status = run_cli('transform', '--docs', input_file, '--output', output_file)

    expect(status.success?).to be true
    expect(File.read(output_file)).to end_with("The api.\n")
  end

  context 'when the config sets output' do
    let(:llms_txt) { File.join(temp_dir, 'out', 'llms.txt') }

    before do
      FileUtils.mkdir_p(File.dirname(llms_txt))
      File.write(llms_txt, "# Site\n")
      File.write(File.join(temp_dir, 'README.md'), "# Readme\n\nHello.\n")
      File.write(File.join(temp_dir, 'llm-docs-builder.yml'), "output: out/llms.txt\n")
    end

    it 'prints to stdout and leaves the generated llms.txt unchanged' do
      stdout, _stderr, status = run_cli_in(temp_dir, 'transform', '-d', 'README.md')

      expect(status.success?).to be true
      expect(stdout).to eq("# Readme\n\nHello.\n")
      expect(File.read(llms_txt)).to eq("# Site\n")
    end

    it 'writes llms.txt when given with -o' do
      stdout, _stderr, status = run_cli_in(temp_dir, 'transform', '-d', 'README.md', '-o', 'llms.txt')

      expect(status.success?).to be true
      expect(stdout).to eq("Transformed content saved to llms.txt\n")
      expect(File.read(File.join(temp_dir, 'llms.txt'))).to eq("# Readme\n\nHello.\n")
      expect(File.read(llms_txt)).to eq("# Site\n")
    end
  end

  it 'fails when file does not exist' do
    output_file = File.join(temp_dir, 'output.md')

    stdout, stderr, status = run_cli(
      'transform',
      '--docs', '/nonexistent/file.md',
      '--output', output_file
    )

    expect(status.success?).to be false
    expect(status.exitstatus).to eq(1)
    expect(stderr).to include('File not found')
    expect(stdout).to be_empty
  end

  it 'fails when both --docs and --url are given' do
    input_file = File.join(temp_dir, 'test.md')
    File.write(input_file, "# Title\n")

    stdout, stderr, status = run_cli('transform', '--docs', input_file, '--url', 'https://example.com/doc.md')

    expect(status.exitstatus).to eq(1)
    expect(stderr).to include('Cannot use both --docs and --url for transform command')
    expect(stdout).to be_empty
  end

  it 'keeps errors out of redirected stdout' do
    stdout, stderr, status = run_cli('transform', '--docs', File.join(temp_dir, 'missing.md'))

    expect(status.exitstatus).to eq(1)
    expect(stderr).to include('File not found')
    expect(stdout).to be_empty
  end

  it 'does not mix in llm-docs-builder.yml when --config names another file' do
    File.write(File.join(temp_dir, 'api.md'), "# API\n\nSee [setup](setup.md).\n")

    File.write(File.join(temp_dir, 'llm-docs-builder.yml'), <<~YAML)
      base_url: https://main.example
      custom_instruction: MAIN-ONLY INSTRUCTION
    YAML
    File.write(File.join(temp_dir, 'other.yml'), <<~YAML)
      remove_badges: true
    YAML

    stdout, _stderr, status = run_cli_in(temp_dir, 'transform', '--config', 'other.yml', '--docs', 'api.md')

    expect(status.success?).to be true
    expect(stdout).not_to include('MAIN-ONLY INSTRUCTION')
    expect(stdout).not_to include('main.example')
    expect(stdout).to include('See [setup](setup.md).')
  end
end
