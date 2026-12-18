require 'dentaku/token'
require 'dentaku/token_matcher'
require 'dentaku/token_scanner'

module Dentaku
  class Tokenizer
    attr_reader :aliases

    LPAREN = TokenMatcher.new(:grouping, :open)
    RPAREN = TokenMatcher.new(:grouping, :close)

    def tokenize(string, options = {})
      @nesting = 0
      @tokens  = []
      @after_whitespace = false
      @mod_after_whitespace = false
      @aliases = options.fetch(:aliases, global_aliases)
      input    = strip_comments(string.to_s.dup)
      input    = replace_aliases(input)

      scanners = TokenScanner.scanners(
        raw_date_literals: options.fetch(:raw_date_literals, true)
      )

      until input.empty?
        scanned = scanners.any? do |scanner|
          scanned, input = scan(input, scanner)
          scanned
        end

        unless scanned
          fail! :parse_error, at: input
        end
      end

      fail! :too_many_opening_parentheses if @nesting > 0

      @tokens
    end

    def last_token
      @tokens.last
    end

    def scan(string, scanner)
      if tokens = scanner.scan(string, last_token)
        match_length = 0
        tokens.each do |token|
          if token.empty?
            fail! :unexpected_zero_width_match,
                  token_category: token.category, at: string
          end

          @nesting += 1 if token.open?
          @nesting -= 1 if token.close?
          fail! :too_many_closing_parentheses if @nesting < 0

          # `a[0] .name` is rejected like `a .name`
          fail! :parse_error, at: string if token.is?(:member_access) && @after_whitespace

          # Disambiguate `1% - 1` (percentage minus 1) from `5 % -2` (modulo
          # negative 2): treat `-` after `%` as binary subtraction when followed
          # by whitespace/EOF or when `%` was attached to the preceding token.
          if token.is?(:operator)
            if token.value == :mod
              @mod_after_whitespace = @after_whitespace
            elsif token.value == :negate && last_token&.value == :mod
              next_byte = string.getbyte(match_length + 1)
              if !@mod_after_whitespace || next_byte.nil? || next_byte <= 32
                token = Token.new(:operator, :subtract, token.raw_value)
              end
            end
          end

          @after_whitespace = token.is?(:whitespace)
          @tokens << token unless @after_whitespace
          match_length += token.length
        end

        [true, string[match_length..-1]]
      else
        [false, string]
      end
    end

    def strip_comments(input)
      input.gsub(/\/\*[^*]*\*+(?:[^*\/][^*]*\*+)*\//, '')
    rescue ::ArgumentError
      fail! :parse_error, at: input.scrub
    end

    def replace_aliases(string)
      return string unless @aliases.any?

      string.gsub!(alias_regex) do |match|
        match_regex = /^#{Regexp.escape(match)}$/i

        @aliases.detect do |(_key, aliases)|
          !aliases.grep(match_regex).empty?
        end.first
      end

      string
    end

    def alias_regex
      values = @aliases.values.flatten.join('|')
      /(?<=\p{Punct}|[[:space:]]|\A)(#{values})(?=\s*\()/i
    end

    private

    def global_aliases
      return {} unless Dentaku.respond_to?(:aliases)
      Dentaku.aliases
    end

    def fail!(reason, **meta)
      raise TokenizerError.for(reason, **meta)
    end
  end
end
