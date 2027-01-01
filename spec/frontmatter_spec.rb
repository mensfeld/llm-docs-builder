# frozen_string_literal: true

RSpec.describe LlmDocsBuilder::Frontmatter do
  describe '#body' do
    it 'drops an empty block' do
      expect(described_class.new("---\n---\nbody\n").body).to eq("\nbody\n")
    end

    it 'drops a block whose keys it reads' do
      expect(described_class.new("---\ntitle: T\n---\nbody\n").body).to eq("\nbody\n")
    end

    it 'keeps a block whose keys it does not read' do
      expect(described_class.new("---\njust text\n---\nbody\n").body).to eq("---\njust text\n---\nbody\n")
    end
  end
end
