require 'bigdecimal'
require_relative '../../numeric_limits'
require_relative '../../numeric_parser'

module Dentaku
  # Shared by ROUNDUP (:ceil) and ROUNDDOWN (:floor).
  module DirectedRounding
    def self.call(numeric, precision, direction)
      precision = NumericParser.ensure_integer!(precision || 0)
      numeric = NumericParser.ensure_numeric!(numeric)
      # Float#ceil(digits) works on the binary value, so 0.07.ceil(2) is 0.08;
      # going through the shortest decimal form rounds the number as written
      decimal = numeric.is_a?(Float) ? BigDecimal(numeric.to_s) : numeric

      # Integer#ceil(-n) builds 10**n in one uninterruptible C call, even when
      # the answer is 0, so a precision past the number's digits is answered here
      if precision < 0 && -precision > exponent(decimal)
        return beyond_digits(numeric, precision, direction)
      end

      # Rational#ceil builds 10**precision
      NumericLimits.check_digits!(precision.abs) if numeric.is_a?(Rational)
      result = decimal.public_send(direction, precision)
      result = result.to_f if numeric.is_a?(Float)
      precision <= 0 ? result.to_i : result
    rescue ::FloatDomainError => e
      raise Dentaku::ArgumentError.for(:invalid_value, actual: numeric, expected: 'finite number'), e.message
    rescue ::RangeError => e
      # Ruby limits the precision to a C int
      raise Dentaku::ArgumentError.for(:invalid_value, actual: precision, expected: Integer), e.message
    end

    def self.exponent(numeric)
      # a Rational (from subtracting dates, say) can't be converted exactly
      numeric.is_a?(Rational) ? numeric.truncate.abs.digits.length : BigDecimal(numeric).exponent
    end
    private_class_method :exponent

    # |numeric| < 10**-precision, so the result is 0 or ±10**-precision
    def self.beyond_digits(numeric, precision, direction)
      away_from_zero = direction == :ceil ? numeric.positive? : numeric.negative?
      return 0 unless away_from_zero

      # 10**n has n + 1 digits
      NumericLimits.check_digits!(1 - precision)
      (numeric.positive? ? 1 : -1) * 10**-precision
    end
    private_class_method :beyond_digits
  end
end
