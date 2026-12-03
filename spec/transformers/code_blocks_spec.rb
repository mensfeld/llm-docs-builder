# frozen_string_literal: true

RSpec.describe LlmDocsBuilder::Transformers::CodeBlocks do
  # The placeholder patterns are private constants, fetched here without loosening their visibility
  let(:code_placeholder) { described_class.const_get(:CODE_PLACEHOLDER_PATTERN) }
  let(:block_placeholder) { described_class.const_get(:CODE_BLOCK_PLACEHOLDER_PATTERN) }
  let(:inline_placeholder) { described_class.const_get(:INLINE_CODE_PLACEHOLDER_PATTERN) }

  describe 'code placeholder patterns' do
    it 'matches a code block placeholder with the general pattern' do
      expect(code_placeholder).to match("\u00000b\u0000")
      expect(code_placeholder).to match("\u0000123b\u0000")
    end

    it 'matches an inline code placeholder with the general pattern' do
      expect(code_placeholder).to match("\u00000\u0000")
    end

    it 'matches only code block placeholders with the block pattern' do
      expect(block_placeholder).to match("\u00000b\u0000")
      expect(block_placeholder).to match("\u0000123b\u0000")
      expect(block_placeholder).not_to match("\u00000\u0000")
    end

    it 'matches only inline code placeholders with the inline pattern' do
      expect(inline_placeholder).to match("\u00007\u0000")
      expect(inline_placeholder).not_to match("\u00007b\u0000")
    end
  end
end
