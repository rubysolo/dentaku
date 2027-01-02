# import all functions from Ruby's Math module
require_relative '../function'

module Dentaku
  module AST
    class RubyMath < Function
      def self.[](method)
        klass_name = method.to_s.capitalize
        klass = const_set(klass_name , Class.new(self))
        klass.implement(method)
        const_get(klass_name)
      end

      def self.implement(method)
        @name = method
        @implementation = Math.method(method)
      end

      # Ruby documents Module#name as a String (or nil for anonymous
      # classes), so expose one even though the function is registered
      # under a Symbol
      def self.name
        @name.to_s
      end

      def self.arity
        @implementation.arity < 0 ? nil : @implementation.arity
      end

      def self.min_param_count
        @implementation.parameters.select { |type, _name| type == :req }.count
      end

      def self.max_param_count
        @implementation.parameters.select { |type, _name| type == :rest }.any? ? Float::INFINITY : @implementation.parameters.count
      end

      def self.call(*args)
        # Ruby divides by the log of the base, giving NaN, an infinity or -0.0
        raise Math::DomainError if @name == :log && [0, 1].include?(args[1])

        result = @implementation.call(*args)
        # a number too large for a Float becomes infinity: SIN(1e400)
        if result.is_a?(Float) && result.nan? && args.all?(&:finite?)
          raise Dentaku::ArgumentError.for(:invalid_value, function_name: name.upcase), "#{name.upcase}() argument is out of range"
        end

        result
      rescue Dentaku::Error
        raise
      rescue Math::DomainError => _e
        raise Dentaku::MathDomainError.new(name, args)
      rescue ::ArgumentError
        # only LOG gets here: the parser checks functions with a fixed arity
        raise Dentaku::ArgumentError.for(
          :wrong_number_of_arguments, function_name: name.upcase, expected: 1..2, actual: args.length
        )
      rescue RangeError => e
        raise Dentaku::ArgumentError.for(:invalid_value, function_name: name.upcase), "#{name.upcase}() #{e.message}"
      end

      def value(context = {})
        args = @args.flatten.map { |a|Dentaku::NumericParser.ensure_numeric!(a.value(context)) }
        self.class.call(*args)
      end

      ARRAY_RETURN_TYPES = [:frexp, :lgamma].freeze

      def type
        ARRAY_RETURN_TYPES.include?(@name) ? :array : :numeric
      end
    end
  end
end

Math.methods(false).each do |method|
  Dentaku::AST::Function.register_class(method, Dentaku::AST::RubyMath[method])
end
