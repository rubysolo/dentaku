require 'bigdecimal'
require_relative './exceptions'

module Dentaku
  # Ruby does bignum arithmetic in single C calls that Timeout can't
  # interrupt, so a short formula like `7 ^ 100000000` or
  # `ROUND(1e100000000)` could tie up a thread for hours. Numbers are kept
  # to MAX_DIGITS decimal digits: values longer than that are rejected where
  # they're used, and the operators that grow numbers fastest (`^`, `<<`)
  # are checked before they run.
  module NumericLimits
    MAX_DIGITS = 10_000

    # `{1} * n` repeats the array n times
    MAX_REPEATED_ELEMENTS = 1_000_000

    LOG10_2 = Math.log10(2)

    class << self
      # Approximate decimal digits needed to hold value exactly. For a
      # BigDecimal that is the larger of its integer digits (what to_i
      # would build) and its significant digits (what arithmetic carries).
      def digits(value)
        case value
        when ::Integer
          (value.bit_length * LOG10_2).ceil
        when ::BigDecimal
          value.finite? ? [value.exponent, value.n_significant_digits].max : 0
        when ::Rational
          [digits(value.numerator), digits(value.denominator)].max
        else
          0
        end
      end

      def check!(value)
        check_digits!(digits(value), value.class)
        value
      end

      # For callers that know a result's size before building it
      def check_digits!(count, type = ::Integer)
        raise too_long(type) if count > MAX_DIGITS
      end

      # base ** exponent has about |exponent| times as many digits as base
      def check_power!(base, exponent)
        # subtracting dates gives a Rational
        return check_power!([base.numerator.abs, base.denominator].max, exponent) if base.is_a?(::Rational)
        return unless base.is_a?(::Integer) || base.is_a?(::BigDecimal)
        return unless exponent.is_a?(::Numeric) && exponent.real?
        return if base.zero? || base.abs == 1

        magnitude = base.is_a?(::Integer) ? Math.log10(base.abs) : digits(base)
        check_digits!(magnitude * exponent.abs, base.class)
      end

      # bits is how far left: negate the count of a right shift. Ruby also
      # accepts counts that aren't integers, such as 1e10 or Complex(8, 0)
      def check_shift!(value, bits)
        return unless value.is_a?(::Integer) && bits.is_a?(::Numeric)

        bits = bits.real
        return if value.zero? || bits <= 0

        check_digits!((value.bit_length + bits) * LOG10_2)
      end

      def check_repeat!(array, count)
        return unless array.is_a?(::Array) && count.is_a?(::Numeric) && count.real?
        return unless array.length * count > MAX_REPEATED_ELEMENTS

        raise Dentaku::ArgumentError.for(:invalid_value, actual: count),
              "Array would have more than #{MAX_REPEATED_ELEMENTS} elements"
      end

      private

      # Carries only the class: printing a huge value is itself slow
      def too_long(type)
        Dentaku::ArgumentError.for(:invalid_value, actual: type)
          .exception("Number has more than #{MAX_DIGITS} digits")
      end
    end
  end
end
