# frozen_string_literal: true

require 'socket'

# `transform --url` fetches over real HTTP: Net::HTTP hands the body over BINARY and the
# pipeline reads a charset-less body as UTF-8.
RSpec.describe 'transform --url content encoding' do
  let(:cli_path) { File.expand_path('../../bin/llm-docs-builder', __dir__) }
  let(:temp_dir) { Dir.mktmpdir }
  let(:servers) { [] }

  after do
    FileUtils.rm_rf(temp_dir)
    servers.each do |server, thread|
      server.close
      thread.join
    end
  end

  def run_cli(*args)
    cmd = "bundle exec #{cli_path} #{args.join(' ')}"
    stdout, stderr, status = Open3.capture3(cmd)
    [stdout, stderr, status]
  end

  # Serve one fixed response on a loopback port and return its URL
  def serve(content_type, body)
    server = TCPServer.new('127.0.0.1', 0)
    thread = Thread.new do
      client = server.accept
      begin
        loop do
          line = client.gets
          break if line.nil? || line.strip.empty?
        end
        client.print(
          "HTTP/1.1 200 OK\r\n",
          "Content-Type: #{content_type}\r\n",
          "Content-Length: #{body.bytesize}\r\n",
          "Connection: close\r\n",
          "\r\n",
          body
        )
      ensure
        client.close
      end
    rescue IOError, Errno::ECONNRESET, Errno::EPIPE
      nil
    end
    servers << [server, thread]
    "http://127.0.0.1:#{server.addr[1]}/page.md"
  end

  it 'fails with a clear error when charset-less content is not valid UTF-8' do
    url = serve('text/markdown', "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY))
    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, "convert_urls: true\n")

    _stdout, stderr, status = run_cli('transform', '--url', url, '--config', config_file)

    expect(status.exitstatus).to eq(1)
    expect(stderr).to include("Content from #{url} is not valid UTF-8 and declares no charset")
  end

  it 'converts .html URLs in charset-less content that is valid UTF-8' do
    url = serve('text/markdown', "# Page\n\nCafé https://e.com/a.html and “https://e.com/b.html”.\n")
    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, "convert_urls: true\n")

    stdout, _stderr, status = run_cli('transform', '--url', url, '--config', config_file)

    expect(status.exitstatus).to eq(0)
    expect(stdout).to include('https://e.com/a.md', 'https://e.com/b.md')
  end

  it 'converts .html URLs in content served with a declared charset' do
    url = serve(
      'text/markdown; charset=iso-8859-1',
      "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
    )
    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, "convert_urls: true\n")

    stdout, _stderr, status = run_cli('transform', '--url', url, '--config', config_file)

    expect(status.exitstatus).to eq(0)
    expect(stdout).to include('https://e.com/a.md', 'Café')
  end
end
