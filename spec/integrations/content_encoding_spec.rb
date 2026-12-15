# frozen_string_literal: true

# Net::HTTP returns a BINARY body when the response declares no charset, and `transform --url`
# passes it to the pipeline through the `content:` option; the transformers' regexes are UTF-8.
RSpec.describe 'content encoding at the pipeline entry' do
  it 'converts .html URLs in BINARY markdown with non-ASCII bytes' do
    content = %(# Page\n\nRead “https://e.com/a.html” and café https://e.com/b.html.\n)
              .dup.force_encoding(Encoding::BINARY)
    result = LlmDocsBuilder.transform_markdown(nil, content: content, convert_urls: true)

    expect(result).to include('https://e.com/a.md', 'https://e.com/b.md')
    expect(result).not_to include('.html')
  end

  it 'converts .html URLs in ISO-8859-1 markdown' do
    content = "# Page\n\nCafé https://e.com/a.html.\n".encode(Encoding::ISO_8859_1)
    result = LlmDocsBuilder.transform_markdown(nil, content: content, convert_urls: true)

    expect(result).to include('https://e.com/a.md')
    expect(result).not_to include('.html')
  end

  it 'raises ArgumentError for BINARY markdown that is not valid UTF-8' do
    content = "# Page\n\nSee https://e.com/a.html \xC3\x28\n".dup.force_encoding(Encoding::BINARY)

    expect { LlmDocsBuilder.transform_markdown(nil, content: content, convert_urls: true) }
      .to raise_error(ArgumentError)
  end
end
