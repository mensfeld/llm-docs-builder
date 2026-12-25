# frozen_string_literal: true

require 'yaml'

module LlmDocsBuilder
  # Front matter block at the start of a markdown page
  #
  # Reads the top-level `title` and `description` keys of a YAML front matter mapping and gives the content without
  # the block. An empty, comments-only or invalid block is dropped without being read. A block whose YAML is a scalar
  # or a list, or whose opening line a blank line follows, is left in the content.
  #
  # @api private
  class Frontmatter
    # YAML front matter block: an opening `---` line, a body and a closing `---` line
    YAML_PATTERN = /\A---\s*$(.*?)^---\s*$/m

    # TOML front matter block: an opening `+++` line, a body and a closing `+++` line
    TOML_PATTERN = /\A\+\+\+\s*$.*?^\+\+\+\s*$/m

    # A blank line right after the opening `---`, which makes that line a thematic break
    OPEN_BLANK_PATTERN = /\A---[ \t]*\r?\n[ \t]*\r?\n/

    # Plain YAML scalars that mean no value
    NULL_VALUES = %w[~ null Null NULL].freeze

    private_constant :YAML_PATTERN, :TOML_PATTERN, :OPEN_BLANK_PATTERN, :NULL_VALUES

    class << self
      # Remove YAML or TOML front matter from content
      #
      # Any `---` or `+++` block is removed, also one that is not a YAML mapping.
      #
      # @param content [String] markdown content
      # @return [String] content without a leading front matter block
      def remove(content)
        content = content.sub(YAML_PATTERN, '')
        content.sub(TOML_PATTERN, '')
      end
    end

    # @return [String, nil] front matter `title`, or nil when absent or unusable
    attr_reader :title

    # @return [String, nil] front matter `description`, or nil when absent or unusable
    attr_reader :description

    # @return [String] content without the front matter block
    attr_reader :body

    # Read the front matter block at the start of content
    #
    # @param content [String] markdown content
    def initialize(content)
      @title = nil
      @description = nil
      @body = content
      return unless content.start_with?('---', '+++')

      if content.match?(TOML_PATTERN)
        @body = content.sub(TOML_PATTERN, '')
        return
      end

      block = content.match(YAML_PATTERN)
      return unless block

      root = parse(block[1])
      if root.is_a?(Psych::Nodes::Mapping)
        @body = content.sub(YAML_PATTERN, '')
        read_keys(root)
      elsif root.nil? && !content.match?(OPEN_BLANK_PATTERN)
        @body = content.sub(YAML_PATTERN, '')
      end
    end

    private

    # Parses front matter text into a node tree, building no objects
    #
    # @param text [String] front matter block body
    # @return [Psych::Nodes::Node, nil] document root, nil for an empty block or invalid YAML
    def parse(text)
      document = YAML.parse(text)
      return unless document

      document.root
    rescue Psych::SyntaxError
      nil
    end

    # Reads the top-level `title` and `description` of a front matter mapping
    #
    # @param mapping [Psych::Nodes::Mapping] front matter mapping
    # @return [void]
    def read_keys(mapping)
      mapping.children.each_slice(2) do |key, value|
        next unless key.is_a?(Psych::Nodes::Scalar) && value.is_a?(Psych::Nodes::Scalar)

        case key.value
        when 'title' then @title ||= usable(value)
        when 'description' then @description ||= usable(value)
        end
      end
    end

    # Reads a mapping value as a single line of text
    #
    # @param scalar [Psych::Nodes::Scalar] mapping value
    # @return [String, nil] squished text, or nil when the scalar holds no text
    def usable(scalar)
      return nil if scalar.style == Psych::Nodes::Scalar::PLAIN && NULL_VALUES.include?(scalar.value)

      text = scalar.value.gsub(/\s+/, ' ').strip
      text.empty? ? nil : text
    end
  end
end
