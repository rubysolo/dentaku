require_relative './case/case_conditional'
require_relative './case/case_when'
require_relative './case/case_then'
require_relative './case/case_switch_variable'
require_relative './case/case_else'
require 'dentaku/exceptions'

module Dentaku
  module AST
    # Examples of using in a formula:
    #
    #     CASE x WHEN 1 THEN 2 WHEN 3 THEN 4 ELSE END
    #
    #     CASE fruit
    #     WHEN 'apple'
    #       THEN 1 * quantity
    #     WHEN 'banana'
    #       THEN 2 * quantity
    #     ELSE
    #       3 * quantity
    #     END
    class Case < Node
      attr_reader :switch, :conditions, :else

      def self.min_param_count
        2
      end

      def self.max_param_count
        Float::INFINITY
      end

      # Date#== raises when it's given NaN
      def self.match?(candidate, value)
        candidate == value
      rescue ::ArgumentError
        false
      end

      def initialize(*nodes)
        @switch = nodes.shift

        unless @switch.is_a?(AST::CaseSwitchVariable)
          raise ParseError.for(:node_invalid), 'Case missing switch variable'
        end

        @conditions = nodes

        @else = nil
        @else = @conditions.pop if @conditions.last.is_a?(AST::CaseElse)

        @conditions.each do |condition|
          unless condition.is_a?(AST::CaseConditional)
            raise ParseError.for(:node_invalid), "#{condition} is not a CaseConditional"
          end
        end
      end

      def value(context = {})
        remembered(context) do
          switch_value = @switch.value(context)
          @conditions.each do |condition|
            if Case.match?(condition.when.value(context), switch_value)
              return condition.then.value(context)
            end
          end

          if @else
            return @else.value(context)
          else
            raise ArgumentError.for(:invalid_value), "No block matched the switch value '#{switch_value}'"
          end
        end
      end

      def dependencies(context = {})
        return all_dependencies(context) if static_mode?(context) || !prunable?

        switch_value = @switch.value(context)
        matched = @conditions.find { |condition| Case.match?(condition.when.value(context), switch_value) }
        branch = matched ? matched.then : @else
        branch_deps = matched ? matched.then.dependencies(context) : else_dependencies(context)
        settle_from(context, branch) if branch && branch_deps.empty? && branch.pure?
        branch_deps
      rescue Dentaku::Error
        all_dependencies(context)
      end

      def accept(visitor)
        visitor.visit_case(self)
      end

      private

      # pruning evaluates the switch and each when-clause until one matches;
      # all of them must be side-effect free before we may do that
      def prunable?
        return @prunable if defined?(@prunable)

        @prunable = @switch.pure? && @conditions.all? { |condition| condition.when.pure? }
      end

      def all_dependencies(context)
        switch_dependencies(context) +
        condition_dependencies(context) +
        else_dependencies(context)
      end

      def switch_dependencies(context = {})
        @switch.dependencies(context)
      end

      def condition_dependencies(context = {})
        @conditions.flat_map { |condition| condition.dependencies(context) }
      end

      def else_dependencies(context = {})
        @else ? @else.dependencies(context) : []
      end

      def compute_pure?
        ([@switch] + @conditions + [@else]).compact.all?(&:pure?)
      end
    end
  end
end
