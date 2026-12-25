# frozen_string_literal: true

require 'socket'

# `--url` fetches over real HTTP: Net::HTTP hands the body over BINARY. `transform` reads a
# charset-less body as UTF-8 and rejects what it cannot decode; `compare` only counts bytes.
RSpec.describe 'content encoding over --url' do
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

  # Serve one fixed response on a loopback port, to any number of requests, and return its URL;
  # content_type may be an array to send one Content-Type header line per entry
  def serve(content_type, body, status: '200 OK')
    server = TCPServer.new('127.0.0.1', 0)
    thread = Thread.new do
      loop do
        client = server.accept
        begin
          loop do
            line = client.gets
            break if line.nil? || line.strip.empty?
          end
          headers = ["HTTP/1.1 #{status}\r\n"]
          Array(content_type).each { |type| headers << "Content-Type: #{type}\r\n" }
          headers << "Content-Length: #{body.bytesize}\r\n" if body
          client.print(*headers, "Connection: close\r\n", "\r\n", body.to_s)
        ensure
          client.close
        end
      end
    rescue IOError, Errno::ECONNRESET, Errno::EPIPE
      nil
    end
    servers << [server, thread]
    "http://127.0.0.1:#{server.addr[1]}/page.md"
  end

  def transform_config
    config_file = File.join(temp_dir, 'config.yml')
    File.write(config_file, "convert_urls: true\n")
    config_file
  end

  context 'transform' do
    it 'fails with a clear error when charset-less content is not valid UTF-8' do
      url = serve('text/markdown', "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY))

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include("Content from #{url} is not valid UTF-8 and declares no charset")
    end

    it 'fails with a clear error naming the declared charset that cannot decode the body' do
      url = serve(
        'text/markdown; charset=utf-8',
        "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include("Content from #{url} is not valid utf-8")
    end

    it 'fails with a clear error when the declared charset does not define a byte in the body' do
      url = serve(
        'text/markdown; charset=windows-1252',
        "# Page\n\n\xE2\x80\x9D https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include("Content from #{url} is not valid windows-1252")
    end

    it 'converts .html URLs in charset-less content that is valid UTF-8' do
      url = serve('text/markdown', "# Page\n\nCafé https://e.com/a.html and “https://e.com/b.html”.\n")

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'https://e.com/b.md')
    end

    it 'converts .html URLs in content served with a declared charset' do
      url = serve(
        'text/markdown; charset=iso-8859-1',
        "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
    end

    it 'converts .html URLs in content served with a quoted charset' do
      url = serve(
        'text/markdown; charset="iso-8859-1"',
        "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
    end

    it 'converts .html URLs in content served with an uppercase charset parameter name' do
      url = serve(
        'text/markdown; CHARSET=iso-8859-1',
        "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
    end

    it 'converts .html URLs in content served with a mixed-case quoted charset parameter name' do
      url = serve(
        'text/markdown; Charset="iso-8859-1"',
        "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
    end

    it 'decodes content that is valid UTF-8 as the charset its uppercase parameter name declares' do
      url = serve(
        'text/markdown; CHARSET=iso-8859-1',
        "# Page\n\nCafé https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      # the bytes are UTF-8 for "Café" but declared Latin-1, so they decode as "CafÃ©"
      expect(stdout).to include('CafÃ©')
    end

    it 'fails with a clear error naming the unquoted charset when a quoted charset cannot decode the body' do
      url = serve(
        'text/markdown; charset="utf-8"',
        "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include("Content from #{url} is not valid utf-8")
    end

    it 'converts .html URLs in content served with a charset Ruby cannot convert' do
      url = serve('text/markdown; charset=windows-1258', "# Page\n\nSee https://e.com/a.html\n")

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md')
    end

    it 'converts .html URLs in an HTML page declaring its charset in a meta tag' do
      url = serve(
        'text/html',
        "<html><head><meta charset=\"iso-8859-1\"></head><body><p>Caf\xe9 " \
        '<a href="https://e.com/a.html">a</a></p></body></html>'.dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
    end

    it 'converts .html URLs in an HTML page declaring its charset in a meta http-equiv tag' do
      url = serve(
        'text/html',
        '<html><head><meta http-equiv="Content-Type" content="text/html; charset=iso-8859-1">' \
        "<p>Caf\xe9 <a href=\"https://e.com/a.html\">a</a></p></html>".dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
    end

    it 'fails with a clear error when the meta charset cannot decode the body' do
      url = serve(
        'text/html',
        "<html><head><meta charset=\"utf-7\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include("Content from #{url} is not valid UTF-8 and declares an unsupported charset utf-7")
      expect(stderr).not_to include('Unexpected error')
    end

    it 'fails with a clear error naming the unknown declared charset' do
      url = serve(
        'text/markdown; charset=bogus-charset',
        "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include(
        "Content from #{url} is not valid UTF-8 and declares an unsupported charset bogus-charset"
      )
      expect(stderr).not_to include('Unexpected error')
    end

    it 'fails with a clear error naming the dummy charset declared with an uppercase parameter name' do
      url = serve(
        'text/markdown; CHARSET=utf-7',
        "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include(
        "Content from #{url} is not valid UTF-8 and declares an unsupported charset utf-7"
      )
      expect(stderr).not_to include('Unexpected error')
    end

    it 'fails with a clear error naming the unconvertible charset declared with an uppercase parameter name' do
      url = serve(
        'text/markdown; CHARSET=windows-1258',
        "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include(
        "Content from #{url} is not valid UTF-8 and declares an unsupported charset windows-1258"
      )
      expect(stderr).not_to include('Unexpected error')
    end

    it 'fails with a clear error when the declared charset is empty' do
      url = serve(
        'text/markdown; charset=',
        "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include("Content from #{url} is not valid UTF-8 and declares an empty charset")
      expect(stderr).not_to include('Unexpected error')
    end

    it 'fails with a clear error when the declared quoted charset is empty' do
      url = serve(
        'text/markdown; charset=""',
        "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include("Content from #{url} is not valid UTF-8 and declares an empty charset")
      expect(stderr).not_to include('Unexpected error')
    end

    it 'converts .html URLs in an HTML page whose empty header charset leaves the meta tag to declare it' do
      url = serve(
        'text/html; charset=',
        "<html><head><meta charset=\"iso-8859-1\"></head><body><p>Caf\xe9 " \
        '<a href="https://e.com/a.html">a</a></p></body></html>'.dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
    end

    it 'converts .html URLs in an HTML page whose internal header charset leaves the meta tag to declare it' do
      url = serve(
        'text/html; charset=internal',
        "<html><head><meta charset=\"iso-8859-1\"></head><body><p>Caf\xe9 " \
        '<a href="https://e.com/a.html">a</a></p></body></html>'.dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
    end

    it 'converts .html URLs in an HTML page whose valueless header charset leaves the meta tag to declare it' do
      url = serve(
        'text/html; charset',
        "<html><head><meta charset=\"iso-8859-1\"></head><body><p>Caf\xe9 " \
        '<a href="https://e.com/a.html">a</a></p></body></html>'.dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
    end

    it 'converts .html URLs in a valid UTF-8 page whose unusable header charset meets a stale meta tag' do
      url = serve(
        'text/html; charset=utf8',
        '<html><head><meta charset="iso-8859-1"></head><body><p>Café ' \
        '<a href="https://e.com/a.html">a</a></p></body></html>'.dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
      expect(stdout).not_to include('CafÃ©')
    end

    it 'converts .html URLs in content whose header repeats the charset parameter and the last one decodes the body' do
      url = serve(
        'text/markdown; charset=iso-8859-1; charset=utf-8',
        "# Page\n\nCafé https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
      expect(stdout).not_to include('CafÃ©')
    end

    it 'converts .html URLs in content served with the Content-Type header sent twice' do
      url = serve(
        ['text/markdown; charset=iso-8859-1', 'text/markdown; charset=utf-8'],
        "# Page\n\nCafé https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
      expect(stdout).not_to include('CafÃ©')
    end

    it 'fails with a clear error naming the internal meta charset when the header declares none' do
      url = serve(
        'text/html',
        "<html><head><meta charset=\"internal\"></head><body><p>Caf\xe9 <a href=\"https://e.com/a.html\">a</a></p></body></html>".dup
          .force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include(
        "Content from #{url} is not valid UTF-8 and declares an unsupported charset internal"
      )
      expect(stderr).not_to include('Unexpected error')
    end

    it 'fails with a clear error naming the internal header charset when no meta tag declares one' do
      url = serve(
        'text/html; charset=internal',
        "<html><head><p>Caf\xe9 <a href=\"https://e.com/a.html\">a</a></p></html>".dup
          .force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include(
        "Content from #{url} is not valid UTF-8 and declares an unsupported charset internal"
      )
      expect(stderr).not_to include('Unexpected error')
    end

    it 'fails with a clear error when the charset parameter has no value and no meta tag declares one' do
      url = serve(
        'text/markdown; charset',
        "# Page\n\nCaf\xe9 https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include("Content from #{url} is not valid UTF-8 and declares an empty charset")
      expect(stderr).not_to include('Unexpected error')
    end

    it 'fails with a clear error when the response has no body' do
      url = serve(nil, nil, status: '204 No Content')

      _stdout, stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include("Response from #{url} has no body")
      expect(stderr).not_to include('Unexpected error')
    end

    it 'converts .html URLs in content served with an unknown charset when the body is valid UTF-8' do
      url = serve(
        'text/markdown; charset=bogus-charset',
        "# Page\n\nCafé https://e.com/a.html\n".dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('transform', '--url', url, '--config', transform_config)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include('https://e.com/a.md', 'Café')
    end
  end

  context 'compare' do
    it 'reports on charset-less content that is not valid UTF-8' do
      url = serve('text/markdown', "# Page\n\nCaf\xe9 page\n".dup.force_encoding(Encoding::BINARY))

      _stdout, stderr, status = run_cli('compare', '--url', url)

      expect(status.exitstatus).to eq(0)
      expect(stderr).to be_empty
    end

    it 'reports on content served with a quoted charset' do
      url = serve('text/markdown; charset="utf-8"', "# Page\n\nCafé page\n")

      _stdout, stderr, status = run_cli('compare', '--url', url)

      expect(status.exitstatus).to eq(0)
      expect(stderr).to be_empty
    end

    it 'reports on content served with an uppercase charset parameter name' do
      url = serve(
        'text/markdown; CHARSET=iso-8859-1',
        "# Page\n\nCaf\xe9 page\n".dup.force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('compare', '--url', url)

      expect(status.exitstatus).to eq(0)
      expect(stderr).to be_empty
    end

    it 'estimates tokens from the last charset when the header repeats the charset parameter' do
      url = serve(
        'text/markdown; charset=iso-8859-1; charset=utf-8',
        "# Żółw gęsty jąka źdźbło na fuksji.\n".dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('compare', '--url', url)

      expect(status.exitstatus).to eq(0)
      # the last charset wins and decodes the body, so the 36 characters count, not the 44 bytes
      expect(stdout).to include('(~9 tokens)')
    end

    it 'estimates tokens from the decoded text for a response declaring UTF-8 with an uppercase parameter name' do
      url = serve(
        'text/markdown; CHARSET=utf-8',
        '<html><head><meta charset="utf-8"></head><body><p>Żółw gęsty jąka źdźbło na fuksji</p></body></html>'
          .dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('compare', '--url', url)

      expect(status.exitstatus).to eq(0)
      # 100 characters, not the 108 raw bytes a BINARY body would count
      expect(stdout).to include('(~25 tokens)')
    end

    it 'reports on content served with an unknown charset' do
      url = serve(
        'text/markdown; charset=bogus-charset',
        "# Page\n\nCaf\xe9 page\n".dup.force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('compare', '--url', url)

      expect(status.exitstatus).to eq(0)
      expect(stderr).to be_empty
    end

    it 'reports on an HTML page declaring its charset in a meta tag' do
      url = serve(
        'text/html',
        "<html><head><meta charset=\"iso-8859-1\"></head><body><p>Caf\xe9 page</p></body></html>".dup
                                                             .force_encoding(Encoding::BINARY)
      )

      _stdout, stderr, status = run_cli('compare', '--url', url)

      expect(status.exitstatus).to eq(0)
      expect(stderr).to be_empty
    end

    it 'estimates tokens from the decoded text for an HTML page declaring a UTF-8 meta charset' do
      url = serve(
        'text/html',
        '<html><head><meta charset="utf-8"></head><body><p>Żółw gęsty jąka źdźbło na fuksji</p></body></html>'
          .dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('compare', '--url', url)

      expect(status.exitstatus).to eq(0)
      # 100 characters, not the 108 raw bytes a BINARY body would count
      expect(stdout).to include('(~25 tokens)')
    end

    it 'estimates tokens from the raw bytes for an HTML page whose unusable header charset meets a valid UTF-8 body' do
      url = serve(
        'text/html; charset=',
        '<html><head><meta charset="utf-8"></head><body><p>Żółw gęsty jąka źdźbło na fuksji</p></body></html>'
          .dup.force_encoding(Encoding::BINARY)
      )

      stdout, _stderr, status = run_cli('compare', '--url', url)

      expect(status.exitstatus).to eq(0)
      # the body reads as UTF-8, so the unusable header charset never defers to the meta tag
      # and the raw 108 bytes are counted, not the 100 characters a tagged body would give
      expect(stdout).to include('(~27 tokens)')
    end

    it 'fails with a clear error when the response has no body' do
      url = serve(nil, nil, status: '204 No Content')

      _stdout, stderr, status = run_cli('compare', '--url', url)

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include("Response from #{url} has no body")
      expect(stderr).not_to include('Unexpected error')
    end
  end
end
