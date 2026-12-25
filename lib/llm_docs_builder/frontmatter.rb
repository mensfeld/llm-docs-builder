# frozen_string_literal: true

require 'yaml'

module LlmDocsBuilder
  # Front matter block at the start of a markdown page
  #
  # Reads the top-level `title` and `description` keys of a YAML front matter mapping and gives the content without
  # the block. An empty, comments-only or invalid block is dropped without being read. A block whose YAML is a scalar
  # or a list is left in the content. With a blank line after its opening line, a block is front matter only when it
  # gives a usable `title` or `description`; any other is left in the content.
  #
  # @api private
  class Frontmatter
    # YAML front matter block: an opening `---` line, a body and a closing `---` line
    YAML_PATTERN = /\A---\s*$(.*?)^---\s*$/m

    # TOML front matter block: an opening `+++` line, a body and a closing `+++` line
    TOML_PATTERN = /\A\+\+\+\s*$.*?^\+\+\+\s*$/m

    # Opening `---` line of a YAML block
    YAML_OPEN_PATTERN = /\A---\s*$/

    # Closing `---` line of a YAML block, searched from after the opening line
    YAML_CLOSE_PATTERN = /^---\s*$/

    # A blank line right after the opening `---`, which can make that line a thematic break
    OPEN_BLANK_PATTERN = /\A---[ \t]*\r?\n[ \t]*\r?\n/

    # Plain YAML scalars that mean no value
    NULL_VALUES = %w[~ null Null NULL].freeze

    # Texts of which a block with a `title` or `description` key has at least one; an escaped key has a backslash
    KEY_HINTS = ['title', 'description', '\\'].freeze

    private_constant :YAML_PATTERN, :TOML_PATTERN, :YAML_OPEN_PATTERN, :YAML_CLOSE_PATTERN,
      :OPEN_BLANK_PATTERN, :NULL_VALUES, :KEY_HINTS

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

      if (toml = content.match(TOML_PATTERN))
        @body = toml.post_match
        return
      end

      opening = content.match(YAML_OPEN_PATTERN)
      return unless opening

      block = content.match(YAML_CLOSE_PATTERN, opening.end(0))
      return unless block

      text = content[opening.end(0)...block.begin(0)]
      open_blank = content.match?(OPEN_BLANK_PATTERN)
      # Parsing the page text after a thematic break as YAML is slow
      return if open_blank && KEY_HINTS.none? { |hint| text.include?(hint) }

      found = parse(text)
      if found&.root == :map
        @title = encode(found.keys['title'], content.encoding)
        @description = encode(found.keys['description'], content.encoding)
      elsif found&.root
        return
      end

      # YAML reads page text after a thematic break, such as `# Project` and `Status: beta`, as a comment and a mapping
      return if !@title && !@description && open_blank

      @body = block.post_match
    end

    private

    # Converts a value to the page's encoding, as Psych returns UTF-8 whatever the encoding of its input
    #
    # @param value [String, nil] value read from the front matter
    # @param encoding [Encoding] encoding of the page content
    # @return [String, nil] value with `?` for each character the encoding does not have
    def encode(value, encoding)
      return value if value.nil? || value.encoding == encoding

      value.encode(encoding, undef: :replace)
    end

    # Parses front matter text for the root kind and the two keys, building no objects
    #
    # @param text [String] front matter block body
    # @return [Keys, nil] the collector, or nil for invalid YAML
    def parse(text)
      found = Keys.new
      catch(:done) { Psych::Parser.new(found).parse(text) }
      found
    rescue Psych::SyntaxError
      nil
    end

    # Collects the root kind and the top-level `title` and `description` scalars as the parser scans
    #
    # Builds no YAML objects and stops the parse at the end of the first document, like Psych.parse.
    #
    # @api private
    class Keys < Psych::Handler
      # @return [Hash{String => String}] usable top-level `title` and `description` values
      attr_reader :keys

      # @return [Symbol, nil] root kind (:map, :seq or :scalar), nil for an empty document
      attr_reader :root

      # Creates an empty collector, expecting the root mapping's first key
      def initialize
        super
        @keys = {}
        @root = nil
        @depth = 0
        @expect_key = true
        @key = nil
      end

      # Ends the first document and stops the parse
      def end_document(*)
        throw :done
      end

      # Records a mapping root and tracks nesting
      def start_mapping(*)
        open_node(:map)
      end

      # Records a sequence root and tracks nesting
      def start_sequence(*)
        open_node(:seq)
      end

      # Leaves a nested mapping
      def end_mapping
        @depth -= 1
      end

      # Leaves a nested sequence
      def end_sequence
        @depth -= 1
      end

      # Counts an aliased value as one value slot
      def alias(*)
        flip_slot if @depth == 1
      end

      # Records a top-level key, or a usable value of `title` or `description`
      #
      # @param value [String] the scalar text as written
      # @param _anchor [String, nil] anchor name, unused here
      # @param _tag [String, nil] node tag, unused here
      # @param _plain [Boolean] whether the scalar is plain style, unused here
      # @param _quoted [Boolean] whether the scalar is quoted, unused here
      # @param style [Integer] the scalar's YAML style; plain is Psych::Nodes::Scalar::PLAIN
      def scalar(value, _anchor, _tag, _plain, _quoted, style)
        @root ||= :scalar
        return unless @depth == 1

        if @expect_key
          @key = value
        elsif @key == 'title' || @key == 'description'
          @keys[@key] ||= usable(value, style)
        end
        @expect_key = !@expect_key
      end

      private

      # Records the root kind and steps past the value slot when nesting below the top-level mapping
      #
      # @param kind [Symbol] :map or :seq
      # @return [void]
      def open_node(kind)
        @root ||= kind
        flip_slot if @depth == 1
        @depth += 1
      end

      # Moves past a value slot that was not a scalar
      #
      # @return [void]
      def flip_slot
        @expect_key = !@expect_key
        @key = nil
      end

      # Reads a scalar value as a single line of text
      #
      # @param value [String] the scalar text as written
      # @param style [Integer] the scalar's YAML style
      # @return [String, nil] squished text, or nil when the scalar holds no text
      def usable(value, style)
        return nil if style == Psych::Nodes::Scalar::PLAIN && NULL_VALUES.include?(value)

        text = value.gsub(/\s+/, ' ').strip
        text.empty? ? nil : text
      end
    end
  end
end
