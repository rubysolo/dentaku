require_relative '../function'
require_relative '../../exceptions'

module Dentaku
  module AST
    class Enum < Function
      def self.min_param_count
        3
      end

      def self.max_param_count
        3
      end

      def initialize(*args)
        super
        validate_identifier(@args[1])
      end

      def dependencies(context = {})
        collection      = @args[0]
        item_identifier = @args[1].identifier
        expression      = @args[2]

        collection_deps = collection.dependencies(context)
        refs = (context.empty? || static_mode?(context)) ? [] : loop_variable_refs(item_identifier, expression)
        expression_deps = with_unshadowed_context(context, refs) do |body_context|
          (expression&.dependencies(body_context) || []).reject do |i|
            i == item_identifier || i.start_with?("#{item_identifier}.")
          end
        end

        collection_deps + expression_deps
      end

      def validate_identifier(arg, message = "#{name}() requires second argument to be an identifier")
        raise ParseError.for(:node_invalid), message unless arg.is_a?(Identifier)
      end

      private

      def loop_variable_refs(item_identifier, expression)
        return @loop_variable_refs if defined?(@loop_variable_refs)

        @loop_variable_refs = if expression
          expression.dependencies(Node::STATIC_CONTEXT).select do |i|
            i == item_identifier || i.start_with?("#{item_identifier}.")
          end.uniq.freeze
        else
          [].freeze
        end
      end

      def mapped_value(expression, context, item_context)
        expression.value(
          context.merge(
            FlatHash.from_hash_with_intermediates(item_context),
            Node::PROBE_CACHE_KEY => nil
          )
        )
      rescue => e
        raise e if context["__evaluation_mode"] == :strict
        nil
      end
    end
  end
end
