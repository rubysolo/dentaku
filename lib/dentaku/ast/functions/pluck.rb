require_relative './enum'
require_relative '../../exceptions'

module Dentaku
  module AST
    class Pluck < Enum
      def self.min_param_count
        2
      end

      def self.max_param_count
        3
      end

      def validate_identifier(arg)
        return if arg.is_a?(String) || arg.is_a?(Numeric)

        super(arg, 'PLUCK() requires an identifier, string or numeric key')
      end

      def dependencies(context = {})
        return super if @args[1].is_a?(Identifier)

        @args[0].dependencies(context) + (@args[2]&.dependencies(context) || [])
      end

      def value(context = {})
        collection = Array(@args[0].value(context))

        unless collection.all? { |elem| elem.is_a?(Hash) }
          raise ArgumentError.for(:incompatible_type, actual: collection),
                'PLUCK() requires first argument to be an array of hashes'
        end

        key        = @args[1]
        pluck_path = key.is_a?(Identifier) ? key.identifier : key.value(context).to_s
        default    = @args[2]

        collection.map { |h|
          h.transform_keys(&:to_s).fetch(pluck_path, default&.value(context))
        }
      end
    end
  end
end

Dentaku::AST::Function.register_class(:pluck, Dentaku::AST::Pluck)
