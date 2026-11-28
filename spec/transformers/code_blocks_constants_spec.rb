# frozen_string_literal: true

RSpec.describe LlmDocsBuilder::Transformers::CodeBlocks do
  # The older regex constants now carry the repo's _PATTERN suffix. The constants are private;
  # const_get/const_defined? read their visibility without loosening it.
  {
    FENCE_OPENING: :FENCE_OPENING_PATTERN,
    BLOCKQUOTE_PREFIX: :BLOCKQUOTE_PREFIX_PATTERN,
    LIST_ITEM: :LIST_ITEM_PATTERN,
    INLINE_CODE: :INLINE_CODE_PATTERN,
    CODE_PLACEHOLDER: :CODE_PLACEHOLDER_PATTERN
  }.each do |old_name, new_name|
    it "defines #{new_name} and no longer defines #{old_name}" do
      expect(described_class.const_defined?(new_name, false)).to be(true)
      expect(described_class.const_defined?(old_name, false)).to be(false)
    end
  end

  it 'keeps the renamed patterns matching what they matched before' do
    expect(described_class.const_get(:FENCE_OPENING_PATTERN)).to match('  ```ruby')
    expect(described_class.const_get(:FENCE_OPENING_PATTERN)).not_to match('text')

    expect(described_class.const_get(:BLOCKQUOTE_PREFIX_PATTERN)).to match('> quoted')

    list_item = described_class.const_get(:LIST_ITEM_PATTERN)
    expect(list_item).to match('- item')
    expect(list_item).to match('1. item')
    expect(list_item).not_to match('text')

    expect(described_class.const_get(:INLINE_CODE_PATTERN)).to match('`code`')

    placeholder = described_class.const_get(:CODE_PLACEHOLDER_PATTERN)
    expect(placeholder).to match("\u00001\u0000")
    expect(placeholder).to match("\u0000123b\u0000")
  end
end
