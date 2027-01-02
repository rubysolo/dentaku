require 'bigdecimal'
require 'time'
require 'dentaku/exceptions'
require 'dentaku/token'
require 'dentaku/numeric_parser'

module Dentaku
  class TokenScanner
    DATE_TIME_REGEXP = /\d{2}\d{2}?-\d{1,2}-\d{1,2}([ |T]\d{1,2}:\d{1,2}:\d{1,2}(\.\d*)?)? ?(Z|((\+|\-)\d{2}\:?\d{2}))?(?!\d)/.freeze

    def initialize(category, regexp, converter = nil, condition = nil)
      @category  = category
      @regexp    = %r{\A(#{ regexp })}i
      @converter = converter
      @condition = condition
    end

    def scan(string, last_token = nil)
      return false unless (@condition.nil? || @condition.call(last_token)) && (m = @regexp.match(string))

      raw = m.to_s
      value = @converter ? @converter.call(raw) : raw

      case value
      when Token
        [value]
      when Array
        value.map { |v| Token === v ? v : Token.new(@category, v, raw) }
      when nil
        []
      else
        if value.respond_to?(:to_ary) || value.respond_to?(:to_a)
          Array(value).map { |v| Token === v ? v : Token.new(@category, v, raw) }
        else
          [Token.new(@category, value, raw)]
        end
      end
    end

    class << self
      def available_scanners
        [
          :null,
          :whitespace,
          :datetime, # before numeric so it can pick up timestamps
          :numeric,
          :hexadecimal,
          :double_quoted_string,
          :single_quoted_string,
          :negate,
          :combinator,
          :logical_not,
          :operator,
          :grouping,
          :array,
          :access,
          :member_access,
          :case_statement,
          :comparator,
          :boolean,
          :function,
          :identifier,
          :quoted_identifier
        ]
      end

      def register_default_scanners
        register_scanners(available_scanners)
      end

      def register_scanners(scanner_ids)
        @scanners = scanner_ids.each_with_object({}) do |id, scanners|
          scanners[id] = self.send(id)
        end
        @scanner_cache = {}
      end

      def register_scanner(id, scanner)
        @scanners[id] = scanner
        @scanner_cache = {}
      end

      def scanners=(scanner_ids)
        @scanners.select! { |k, v| scanner_ids.include?(k) }
        @scanner_cache = {}
      end

      def scanners(options = {})
        raw_date_literals = options.fetch(:raw_date_literals, true) ? true : false
        @scanner_cache[raw_date_literals] ||=
          @scanners.select { |k, _| raw_date_literals || k != :datetime }.values.freeze
      end

      def whitespace
        new(:whitespace, '\s+')
      end

      def null
        new(:null, 'null\b')
      end

      # NOTE: Convert to DateTime as Array(Time) returns the parts of the time for some reason
      def datetime
        new(:datetime, DATE_TIME_REGEXP, lambda do |raw|
          Time.parse(raw).to_datetime
        rescue ::ArgumentError
          raise TokenizerError.for(:parse_error, at: raw)
        end)
      end

      def numeric
        new(:numeric, NumericParser::NUMERIC_PATTERN, lambda { |raw| NumericParser.parse_numeric_string(raw) })
      end

      def hexadecimal
        new(:numeric, NumericParser::HEXADECIMAL_PATTERN, lambda { |raw| NumericParser.parse_hexadecimal_string(raw) })
      end

      def double_quoted_string
        new(:string, '"[^"]*"', lambda { |raw| raw.gsub(/^"|"$/, '') })
      end

      def single_quoted_string
        new(:string, "'[^']*'", lambda { |raw| raw.gsub(/^'|'$/, '') })
      end

      # whether the next token starts an operand, which makes `-` a negation
      # and `not` the prefix operator rather than a binary one
      def operand_expected?(last_token)
        last_token.nil?               ||
        last_token.is?(:operator)     ||
        last_token.is?(:comparator)   ||
        last_token.is?(:combinator)   ||
        (last_token.is?(:case) && last_token.value != :close) ||
        last_token.value == :open     ||
        last_token.value == :comma    ||
        last_token.value == :lbracket ||
        last_token.value == :array_start
      end

      def negate
        new(:operator, '-', lambda { |raw| :negate }, lambda { |last_token| operand_expected?(last_token) })
      end

      def operator
        names = {
          pow: '^', add: '+', subtract: '-', multiply: '*', divide: '/', mod: '%', bitor: '|', bitand: '&', bitshiftleft: '<<', bitshiftright: '>>'
        }.invert
        new(:operator, '\^|\+|-|\*|\/|%|\||&|<<|>>', lambda { |raw| names[raw] })
      end

      def grouping
        names = { open: '(', close: ')', comma: ',' }.invert
        new(:grouping, '\(|\)|,', lambda { |raw| names[raw] })
      end

      def array
        names = { array_start: '{', array_end: '}', }.invert
        new(:array, '\{|\}|,', lambda { |raw| names[raw] })
      end

      def access
        names = { lbracket: '[', rbracket: ']' }.invert
        new(:access, '\[|\]', lambda { |raw| names[raw] })
      end

      # `.name` after `]`, `)` or another `.name`; elsewhere a dot is part of
      # an identifier (`item.name`)
      def member_access
        new(:member_access, '\.[[:alpha:]_][[:word:]]*', lambda { |raw| raw[1..] }, lambda { |last_token|
          last_token&.is?(:member_access) ||
          last_token&.value == :rbracket  ||
          last_token&.close?
        })
      end

      def case_statement
        names = { open: 'case', close: 'end', then: 'then', when: 'when', else: 'else' }.invert
        new(:case, '(case|end|then|when|else)\b', lambda { |raw| names[raw.downcase] })
      end

      def comparator
        names = { le: '<=', ge: '>=', ne: '!=', lt: '<', gt: '>', eq: '=' }.invert
        alternate = { ne: '<>', eq: '==' }.invert
        new(:comparator, '<=|>=|!=|<>|<|>|==|=', lambda { |raw| names[raw] || alternate[raw] })
      end

      # binary, so only after an operand: elsewhere `xor (a, b)` is a call.
      # After `%` it makes that a percentage: `a > 5% AND b`
      def combinator
        names = { and: '&&', or: '||' }.invert
        new(:combinator, '(and|or|xor|&&|\|\|)\s', lambda { |raw|
          norm = raw.strip.downcase
          names.fetch(norm) { norm.to_sym }
        }, lambda { |last_token| !operand_expected?(last_token) || last_token&.value == :mod })
      end

      # `not` followed by `(`, with or without whitespace, stays the NOT
      # function; `!` must not start `!=`
      def logical_not
        new(:combinator, 'not(?=\s)(?!\s*\()|!(?!=)', lambda { |raw| :not }, lambda { |last_token| operand_expected?(last_token) })
      end

      def boolean
        new(:logical, '(true|false)\b', lambda { |raw| raw.strip.downcase == 'true' })
      end

      def function
        new(:function, '\w+!?\s*\(', lambda do |raw|
          function_name = raw.gsub('(', '')
          [
            Token.new(:function, function_name.strip.downcase.to_sym, function_name),
            Token.new(:grouping, :open, '(')
          ]
        end)
      end

      def identifier
        new(:identifier, '[[[:word:]]\.]+\b', lambda { |raw| raw.strip })
      end

      def quoted_identifier
        new(:identifier, '`[^`]*`', lambda { |raw| raw.gsub(/^`|`$/, '') })
      end
    end

    register_default_scanners
  end
end
