require_relative './operation'
require_relative '../numeric_limits'

module Dentaku
  module AST
    class Bitwise < Operation
      def value(context = {})
        left_value = left.value(context)
        right_value = right.value(context)
        Dentaku::NumericLimits.check!(left_value)
        Dentaku::NumericLimits.check!(right_value)
        check_operands!(left_value, right_value)

        Dentaku::NumericLimits.check!(left_value.public_send(operator, right_value))
      rescue NoMethodError
        raise Dentaku::ArgumentError.for(:incompatible_type, actual: left_value, expected: Integer),
              "#{self.class} requires integer operands, but got #{left_value.class}"
      rescue TypeError
        raise Dentaku::ArgumentError.for(:incompatible_type, actual: right_value, expected: Integer),
              "#{self.class} requires integer operands, but got #{right_value.class}"
      rescue RangeError # includes FloatDomainError, for infinity and NaN
        raise Dentaku::ArgumentError.for(:invalid_value, actual: right_value, expected: ::Integer),
              "#{self.class} requires integer operands, but got #{right_value}"
      end

      private

      # Hook for operators that can build a huge number from small operands
      def check_operands!(_left_value, _right_value); end
    end

    class BitwiseOr < Bitwise
      def operator
        :|
      end
    end

    class BitwiseAnd < Bitwise
      def operator
        :&
      end
    end

    class BitwiseShiftLeft < Bitwise
      def operator
        :<<
      end

      private

      def check_operands!(left_value, right_value)
        # String#<< and Array#<< append in place, modifying the caller's data.
        # Date#<< returns a new date, that many months earlier
        unless left_value.is_a?(::Integer) || left_value.is_a?(::Date)
          raise Dentaku::ArgumentError.for(:incompatible_type, actual: left_value, expected: ::Integer),
                "#{self.class} requires integer operands, but got #{left_value.class}"
        end

        Dentaku::NumericLimits.check_shift!(left_value, right_value)
      end
    end

    class BitwiseShiftRight < Bitwise
      def operator
        :>>
      end

      private

      # a right shift by a negative count is a left shift
      def check_operands!(left_value, right_value)
        Dentaku::NumericLimits.check_shift!(left_value, -right_value) if right_value.is_a?(::Numeric)
      end
    end
  end
end
