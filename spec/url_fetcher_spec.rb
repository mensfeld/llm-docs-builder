# frozen_string_literal: true

require 'llm_docs_builder/url_fetcher'

RSpec.describe LlmDocsBuilder::UrlFetcher do
  let(:user_agent) { 'Test-Agent/1.0' }

  describe '#fetch' do
    it 'configures HTTP client with SSL for HTTPS URLs' do
      http = instance_double(Net::HTTP)
      expect(Net::HTTP).to receive(:new).with('example.com', 443).and_return(http)
      expect(http).to receive(:use_ssl=).with(true)
      expect(http).to receive(:open_timeout=).with(10)
      expect(http).to receive(:read_timeout=).with(30)

      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      allow(response).to receive(:body).and_return('fetched content')
      expect(http).to receive(:request) do |request|
        expect(request['User-Agent']).to eq(user_agent)
        response
      end

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/path')
      expect(result).to eq('fetched content')
    end

    it 'tags the body with the charset the response declares' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=iso-8859-1')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
      expect(result.encode(Encoding::UTF_8)).to eq('Café https://e.com/a.html')
    end

    it 'tags the body with the quoted charset the response declares' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset="iso-8859-1"')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
      expect(result.encode(Encoding::UTF_8)).to eq('Café https://e.com/a.html')
    end

    it 'tags the body with the charset declared with an uppercase parameter name' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; CHARSET=iso-8859-1')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
      expect(result.encode(Encoding::UTF_8)).to eq('Café https://e.com/a.html')
    end

    it 'tags the body with the charset declared with a mixed-case quoted parameter name' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; Charset="iso-8859-1"')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
      expect(result.encode(Encoding::UTF_8)).to eq('Café https://e.com/a.html')
    end

    it 'tags the body with the charset the header declares with spaces around the equals sign' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset = iso-8859-1')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'reads the charset when another header parameter has no value' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=iso-8859-1; foo')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'tags the body with the quoted UTF-8 charset when the body is valid UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = 'Café https://e.com/a.html'.dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset="utf-8"')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::UTF_8)
      expect(result).to eq('Café https://e.com/a.html')
    end

    it 'keeps the body BINARY when the declared charset name is unknown' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=not-a-charset')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::BINARY)
    end

    it 'keeps the body BINARY when the quoted charset name is unknown' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset="not-a-charset"')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::BINARY)
    end

    it 'keeps the body BINARY when only the leading charset quote is present' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # trimming a leading quote alone would leave the known name iso-8859-1
      body = "Caf\xe9".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset="iso-8859-15')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::BINARY)
    end

    it 'keeps the body BINARY when only the trailing charset quote is present' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # trimming a trailing quote alone would leave the known name utf-8
      body = "Caf\xe9".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=Xutf-8"')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::BINARY)
    end

    it 'keeps the body BINARY when the quoted charset is empty' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=""')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::BINARY)
    end

    it 'tags the body with the charset declared in an HTML meta charset tag' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta charset="iso-8859-1"></head>' \
             "<body>Caf\xe9</body></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
      expect(result.encode(Encoding::UTF_8)).to eq(
        '<html><head><meta charset="iso-8859-1"></head><body>Café</body></html>'
      )
    end

    it 'tags the body with the unquoted charset declared in an HTML meta charset tag' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=iso-8859-1><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'tags the body with the single-quoted charset declared in an HTML meta charset tag' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset='iso-8859-1'><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'tags the body with the charset declared in an uppercase HTML meta charset tag' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><META CHARSET=\"iso-8859-1\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'tags the body with the charset declared with spaces around the equals sign' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta charset = "iso-8859-1">' \
             "<p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'tags the body with the charset declared with a lone leading quote' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # the closing quote is missing: the > ends the value, the stray quote must not pollute the name
      body = "<html><head><meta charset=\"iso-8859-1><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'tags the body with the charset declared in a self-closing meta tag' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=iso-8859-1/><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'tags the body with the charset declared in an HTML meta http-equiv Content-Type tag' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta http-equiv="Content-Type" content="text/html; charset=iso-8859-1">' \
             "<p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'tags the body with the charset declared before the http-equiv attribute' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta content="text/html; charset=iso-8859-1" http-equiv="Content-Type">' \
             "<p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'ignores a charset inside the content attribute of a meta tag without http-equiv' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta name="description" content="charset=iso-8859-1">' \
             "<p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid UTF-8 and declares no charset'
      )
    end

    it 'ignores a meta charset inside an HTML comment' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><!-- <meta charset="iso-8859-1"> -->' \
             "<p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid UTF-8 and declares no charset'
      )
    end

    it 'ignores a meta charset past the first 1024 bytes' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "#{'a' * 1_100}<meta charset=\"iso-8859-1\"><p>Caf\xe9>".force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid UTF-8 and declares no charset'
      )
    end

    it 'tags the body with the meta charset when the header declares an empty charset' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"iso-8859-1\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
      expect(result.encode(Encoding::UTF_8)).to eq('<html><head><meta charset="iso-8859-1"><p>Café</p></html>')
    end

    it 'tags the body with the meta charset when the header declares a dummy charset' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"iso-8859-1\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=utf-7')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'tags the body with the meta charset when the header declares the charset internal' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"iso-8859-1\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=internal')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'tags the body with the meta charset when the header charset parameter has no value' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"iso-8859-1\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'keeps the body BINARY when the header declares an empty charset and the body is valid UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta charset="iso-8859-1"><p>Café</p></html>'.dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::BINARY)
      expect(result.dup.force_encoding(Encoding::UTF_8)).to eq(
        '<html><head><meta charset="iso-8859-1"><p>Café</p></html>'
      )
    end

    it 'keeps the body BINARY when the header declares an unknown charset and the body is valid UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # utf8 is a common header value Ruby does not know; the meta charset must not corrupt it
      body = '<html><head><meta charset="iso-8859-1"><p>Café</p></html>'.dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=utf8')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::BINARY)
      expect(result.dup.force_encoding(Encoding::UTF_8)).to eq(
        '<html><head><meta charset="iso-8859-1"><p>Café</p></html>'
      )
    end

    it 'keeps the body BINARY when the header declares the charset internal and the body is valid UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta charset="iso-8859-1"><p>Café</p></html>'.dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=internal')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::BINARY)
    end

    it 'keeps the body BINARY when the header charset parameter has no value and the body is valid UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta charset="iso-8859-1"><p>Café</p></html>'.dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::BINARY)
    end

    it 'keeps the body BINARY when the meta charset does not define a byte in a valid UTF-8 body' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # 0x9D is undefined in Windows-1252; decoding the UTF-8 bytes with the meta charset would fail
      body = '<html><head><meta charset="windows-1252"><p>Café “x”</p></html>'.dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=utf8')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::BINARY)
    end

    it 'uses the last charset when the Content-Type header repeats the charset parameter' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta charset="iso-8859-1"><p>Café</p></html>'.dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=iso-8859-1; charset=utf-8')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::UTF_8)
    end

    it 'uses the last charset when a repeated charset parameter drops an empty declaration' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=; charset=iso-8859-1')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'uses the last charset when a repeated charset parameter drops an unknown declaration' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=not-a-charset; charset=iso-8859-1')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'uses the charset of the last Content-Type header when the header is sent twice' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # Net::HTTP joins the two header fields; the charset of the last one wins
      body = '<html><head><p>Café</p></html>'.dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=iso-8859-1')
      response.add_field('content-type', 'text/html; charset=utf-8')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::UTF_8)
    end

    it 'uses the charset after a quoted parameter value that contains one' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; x="a;charset=utf-8"; charset=iso-8859-1')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'ignores a charset parameter in the media-type position' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'charset=iso-8859-1')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      # the body would decode as ISO-8859-1 if the media-type position were read as a parameter
      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid UTF-8 and declares no charset'
      )
    end

    it 'raises a clear error naming the meta charset when it cannot decode the body' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"utf-8\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=bogus')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid utf-8'
      )
    end

    it 'raises a clear error naming the header charset when it is unusable and no meta tag declares one' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=internal')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid UTF-8 and declares an unsupported charset internal'
      )
    end

    it 'raises a clear error naming the header charset when it and the meta charset are both unusable' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"bogus\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=internal')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid UTF-8 and declares an unsupported charset internal'
      )
    end

    it 'raises a clear error naming the internal meta charset when the header declares none' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"internal\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid UTF-8 and declares an unsupported charset internal'
      )
    end

    it 'prefers the header charset over one declared in an HTML meta tag' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"iso-8859-1\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html; charset=utf-8')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid utf-8'
      )
    end

    it 'raises a clear error when the meta charset is utf-8 and the body is not valid UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"utf-8\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid utf-8'
      )
    end

    it 'raises a clear error when the meta charset does not define a byte in the body' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # every byte is "valid" in a single-byte encoding, but 0x9D is undefined in Windows-1252
      body = "<html><head><meta charset=\"windows-1252\"><p>Caf\x9D</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid windows-1252'
      )
    end

    it 'raises a clear error naming the unsupported meta charset when the body is not valid UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"utf-7\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid UTF-8 and declares an unsupported charset utf-7'
      )
    end

    it 'keeps the body BINARY when the meta charset is unsupported and the body is valid UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta charset="utf-7"><p>Café</p></html>'.dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::BINARY)
    end

    it 'does not scan for a meta charset outside HTML media types' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"iso-8859-1\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares no charset'
      )
    end

    it 'tags the body with the meta charset when validate_encoding is off' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"iso-8859-1\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'reads the meta charset when the Content-Type header uses a mixed-case media type' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"iso-8859-1\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'Text/HTML')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'reads the meta charset on an application/xhtml+xml response' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\"iso-8859-1\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'application/xhtml+xml')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'ignores a meta tag cut by the prescan window' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # the closing > falls past byte 1024 and the value is cut to iso-8859-1: the prescan
      # aborts at the end of input, so a truncated name must not decode the body
      body = "#{'a' * 999}<meta charset=\"iso-8859-15\"><p>Caf\xe9</p>".force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid UTF-8 and declares no charset'
      )
    end

    it 'finds a meta tag closed just inside the prescan window' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "#{'a' * 990}<meta charset=\"iso-8859-1\"><p>Caf\xe9</p>".force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'ignores a meta charset after an unclosed comment' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><!-- build metadata\n<meta charset=\"iso-8859-1\"><p>Caf" \
             "\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid UTF-8 and declares no charset'
      )
    end

    it 'finds a meta charset between two comments' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><!-- a --><meta charset="iso-8859-1"><!-- b --><p>Caf' \
             "\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'decodes a meta charset that is not ASCII-compatible as UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # an ASCII meta tag proves the body is ASCII-compatible, so UTF-16 from meta is always wrong
      body = '<html><head><meta charset="utf-16le"><p>Café</p></html>'.dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::UTF_8)
      expect(result).to eq('<html><head><meta charset="utf-16le"><p>Café</p></html>')
    end

    it 'reads a charset with no space after the semicolon in an http-equiv content value' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta http-equiv="Content-Type" content="text/html;charset=iso-8859-1">' \
             "<p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'reads a charset right after the opening quote of an http-equiv content value' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta http-equiv="Content-Type" content="charset=iso-8859-1">' \
             "<p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'reads an http-equiv attribute without quotes' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta http-equiv=Content-Type content="text/html; charset=iso-8859-1">' \
             "<p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'uses the first meta charset when a page declares two' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta charset="iso-8859-1"><meta charset="utf-8"><p>Caf' \
             "\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'ignores a data-charset attribute' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta name="x" data-charset="iso-8859-1"><p>Caf' \
             "\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid UTF-8 and declares no charset'
      )
    end

    it 'does not treat a data-content attribute as the content attribute' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><meta data-content="charset=iso-8859-1"><p>Caf' \
             "\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'reads a charset with leading whitespace inside the quotes' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "<html><head><meta charset=\" iso-8859-1\"><p>Caf\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'rescans past a tag left unclosed by an inner <' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # the body excludes < so the first tag fails and the real one after it is found;
      # a pattern allowing < would swallow both into one tag and read utf-8<meta as the name
      body = '<html><head><meta charset=utf-8<meta charset="iso-8859-1"><p>Caf' \
             "\xe9</p></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      result = fetcher.fetch('https://example.com/page.html')

      expect(result.encoding).to eq(Encoding::ISO_8859_1)
    end

    it 'ignores a tag whose name only starts with meta' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = '<html><head><metadata charset="iso-8859-1"><p>Caf' \
             "\xe9</p></metadata></html>".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/html')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.html')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.html is not valid UTF-8 and declares no charset'
      )
    end

    it 'raises a clear error when the body is not valid UTF-8 and no charset is declared' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares no charset'
      )
    end

    it 'returns a charset-less body that is valid UTF-8 unchanged' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = 'Café https://e.com/a.html'.dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::BINARY)
      expect(result.dup.force_encoding(Encoding::UTF_8)).to eq('Café https://e.com/a.html')
    end

    it 'raises a clear error naming the charset when the body is invalid in it' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=utf-8')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid utf-8'
      )
    end

    it 'raises a clear error naming the unquoted charset when the body is invalid in a quoted charset' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset="utf-8"')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid utf-8'
      )
    end

    it 'raises a clear error naming the unknown charset when the body is not valid UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=not-a-charset')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares an unsupported charset ' \
        'not-a-charset'
      )
    end

    it 'raises a clear error when the declared charset is empty' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares an empty charset'
      )
    end

    it 'raises a clear error when the charset parameter has no value and the body is not valid UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares an empty charset'
      )
    end

    it 'raises a clear error naming the charset internal when the body is not valid UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=internal')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares an unsupported charset internal'
      )
    end

    it 'raises a clear error when the declared quoted charset is empty' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=""')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares an empty charset'
      )
    end

    it 'raises a clear error naming the charset left unterminated by its leading quote' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset="iso-8859-15')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares an unsupported charset ' \
        '"iso-8859-15'
      )
    end

    it 'keeps the body BINARY when the unknown charset body is valid UTF-8' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = 'Café https://e.com/a.html'.dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=not-a-charset')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::BINARY)
    end

    it 'raises a clear error when the declared charset does not define a byte in the body' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # every byte is "valid" in a single-byte encoding, but 0x9D is undefined in Windows-1252
      body = "Caf\xE2\x80\x9D https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=windows-1252')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid windows-1252'
      )
    end

    it 'raises a clear error when the declared charset is a dummy encoding' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=utf-7')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares an unsupported charset utf-7'
      )
    end

    it 'raises a clear error when the declared dummy charset has a UTF-8 converter' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # unlike UTF-7, UTF-16 does have a UTF-8 converter; only the dummy check rejects it
      body = "Caf\xe9".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=utf-16')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares an unsupported charset utf-16'
      )
    end

    it 'raises a clear error when Ruby has no UTF-8 converter for the declared charset' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # Ruby knows Windows-1258 but cannot convert it to UTF-8, like the dummy UTF-7
      body = "Caf\xE9 https://e.com/a.html".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=windows-1258')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares an unsupported charset ' \
        'windows-1258'
      )
    end

    it 'raises a clear error naming the dummy charset declared with an uppercase parameter name' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; CHARSET=utf-7')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares an unsupported charset utf-7'
      )
    end

    it 'raises a clear error naming the lone-quote charset value' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      # stripping the only quote would leave an empty name: the length guard keeps the quote visible
      body = "Caf\xe9".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset="')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Content from https://example.com/page.md is not valid UTF-8 and declares an unsupported charset "'
      )
    end

    it 'does not validate the body when validate_encoding is off' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      body = "Caf\xe9".dup.force_encoding(Encoding::BINARY)
      response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      response.add_field('content-type', 'text/markdown; charset=utf-8')
      allow(response).to receive(:body).and_return(body)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::UTF_8)
    end

    it 'raises a clear error when the response has no body' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      response = Net::HTTPNoContent.new('1.1', '204', 'No Content')
      allow(response).to receive(:body).and_return(nil)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent, validate_encoding: true)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Response from https://example.com/page.md has no body'
      )
    end

    it 'raises a clear error when the response has no body and validate_encoding is off' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      response = Net::HTTPNoContent.new('1.1', '204', 'No Content')
      allow(response).to receive(:body).and_return(nil)
      allow(http).to receive(:request).and_return(response)

      fetcher = described_class.new(user_agent: user_agent)

      expect do
        fetcher.fetch('https://example.com/page.md')
      end.to raise_error(
        LlmDocsBuilder::Errors::GenerationError,
        'Response from https://example.com/page.md has no body'
      )
    end

    it 'follows redirects and logs when verbose' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      redirect_response = Net::HTTPFound.new('1.1', '302', 'Found')
      allow(redirect_response).to receive(:[]).with('location').and_return('/new-path')
      success_response = Net::HTTPSuccess.new('1.1', '200', 'OK')
      allow(success_response).to receive(:body).and_return('redirected content')

      allow(http).to receive(:request).and_return(redirect_response, success_response)

      output = StringIO.new
      fetcher = described_class.new(user_agent: user_agent, verbose: true, output: output)
      result = fetcher.fetch('https://example.com/old-path')

      expect(result).to eq('redirected content')
      expect(output.string).to include('Redirecting to https://example.com/new-path')
    end

    it 'raises error for non-success HTTP responses' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      error_response = Net::HTTPNotFound.new('1.1', '404', 'Not Found')
      allow(error_response).to receive(:code).and_return('404')
      allow(error_response).to receive(:message).and_return('Not Found')
      allow(http).to receive(:request).and_return(error_response)

      fetcher = described_class.new(user_agent: user_agent)

      expect do
        fetcher.fetch('https://example.com/missing')
      end.to raise_error(LlmDocsBuilder::Errors::GenerationError, /Failed to fetch.*404/)
    end

    it 'wraps network errors in GenerationError' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)
      allow(http).to receive(:request).and_raise(SocketError.new('network unreachable'))

      fetcher = described_class.new(user_agent: user_agent)

      expect do
        fetcher.fetch('https://example.com/path')
      end.to raise_error(LlmDocsBuilder::Errors::GenerationError, /network unreachable/)
    end

    it 'limits redirect depth' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      redirect_response = Net::HTTPFound.new('1.1', '302', 'Found')
      allow(redirect_response).to receive(:[]).with('location').and_return('/loop')
      allow(http).to receive(:request).and_return(*Array.new(described_class::MAX_REDIRECTS + 1, redirect_response))

      fetcher = described_class.new(user_agent: user_agent)

      expect do
        fetcher.fetch('https://example.com/loop')
      end.to raise_error(LlmDocsBuilder::Errors::GenerationError, /Too many redirects/)
    end

    it 'rejects unsupported URL schemes' do
      fetcher = described_class.new(user_agent: user_agent)

      expect do
        fetcher.fetch('ftp://example.com/file')
      end.to raise_error(LlmDocsBuilder::Errors::GenerationError, /Unsupported URL scheme/)
    end

    it 'rejects URLs without host' do
      fetcher = described_class.new(user_agent: user_agent)

      expect do
        fetcher.fetch('https://')
      end.to raise_error(LlmDocsBuilder::Errors::GenerationError, /missing host/)
    end

    it 'rejects invalid redirect targets' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      redirect_response = Net::HTTPFound.new('1.1', '302', 'Found')
      allow(redirect_response).to receive(:[]).with('location').and_return(nil)
      allow(http).to receive(:request).and_return(redirect_response)

      fetcher = described_class.new(user_agent: user_agent)

      expect do
        fetcher.fetch('https://example.com/redirect')
      end.to raise_error(LlmDocsBuilder::Errors::GenerationError, /Redirect missing location/)
    end

    it 'rejects an empty redirect location' do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      redirect_response = Net::HTTPFound.new('1.1', '302', 'Found')
      allow(redirect_response).to receive(:[]).with('location').and_return('')
      allow(http).to receive(:request).and_return(redirect_response)

      fetcher = described_class.new(user_agent: user_agent)

      expect do
        fetcher.fetch('https://example.com/redirect')
      end.to raise_error(LlmDocsBuilder::Errors::GenerationError, /Redirect missing location/)
    end
  end
end
