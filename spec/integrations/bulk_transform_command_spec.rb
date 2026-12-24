# frozen_string_literal: true

RSpec.describe 'bulk-transform command' do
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

  it 'transforms all markdown files in directory recursively' do
    # Create directory structure with multiple markdown files
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'api'))

    File.write(File.join(docs_dir, 'README.md'), "# README\n\nContent here")
    File.write(File.join(docs_dir, 'guide.md'), "# Guide\n\nGuide content")
    File.write(File.join(docs_dir, 'api', 'reference.md'), "# API\n\nAPI docs")

    # Run bulk-transform
    stdout, _stderr, status = run_cli('bulk-transform', '--docs', docs_dir)

    # Verify success
    expect(status.success?).to be true
    expect(stdout).to include('Successfully transformed')
    expect(stdout).to include('3 files')

    # Verify transformed files exist with default .llm.md suffix
    expect(File.exist?(File.join(docs_dir, 'README.llm.md'))).to be true
    expect(File.exist?(File.join(docs_dir, 'guide.llm.md'))).to be true
    expect(File.exist?(File.join(docs_dir, 'api', 'reference.llm.md'))).to be true
  end

  it 'works with custom suffix from config file' do
    # Create docs
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(docs_dir)
    File.write(File.join(docs_dir, 'README.md'), "# README\n\nContent")

    # Create config with custom suffix
    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      suffix: .ai
      base_url: https://example.com
    YAML

    # Run bulk-transform with config
    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    # Verify custom suffix was used
    expect(status.success?).to be true
    expect(File.exist?(File.join(docs_dir, 'README.ai.md'))).to be true
  end

  it 'skips already transformed files on repeated runs and in generate' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'api'))

    File.write(File.join(docs_dir, 'README.md'), "# README\n\nContent here")
    File.write(File.join(docs_dir, 'guide.md'), "# Guide\n\nGuide content")
    File.write(File.join(docs_dir, 'api', 'reference.md'), "# API\n\nAPI docs")

    config_file = File.join(temp_dir, 'config.yml')
    output_file = File.join(temp_dir, 'llms.txt')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      output: #{output_file}
      base_url: https://example.com/docs/
    YAML

    2.times do
      stdout, _stderr, status = run_cli('bulk-transform', '--config', config_file)

      expect(status.success?).to be true
      expect(stdout).to include('3 files')
    end

    files = Dir.glob(File.join(docs_dir, '**', '*.md')).map { |f| f.delete_prefix("#{docs_dir}/") }
    expect(files).to contain_exactly(
      'README.md', 'README.llm.md',
      'guide.md', 'guide.llm.md',
      'api/reference.md', 'api/reference.llm.md'
    )

    _, _stderr, status = run_cli('generate', '--config', config_file)

    expect(status.success?).to be true

    links = File.read(output_file).lines.grep(/\A- \[/)
    expect(links).to contain_exactly(
      "- [README](https://example.com/docs/README.md): Content here\n",
      "- [Guide](https://example.com/docs/guide.md): Guide content\n",
      "- [API](https://example.com/docs/api/reference.md): API docs\n"
    )
  end

  it 'resolves angle-bracket link destinations with spaces' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'guides', 'sub'))
    FileUtils.mkdir_p(File.join(docs_dir, 'my docs'))

    File.write(File.join(docs_dir, 'my docs', 'a b.md'), "# Target\n\nTarget content")
    File.write(File.join(docs_dir, 'guides', 'sub', 'page.md'), <<~MD)
      # Page

      See [spa](<../../my docs/a b.md>) and [abs](<https://other.io/x y.md>).
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      base_url: https://myproject.io/docs/
      relative_links: file
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'guides', 'sub', 'page.llm.md'))
    expect(content).to include(
      'See [spa](https://myproject.io/docs/my%20docs/a%20b.md) and [abs](<https://other.io/x y.md>).'
    )
  end

  it 'resolves query-only links to the current page' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'guides', 'sub'))

    File.write(File.join(docs_dir, 'guides', 'sub', 'page.md'), <<~MD)
      # Page

      See [q](?tab=2), [qa](<?tab=3#part>) and [self](#self).
    MD
    File.write(File.join(docs_dir, 'guides', 'my page.md'), <<~MD)
      # My Page

      See [q](?tab=2).
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      base_url: https://myproject.io/docs/
      relative_links: file
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'guides', 'sub', 'page.llm.md'))
    expect(content).to include(
      'See [q](https://myproject.io/docs/guides/sub/page.md?tab=2), ' \
      '[qa](https://myproject.io/docs/guides/sub/page.md?tab=3#part) and [self](#self).'
    )

    spaced = File.read(File.join(docs_dir, 'guides', 'my page.llm.md'))
    expect(spaced).to include('See [q](https://myproject.io/docs/guides/my%20page.md?tab=2).')
  end

  it 'leaves links with any URI scheme unchanged' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'guides', 'sub'))

    File.write(File.join(docs_dir, 'guides', 'sub', 'page.md'), <<~MD)
      # Page

      [U](HTTPS://example.com/x) [x](Mailto:a@b.c) [s](sftp://host/x) [y](ssh://git@h/r)

      [g](git://host/r) [z](irc://h/c) [w](urn:isbn:1) [d](data:text/plain,hi) [j](javascript:void(0))

      See [intro](../intro.md), [q](?tab=2), [self](#self) and [m](mailto:a@b.c).
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      base_url: https://myproject.io/docs/
      relative_links: file
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'guides', 'sub', 'page.llm.md'))
    expect(content).to eq(<<~MD.chomp)
      # Page

      [U](HTTPS://example.com/x) [x](Mailto:a@b.c) [s](sftp://host/x) [y](ssh://git@h/r)

      [g](git://host/r) [z](irc://h/c) [w](urn:isbn:1) [d](data:text/plain,hi) [j](javascript:void(0))

      See [intro](https://myproject.io/docs/guides/intro.md), [q](https://myproject.io/docs/guides/sub/page.md?tab=2), [self](#self) and [m](mailto:a@b.c).
    MD
  end

  it 'leaves links inside code unchanged' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'guides', 'sub'))

    File.write(File.join(docs_dir, 'guides', 'sub', 'page.md'), <<~MD)
      # Page

      See [intro](../intro.md) and `[ic](../intro.md)`.

      ```md
      [fc](../intro.md)
      ```

      Indented:

          [icb](../intro.md)
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      base_url: https://myproject.io/docs/
      relative_links: file
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'guides', 'sub', 'page.llm.md'))
    expect(content).to eq(<<~MD.chomp)
      # Page

      See [intro](https://myproject.io/docs/guides/intro.md) and `[ic](../intro.md)`.

      ```md
      [fc](../intro.md)
      ```

      Indented:

          [icb](../intro.md)
    MD
  end

  it 'expands links with nested brackets and linked images' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'guides'))

    File.write(File.join(docs_dir, 'guides', 'page.md'), <<~MD)
      # Page

      See [a [b] c](../intro.md).

      [![alt](../img/a.png)](../intro.md)

      [![logo](logo.png)](https://example.org)

      [![](shot.png)](../intro.md)
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      base_url: https://myproject.io/docs/
      relative_links: file
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'guides', 'page.llm.md'))
    expect(content).to eq(<<~MD.chomp)
      # Page

      See [a [b] c](https://myproject.io/docs/intro.md).

      [![alt](https://myproject.io/docs/img/a.png)](https://myproject.io/docs/intro.md)

      [![logo](https://myproject.io/docs/guides/logo.png)](https://example.org)

      [![](https://myproject.io/docs/guides/shot.png)](https://myproject.io/docs/intro.md)
    MD
  end

  it 'leaves a link whose destination runs into code unchanged' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'guides'))

    File.write(File.join(docs_dir, 'guides', 'typo.md'), <<~MD)
      See [the API](../api.md for details.

      ```ruby
      client.call(1)
      ```

      Next: [intro](intro.md) and [run](../cli.md "Run `bin/x`").
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      base_url: https://myproject.io/docs/
      relative_links: file
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'guides', 'typo.llm.md'))
    expect(content).to eq(<<~MD.chomp)
      See [the API](../api.md for details.

      ```ruby
      client.call(1)
      ```

      Next: [intro](https://myproject.io/docs/guides/intro.md) and [run](https://myproject.io/docs/cli.md "Run `bin/x`").
    MD
  end

  it 'keeps inline code in link text with simplify_links' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'guides'))

    File.write(File.join(docs_dir, 'guides', 'api.md'), <<~MD)
      Use [`Config`](config.md) and [see the `run` docs](../cli.md).
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      simplify_links: true
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'guides', 'api.llm.md'))
    expect(content).to eq(<<~MD.chomp)
      Use [`Config`](config.md) and [`run`](../cli.md).
    MD
  end

  it 'simplifies links after a destination that runs into code' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'guides'))

    File.write(File.join(docs_dir, 'guides', 'typo.md'), <<~MD)
      See [the API](../api.md for details.

      ```ruby
      client.call(1)
      ```

      Next: [see the intro docs](intro.md).
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      simplify_links: true
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'guides', 'typo.llm.md'))
    expect(content).to eq(<<~MD.chomp)
      See [the API](../api.md for details.

      ```ruby
      client.call(1)
      ```

      Next: [intro](intro.md).
    MD
  end

  it 'expands link reference definitions like inline links' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'guides', 'sub'))

    File.write(File.join(docs_dir, 'guides', 'sub', 'page.md'), <<~MD)
      # Page

      See [text][r1], [collapsed][] and [inline](../intro.md).

      [r1]: ../intro.md "Intro"
      [collapsed]: ./sibling.md
      [site]: https://example.org/a.md
      [^1]: A footnote.

      ```md
      [code]: ../intro.md
      ```
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      base_url: https://myproject.io/docs/
      relative_links: file
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'guides', 'sub', 'page.llm.md'))
    expect(content).to eq(<<~MD.chomp)
      # Page

      See [text][r1], [collapsed][] and [inline](https://myproject.io/docs/guides/intro.md).

      [r1]: https://myproject.io/docs/guides/intro.md "Intro"
      [collapsed]: https://myproject.io/docs/guides/sub/sibling.md
      [site]: https://example.org/a.md
      [^1]: A footnote.

      ```md
      [code]: ../intro.md
      ```
    MD
  end

  it 'converts .html URLs with anchors, queries and relative targets' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(File.join(docs_dir, 'guides'))

    File.write(File.join(docs_dir, 'guides', 'page.md'), <<~MD)
      # Page

      - [Intro](../intro.html#x)
      - [Doc](https://e.com/d.html?x=1)
      - [Files](sftp://host/a.html)
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      convert_urls: true
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'guides', 'page.llm.md'))
    expect(content).to eq(<<~MD.chomp)
      # Page

      - [Intro](../intro.md#x)
      - [Doc](https://e.com/d.md?x=1)
      - [Files](sftp://host/a.html)
    MD
  end

  it 'converts absolute .html URLs followed by punctuation, > or ]' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(docs_dir)

    File.write(File.join(docs_dir, 'page.md'), <<~MD)
      # Page

      See https://e.com/a.html. Or <https://e.com/b.html>, https://e.com/c.html, [https://e.com/d.html].
      Keep https://e.com/e.html5 and https://e.com/f.html.bak.
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      convert_urls: true
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'page.llm.md'))
    expect(content).to eq(<<~MD.chomp)
      # Page

      See https://e.com/a.md. Or <https://e.com/b.md>, https://e.com/c.md, [https://e.com/d.md].
      Keep https://e.com/e.html5 and https://e.com/f.html.bak.
    MD
  end

  it 'converts absolute .html URLs inside typographic quotes' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(docs_dir)

    File.write(File.join(docs_dir, 'page.md'), <<~MD)
      # Page

      Read “https://e.com/a.html” and «https://e.com/b.html».
      Keep `“https://e.com/c.html”` and https://e.com/d.html5.
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      convert_urls: true
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'page.llm.md'))
    expect(content).to eq(<<~MD.chomp)
      # Page

      Read “https://e.com/a.md” and «https://e.com/b.md».
      Keep `“https://e.com/c.html”` and https://e.com/d.html5.
    MD
  end

  it 'converts absolute .html URLs followed by no-break spaces, an ellipsis, an em dash or CJK closers' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(docs_dir)

    File.write(File.join(docs_dir, 'page.md'), <<~MD)
      # Page

      Read «https://e.com/a.html\u{00A0}» and see https://e.com/b.html….
      See https://e.com/c.html\u{202F}next and https://e.com/d.html—end.
      Keep 「https://e.com/e.html」, （https://e.com/f.html） and `«https://e.com/g.html\u{00A0}»`.
      Keep https://e.com/h.html5.
      詳細は「https://e.com/guide」、または「index.html」を参照。
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      convert_urls: true
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'page.llm.md'))
    expect(content).to eq(<<~MD.chomp)
      # Page

      Read «https://e.com/a.md\u{00A0}» and see https://e.com/b.md….
      See https://e.com/c.md\u{202F}next and https://e.com/d.md—end.
      Keep 「https://e.com/e.md」, （https://e.com/f.md） and `«https://e.com/g.html\u{00A0}»`.
      Keep https://e.com/h.html5.
      詳細は「https://e.com/guide」、または「index.html」を参照。
    MD
  end

  it 'converts absolute .html URLs in emphasis or quotes' do
    docs_dir = File.join(temp_dir, 'docs')
    FileUtils.mkdir_p(docs_dir)

    File.write(File.join(docs_dir, 'page.md'), <<~MD)
      # Page

      See **https://e.com/a.html**, _https://e.com/b.html_ and ~~https://e.com/c.html~~.
      Use "https://e.com/d.html" or 'https://e.com/e.html'; |https://e.com/f.html|
      Keep https://e.com/g.html_x and `"https://e.com/h.html"`.
    MD

    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      convert_urls: true
    YAML

    _, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true

    content = File.read(File.join(docs_dir, 'page.llm.md'))
    expect(content).to eq(<<~MD.chomp)
      # Page

      See **https://e.com/a.md**, _https://e.com/b.md_ and ~~https://e.com/c.md~~.
      Use "https://e.com/d.md" or 'https://e.com/e.md'; |https://e.com/f.md|
      Keep https://e.com/g.html_x and `"https://e.com/h.html"`.
    MD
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
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      excludes:
        - "**/private/**"
    YAML

    stdout, _stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be true
    expect(stdout).to include('1 files')
    expect(File.exist?(File.join(docs_dir, 'README.llm.md'))).to be true
    expect(File.exist?(File.join(docs_dir, 'private', 'a.llm.md'))).to be false
    expect(File.exist?(File.join(docs_dir, 'private', 'sub', 'b.llm.md'))).to be false
    expect(File.exist?(File.join(docs_dir, '.github', 'c.llm.md'))).to be false
  end

  it 'fails when directory does not exist' do
    stdout, stderr, status = run_cli(
      'bulk-transform',
      '--docs', '/nonexistent/directory'
    )

    expect(status.success?).to be false
    expect(status.exitstatus).to eq(1)
    expect(stderr).to include('Documentation path not found')
    expect(stdout).to be_empty
  end

  it 'fails without writing files when the config file does not exist' do
    File.write(File.join(temp_dir, 'README.md'), "# README\n\nContent")
    FileUtils.mkdir_p(File.join(temp_dir, 'docs'))
    File.write(File.join(temp_dir, 'docs', 'a.md'), "# A\n\nContent")

    stdout, stderr, status = run_cli_in(temp_dir, 'bulk-transform', '--config', 'missing.yml')

    expect(status.exitstatus).to eq(1)
    expect(stderr).to include('Config file not found: missing.yml')
    expect(stdout).to be_empty
    expect(Dir.glob(File.join(temp_dir, '**', '*.llm.md'))).to be_empty
  end

  it 'does not mix in llm-docs-builder.yml when --config names another file' do
    FileUtils.mkdir_p(File.join(temp_dir, 'docs'))
    File.write(File.join(temp_dir, 'docs', 'api.md'), "# API\n\nSee [setup](setup.md).\n")

    File.write(File.join(temp_dir, 'llm-docs-builder.yml'), <<~YAML)
      docs: ./docs
      base_url: https://main.example
      custom_instruction: MAIN-ONLY INSTRUCTION
    YAML
    File.write(File.join(temp_dir, 'other.yml'), <<~YAML)
      docs: ./docs
    YAML

    _, _stderr, status = run_cli_in(temp_dir, 'bulk-transform', '--config', 'other.yml')

    expect(status.success?).to be true
    content = File.read(File.join(temp_dir, 'docs', 'api.llm.md'))
    expect(content).not_to include('MAIN-ONLY INSTRUCTION')
    expect(content).not_to include('main.example')
    expect(content).to include('See [setup](setup.md).')
  end
end
