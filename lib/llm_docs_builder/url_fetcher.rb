# frozen_string_literal: true

require 'net/http'
require 'uri'

module LlmDocsBuilder
  # Lightweight HTTP client for fetching remote documentation pages.
  #
  # Provides common functionality needed by multiple commands (transform, compare)
  # including strict scheme validation, redirect handling and sensible timeouts.
  class UrlFetcher
    # Default user agent string for HTTP requests
    DEFAULT_USER_AGENT = 'llm-docs-builder/1.0 (+https://github.com/mensfeld/llm-docs-builder)'

    # Maximum number of redirects to follow
    MAX_REDIRECTS = 10

    # Initialize a new URL fetcher
    #
    # @param user_agent [String] HTTP user agent header value
    # @param verbose [Boolean] enable redirect logging
    # @param output [IO] IO stream used for redirect logging
    # @param validate_encoding [Boolean] raise when the body cannot be decoded with its declared
    #   charset, or is not valid UTF-8 when neither the response nor, for HTML, its meta tags
    #   declare one
    def initialize(user_agent: DEFAULT_USER_AGENT, verbose: false, output: $stdout, validate_encoding: false)
      @user_agent = user_agent
      @verbose = verbose
      @output = output
      @validate_encoding = validate_encoding
    end

    # Fetch remote URL content while following redirects.
    #
    # @param url_string [String] URL to fetch
    # @param redirect_count [Integer] current redirect depth (internal use)
    # @return [String] response body, tagged with the charset the response declares, or for HTML
    #   its meta tags declare, when it is known
    # @raise [Errors::GenerationError] on invalid URLs, network failures, redirect loops or a
    #   success response without a body; with validate_encoding, also on a body that cannot be
    #   decoded with its declared charset
    def fetch(url_string, redirect_count = 0)
      if redirect_count >= MAX_REDIRECTS
        raise(
          Errors::GenerationError,
          "Too many redirects (#{MAX_REDIRECTS}) when fetching #{url_string}"
        )
      end

      uri = validate_and_parse_url(url_string)

      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == 'https'
      http.open_timeout = 10
      http.read_timeout = 30

      request = Net::HTTP::Get.new(uri.request_uri)
      request['User-Agent'] = @user_agent

      response = http.request(request)

      case response
      when Net::HTTPSuccess
        body_with_declared_encoding(response, url_string)
      when Net::HTTPRedirection
        redirect_url = absolute_redirect_url(uri, response['location'])
        log_redirect(redirect_url)
        fetch(redirect_url, redirect_count + 1)
      else
        raise(
          Errors::GenerationError,
          "Failed to fetch #{url_string}: #{response.code} #{response.message}"
        )
      end
    rescue Errors::GenerationError
      raise
    rescue StandardError => e
      raise(
        Errors::GenerationError,
        "Error fetching #{url_string}: #{e.message}"
      )
    end

    private

    # The HTML spec prescans only the first 1024 bytes of a page for a meta charset declaration
    META_PRESCAN_BYTES = 1024
    private_constant :META_PRESCAN_BYTES

    # Media types whose bodies can declare a charset in a meta tag
    HTML_MEDIA_TYPES = %w[text/html application/xhtml+xml].freeze
    private_constant :HTML_MEDIA_TYPES

    # Matches an HTML comment, including one left unclosed at the end of the prescan
    HTML_COMMENT_PATTERN = /<!--.*?(?:-->|\z)/m
    private_constant :HTML_COMMENT_PATTERN

    # Matches a meta tag closed inside the window; the HTML prescan aborts at the end of input,
    # so a tag cut by the window must not match. The body excludes < so a run of <meta prefixes
    # cannot each scan to the window end (CodeQL polynomial-regex alert)
    META_TAG_PATTERN = %r{<meta[\s/][^><]*>}i
    private_constant :META_TAG_PATTERN

    # Matches a charset attribute or parameter and captures its value without quotes or
    # delimiters. The quote and its whitespace form one optional group: two adjacent \s* would
    # let a whitespace run split many ways (CodeQL polynomial-regex alert)
    META_CHARSET_PATTERN = %r{[\s/;"']charset\s*=\s*(?:["']\s*)?([^\s"'>/;]+)}i
    private_constant :META_CHARSET_PATTERN

    # Matches a content attribute on a meta tag
    META_CONTENT_ATTRIBUTE_PATTERN = /\scontent\s*=/i
    private_constant :META_CONTENT_ATTRIBUTE_PATTERN

    # Matches an http-equiv attribute declaring the Content-Type header; the quote group keeps
    # whitespace runs unambiguously split (CodeQL polynomial-regex alert)
    META_HTTP_EQUIV_CONTENT_TYPE_PATTERN = /http-equiv\s*=\s*(?:["']\s*)?content-type/i
    private_constant :META_HTTP_EQUIV_CONTENT_TYPE_PATTERN

    # Validate and parse URL string
    #
    # @param url_string [String] URL to validate
    # @return [URI::HTTP, URI::HTTPS] parsed URI
    # @raise [Errors::GenerationError] if URL is invalid or unsupported
    def validate_and_parse_url(url_string)
      uri = URI.parse(url_string)

      unless %w[http https].include?(uri.scheme&.downcase)
        raise(
          Errors::GenerationError,
          "Unsupported URL scheme: #{uri.scheme || 'none'} (only http/https allowed)"
        )
      end

      if uri.host.nil? || uri.host.empty?
        raise(
          Errors::GenerationError,
          "Invalid URL: missing host in #{url_string}"
        )
      end

      uri
    rescue URI::InvalidURIError => e
      raise(
        Errors::GenerationError,
        "Invalid URL format: #{e.message}"
      )
    end

    # Convert redirect location to absolute URL
    #
    # @param base_uri [URI] base URI
    # @param location [String] redirect location
    # @return [String] absolute redirect URL
    # @raise [Errors::GenerationError] if location is invalid
    def absolute_redirect_url(base_uri, location)
      if location.nil? || location.empty?
        raise(
          Errors::GenerationError,
          "Redirect missing location header for #{base_uri}"
        )
      end

      URI.join(base_uri, location).to_s
    rescue URI::InvalidURIError => e
      raise(
        Errors::GenerationError,
        "Invalid redirect URL from #{base_uri}: #{e.message}"
      )
    end

    # Log redirect if verbose mode enabled
    #
    # @param url [String] redirect URL
    # @return [void]
    def log_redirect(url)
      return unless @verbose

      @output.puts("  Redirecting to #{url}...")
    end

    # Tag the body with the charset the response declares, or for HTML its meta tags declare;
    # Net::HTTP returns the body BINARY
    #
    # @param response [Net::HTTPSuccess] successful response
    # @param url_string [String] URL the body was fetched from
    # @return [String] body, tagged with the declared encoding when its name is known
    # @raise [Errors::GenerationError] when the response has no body, or when validate_encoding
    #   is set and the body cannot be decoded with its declared charset, or is not valid UTF-8
    #   and no usable charset is declared
    def body_with_declared_encoding(response, url_string)
      body = response.body
      if body.nil?
        raise(
          Errors::GenerationError,
          "Response from #{url_string} has no body"
        )
      end

      charset = declared_charset(response)
      encoding = charset ? usable_encoding(charset) : nil

      unless encoding
        # a declared but unusable header charset must not change how a body that reads as
        # UTF-8 decodes; the meta charset is tried only when the UTF-8 fallback cannot take it
        meta = meta_charset(response, body) if charset.nil? || !utf8_body?(body)
        meta_encoding = meta ? usable_encoding(meta) : nil
        # the header charset names the cause when both are declared and neither is usable
        charset = meta if meta_encoding || charset.nil?
        encoding = meta_encoding
      end

      if encoding
        body.force_encoding(encoding)
        return body unless @validate_encoding
        return body if decodable?(body)

        raise(
          Errors::GenerationError,
          "Content from #{url_string} is not valid #{charset}"
        )
      end

      return body unless @validate_encoding

      # an empty or unusable charset falls through to the UTF-8 check, which names the cause
      validate_untagged_body(body, charset, url_string)
    end

    # Read the charset the Content-Type header declares; RFC 9110 parameter names are case-insensitive, a
    # parameter without "=" declares an empty charset and a repeated parameter keeps its last value
    #
    # @param response [Net::HTTPSuccess] successful response
    # @return [String, nil] declared charset name, nil when the header declares none
    def declared_charset(response)
      # Net::HTTP's own type_params raises NoMethodError for a parameter without "=", so the
      # header is split here
      params = response['content-type'].to_s.split(';')
      params.shift
      charset = params.map { |param| param.partition('=') }
                      .reverse
                      .find { |name, _, _| name.strip.casecmp?('charset') }
                      &.last
                      &.strip
      # RFC 9110 allows a quoted-string parameter value and Net::HTTP keeps its quotes
      return charset unless charset&.start_with?('"') && charset.end_with?('"') && charset.length > 1

      charset[1..-2]
    end

    # Whether the BINARY body reads as valid UTF-8, the fallback the pipeline applies to it
    #
    # @param body [String] response body, BINARY
    # @return [Boolean] true when the body is valid UTF-8
    def utf8_body?(body)
      body.dup.force_encoding(Encoding::UTF_8).valid_encoding?
    end

    # The pipeline reads an untagged body as UTF-8; fail here, where the URL is known
    #
    # @param body [String] response body, BINARY
    # @param charset [String, nil] declared charset name, nil when none was declared
    # @param url_string [String] URL the body was fetched from
    # @return [String] the body when it is valid UTF-8
    # @raise [Errors::GenerationError] when the body is not valid UTF-8
    def validate_untagged_body(body, charset, url_string)
      return body if utf8_body?(body)

      if charset.nil?
        raise(
          Errors::GenerationError,
          "Content from #{url_string} is not valid UTF-8 and declares no charset"
        )
      elsif charset.empty?
        raise(
          Errors::GenerationError,
          "Content from #{url_string} is not valid UTF-8 and declares an empty charset"
        )
      else
        raise(
          Errors::GenerationError,
          "Content from #{url_string} is not valid UTF-8 and declares an unsupported charset #{charset}"
        )
      end
    end

    # Read the charset an HTML page declares in its meta tags; the body arrives BINARY, so scan
    # it as bytes. Mirrors the HTML prescan: only the first bytes, comments skipped, first
    # declaration wins. A charset inside a content attribute only counts on an http-equiv tag.
    #
    # @param response [Net::HTTPSuccess] successful response
    # @param body [String] response body, BINARY
    # @return [String, nil] declared charset name, a non-ASCII-compatible one reported as
    #   UTF-8; nil when the media type is not HTML or no meta tag declares one
    def meta_charset(response, body)
      return nil unless HTML_MEDIA_TYPES.include?(response.content_type&.downcase)

      prefix = body.byteslice(0, META_PRESCAN_BYTES).gsub(HTML_COMMENT_PATTERN, '')
      prefix.scan(META_TAG_PATTERN).each do |tag|
        charset = tag[META_CHARSET_PATTERN, 1]
        next unless charset
        next if tag[META_CONTENT_ATTRIBUTE_PATTERN] && !tag[META_HTTP_EQUIV_CONTENT_TYPE_PATTERN]

        # the ASCII prescan found the tag, so the body is ASCII-compatible; a meta charset that
        # is not (UTF-16/32) is always wrong and the HTML spec decodes such a page as UTF-8
        encoding = usable_encoding(charset)
        return Encoding::UTF_8.name if encoding && !encoding.ascii_compatible?

        return charset
      end

      nil
    end

    # Resolve a charset name; the pipeline decodes the body with it to UTF-8, so Ruby must know it and be able to
    # convert it (dummy encodings like UTF-7 and converter-less ones like Windows-1258 cannot decode content)
    #
    # @param charset [String] charset name declared by the response or its meta tags
    # @return [Encoding, nil] the encoding, nil when the name is unknown, names no encoding
    #   (`internal`), is dummy or has no UTF-8 converter
    def usable_encoding(charset)
      encoding = Encoding.find(charset)
      # Encoding.find returns nil for the special name "internal"
      return nil unless encoding
      return nil if encoding.dummy?
      return encoding if encoding == Encoding::UTF_8 # the decode target, needs no converter

      Encoding::Converter.new(encoding, Encoding::UTF_8)
      encoding
    rescue ArgumentError, Encoding::ConverterNotFoundError
      # Encoding.find raises ArgumentError for names Ruby does not know, Converter.new for
      # names it knows but has no UTF-8 converter for
      nil
    end

    # Whether the tagged body can be decoded to UTF-8, as the pipeline does; valid_encoding? accepts bytes
    # undefined in single-byte encodings (0x9D in Windows-1252); encode skips validation for a body tagged UTF-8
    #
    # @param body [String] body tagged with its declared encoding
    # @return [Boolean] true when the body decodes cleanly
    def decodable?(body)
      return false unless body.valid_encoding?

      body.encode(Encoding::UTF_8)
      true
    rescue Encoding::InvalidByteSequenceError, Encoding::UndefinedConversionError
      false
    end
  end
end
