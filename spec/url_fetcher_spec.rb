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

    it 'keeps the body BINARY when the declared charset is a dummy encoding' do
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
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::BINARY)
    end

    it 'keeps the body BINARY when the declared dummy charset has a UTF-8 converter' do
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
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::BINARY)
    end

    it 'keeps the body BINARY when Ruby has no UTF-8 converter for the declared charset' do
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
      result = fetcher.fetch('https://example.com/page.md')

      expect(result.encoding).to eq(Encoding::BINARY)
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
