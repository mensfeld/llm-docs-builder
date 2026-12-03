# frozen_string_literal: true

# Regression: 1.1.0 resolved bulk-transform links from each file's directory by default, so a site
# that keeps each page in <Page>/index.md with links written relative to the docs root got every
# link nested under the page (/docs/Getting-Started/Kafka-Setup) and served 404s.
RSpec.describe 'relative_links option' do
  let(:cli_path) { File.expand_path('../../bin/llm-docs-builder', __dir__) }
  let(:temp_dir) { Dir.mktmpdir }
  let(:docs_dir) { File.join(temp_dir, 'docs') }
  let(:config_file) { File.join(temp_dir, 'config.yml') }

  before do
    {
      'Getting-Started' => "# Getting Started\n\nSee [Kafka Setup](Kafka-Setup), [Config](Configuration.md) " \
                           "and [Old](Legacy.html).\n",
      'Kafka-Setup' => "# Kafka Setup\n\nBack to [Getting Started](Getting-Started).\n",
      'LLMs' => "# LLMs\n\n- [Getting Started](Getting-Started)\n- [Kafka Setup](Kafka-Setup)\n"
    }.each do |page, content|
      FileUtils.mkdir_p(File.join(docs_dir, page))
      File.write(File.join(docs_dir, page, 'index.md'), content)
    end
  end

  after do
    FileUtils.rm_rf(temp_dir)
  end

  def run_cli(*args)
    Open3.capture3("bundle exec #{cli_path} #{args.join(' ')}")
  end

  def write_config(extra = '')
    File.write(config_file, <<~YAML)
      docs: #{docs_dir}
      base_url: https://example.io/docs
      convert_urls: true
      suffix: ""
      #{extra}
    YAML
  end

  def page(name)
    File.read(File.join(docs_dir, name, 'index.md'))
  end

  it 'resolves links in <Page>/index.md pages from base_url by default' do
    write_config

    _stdout, stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be(true), stderr
    expect(page('Getting-Started')).to include(
      '[Kafka Setup](https://example.io/docs/Kafka-Setup)',
      '[Config](https://example.io/docs/Configuration.md)',
      '[Old](https://example.io/docs/Legacy.md)'
    )
    expect(page('Kafka-Setup')).to include('[Getting Started](https://example.io/docs/Getting-Started)')
    expect(page('LLMs')).to include(
      '- [Getting Started](https://example.io/docs/Getting-Started)',
      '- [Kafka Setup](https://example.io/docs/Kafka-Setup)'
    )
    expect(Dir.glob(File.join(docs_dir, '*', 'index.md')).map { |f| File.read(f) }.join)
      .not_to match(%r{example\.io/docs/(Getting-Started|Kafka-Setup|LLMs)/})
  end

  it 'resolves links from base_url with relative_links: base_url' do
    write_config('relative_links: base_url')

    _stdout, stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be(true), stderr
    expect(page('LLMs')).to include('- [Kafka Setup](https://example.io/docs/Kafka-Setup)')
  end

  it 'resolves links from each file directory with relative_links: file' do
    write_config('relative_links: file')

    _stdout, stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be(true), stderr
    expect(page('LLMs')).to include('- [Kafka Setup](https://example.io/docs/LLMs/Kafka-Setup)')
  end

  it 'fails on an unknown relative_links value and writes nothing' do
    write_config('relative_links: root')
    before_content = page('LLMs')

    _stdout, stderr, status = run_cli('bulk-transform', '--config', config_file)

    expect(status.success?).to be false
    expect(stderr).to include('Invalid relative_links: root (use base_url or file)')
    expect(page('LLMs')).to eq(before_content)
  end
end
