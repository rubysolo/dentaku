require_relative './numeric_limits'

module Dentaku
  module NumericParser
    NUMERIC_PATTERN = '((?:\d+(\.\d+)?|\.\d+)(?:(e|E)(\+|-)?\d+)?)\b'.freeze
    # e.g:  [2, 1.2, .5, 1e10, 1.5E-10]
    HEXADECIMAL_PATTERN = '(0x[0-9a-f]+)\b'.freeze
    # e.g:  [0x1A3F]

    NUMERIC_OR_HEXADECIMAL_REGEX = %r{\A(-?(#{ NUMERIC_PATTERN }|#{ HEXADECIMAL_PATTERN }))\z}i
    NUMERIC_REGEX = %r{\A(#{ NUMERIC_PATTERN })\z}i
    HEXADECIMAL_REGEX = %r{\A(#{ HEXADECIMAL_PATTERN })\z}i

    class << self
      def match(string)
        string.match(NUMERIC_OR_HEXADECIMAL_REGEX)
      end

      def match_numeric(string)
        string.match(NUMERIC_REGEX)
      end

      def match_hexadecimal(string)
        string.match(HEXADECIMAL_REGEX)
      end

      def parse_numeric_string(raw)
        raw =~ /(\.|e|E)/ ? BigDecimal(raw, Float::DIG + 1) : raw.to_i
      end

      def parse_hexadecimal_string(raw)
        raw[2..-1].to_i(16)
      end

      def parse_string(raw)
        return nil unless !!match(raw)

        is_negative = raw.start_with?('-')
        number_part = is_negative ? raw[1..-1] : raw

        value = if number_part =~ /\A0x/i
          parse_hexadecimal_string(number_part)
        else
          parse_numeric_string(number_part)
        end

        is_negative ? -value : value
      end

      # @return [Numeric] where possible it returns an Integer otherwise a BigDecimal.
      # An Exception will be raised if a value is passed that cannot be cast to a Number,
      # or that has more than NumericLimits::MAX_DIGITS digits.
      def ensure_numeric!(value)
        return NumericLimits.check!(value) if value.is_a?(::Numeric)

        if value.is_a?(::String)
          number = parse_string(value)
          return NumericLimits.check!(number) if number
        end

        raise Dentaku::ArgumentError.for(:incompatible_type, actual: value, expected: Numeric),
          "'#{value || value.class}' is not coercible to numeric"
      end

      # For lengths and offsets, which Ruby's methods only accept up to the size
      # of a C long, and precisions, which are limited to a C int (bits: 31)
      def ensure_integer!(value, bits: 63)
        integer = ensure_numeric!(value).to_i
        return integer if integer.bit_length <= bits

        raise Dentaku::ArgumentError.for(:invalid_value, actual: value, expected: Integer), "#{value} is out of range"
      rescue ::FloatDomainError, ::RangeError
        raise Dentaku::ArgumentError.for(:invalid_value, actual: value, expected: Integer)
      end

      def ensure_numeric(value)
        ensure_numeric!(value)
      rescue Dentaku::ArgumentError
        nil
      end
    end
  end
end
