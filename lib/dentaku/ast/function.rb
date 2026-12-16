require_relative 'node'
require_relative 'function_registry'

module Dentaku
  module AST
    class Function < Node
      attr_reader :args

      # @return [Integer] with the number of significant decimal digits to use.
      DIG = Float::DIG + 1

      def initialize(*args)
        @args = args
      end

      def accept(visitor)
        visitor.visit_function(self)
      end

      def dependencies(context = {})
        @args.each_with_index
             .flat_map { |a, _| a.dependencies(context) }
      end

      # volatile functions may not be evaluated during dependency
      # resolution; registry-generated classes override this per the
      # volatile: option passed at registration
      def self.volatile?
        false
      end

      def self.get(name)
        registry.get(name)
      end

      def self.register(name, type, implementation, volatile: false)
        registry.register(name, type, implementation, volatile: volatile)
      end

      def self.register_class(name, function_class)
        registry.register_class(name, function_class)
      end

      def self.registry
        @registry ||= FunctionRegistry.new
      end

      private

      def compute_pure?
        !self.class.volatile? && args.all?(&:pure?)
      end
    end

    # superclass of the classes FunctionRegistry#register generates: the
    # methods live here so that registering a function only has to create an
    # empty subclass and set its attributes
    class RegisteredFunction < Function
      def self.name=(name)
        @name = name.to_s
      end

      def self.name
        @name || super
      end

      # only the first registration of a given name claims the constant
      # under Dentaku::AST::Function, so later ones stay anonymous and
      # would otherwise render as "#<Class:0x...>" in error messages
      def self.display_name=(display_name)
        @display_name = display_name
      end

      def self.to_s
        @display_name || super
      end

      def self.inspect
        to_s
      end

      def self.implementation=(impl)
        @implementation = impl
      end

      def self.implementation
        @implementation
      end

      def self.type=(type)
        @type = type
      end

      def self.type
        @type
      end

      def self.callback=(callback)
        @callback = callback
      end

      def self.callback
        @callback
      end

      def self.volatile=(volatile)
        @volatile = volatile
      end

      def self.volatile?
        @volatile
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

      def value(context = {})
        args = @args.map { |a| a.value(context) }
        self.class.implementation.call(*args)
      end

      def type
        self.class.type
      end
    end
  end
end
