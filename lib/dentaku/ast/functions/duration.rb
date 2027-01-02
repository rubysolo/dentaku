require_relative '../function'

module Dentaku
  module AST
    class Duration < Function
      def self.min_param_count
        2
      end

      def self.max_param_count
        2
      end

      class Value
        attr_reader :value, :unit

        def initialize(value, unit)
          @value = value
          @unit = validate_unit(unit)
        end

        def validate_unit(unit)
          case unit.downcase
          when /\Ayears?\z/ then :year
          when /\Amonths?\z/ then :month
          when /\Adays?\z/ then :day
          else
            raise Dentaku::ArgumentError.for(:incompatible_type, actual: unit, expected: Duration),
              "'#{unit || unit.class}' is not a valid duration unit"
          end
        end
      end

      def type
        :duration
      end

      def value(context = {})
        value_node, unit_node = *@args
        unless unit_node.is_a?(Identifier)
          raise Dentaku::ArgumentError.for(:invalid_value, function_name: 'DURATION'),
                'DURATION() requires a unit: day, month or year, without quotes'
        end

        Value.new(value_node.value(context), unit_node.identifier)
      end

      def dependencies(context = {})
        value_node = @args.first
        value_node.dependencies(context)
      end
    end
  end
end

Dentaku::AST::Function.register_class(:duration, Dentaku::AST::Duration)
