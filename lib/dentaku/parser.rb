require_relative './ast'

module Dentaku
  # A Pratt (precedence climbing) parser. `prefix` parses whatever can start an
  # expression; `expression` then extends it for as long as the operators that
  # follow bind at least as tightly as `min_precedence`.
  class Parser
    AST_OPERATIONS = {
      add:      AST::Addition,
      subtract: AST::Subtraction,
      multiply: AST::Multiplication,
      divide:   AST::Division,
      pow:      AST::Exponentiation,
      negate:   AST::Negation,
      mod:      AST::Modulo,

      bitor:    AST::BitwiseOr,
      bitand:   AST::BitwiseAnd,
      bitshiftleft:  AST::BitwiseShiftLeft,
      bitshiftright: AST::BitwiseShiftRight,

      lt:       AST::LessThan,
      gt:       AST::GreaterThan,
      le:       AST::LessThanOrEqual,
      ge:       AST::GreaterThanOrEqual,
      ne:       AST::NotEqual,
      eq:       AST::Equal,

      and:      AST::And,
      or:       AST::Or,
      xor:      AST::ExclusiveOr,
      not:      AST::Not,
    }.freeze

    LITERALS = {
      numeric:  AST::Numeric,
      string:   AST::String,
      logical:  AST::Logical,
      datetime: AST::DateTime,
    }.freeze

    attr_reader :input, :case_sensitive

    def initialize(tokens, options = {})
      @input             = tokens
      @position          = 0
      @function_registry = options.fetch(:function_registry, nil)
      @case_sensitive    = options.fetch(:case_sensitive, false)
    end

    def parse
      return AST::Nil.new if input.empty?

      node = expression
      unexpected!(peek) if peek
      node
    rescue SystemStackError
      # the parser recurses, and how deep it can go depends on the caller's
      # stack (a Fiber's is much smaller than a Thread's)
      fail! :nesting_too_deep
    end

    def function_registry
      @function_registry ||= AST::FunctionRegistry.new
    end

    private

    def expression(min_precedence = 0)
      left = prefix(advance)

      while (token = peek)
        case token.category
        when :operator, :comparator, :combinator
          op = operation(token).resolve_class(input[@position + 1])
          break if op.prefix? || op.precedence < min_precedence

          advance
          left = op.arity == 1 ? build(op, left) : build(op, left, right_operand(op))
        when :access
          break unless token.value == :lbracket

          advance
          index = expression
          expect(:access, :rbracket, :unbalanced_bracket)
          left = build(AST::Access, left, index)
        when :member_access
          advance
          left = AST::MemberAccess.new(left, token.value, case_sensitive: case_sensitive)
        else
          break
        end
      end

      left
    end

    def right_operand(op)
      too_few_operands!(op, 1) if peek.nil?
      expression(op.right_associative? ? op.precedence : op.precedence + 1)
    end

    def prefix(token)
      fail! :invalid_statement if token.nil?

      literal = LITERALS[token.category]
      return literal.new(token) if literal

      case token.category
      when :identifier
        AST::Identifier.new(token, case_sensitive: case_sensitive)
      when :null
        AST::Nil.new
      when :operator, :comparator, :combinator
        prefix_operator(token)
      when :function
        function_call(token)
      when :grouping
        fail! :invalid_statement, token: token unless token.open?
        node = expression
        expect(:grouping, :close, :unbalanced_parenthesis)
        node
      when :array
        fail! :invalid_statement, token: token unless token.value == :array_start
        build(AST::Array, *list(:array, :array_end, :unbalanced_bracket))
      when :case
        fail! :unprocessed_token, token_name: token.value unless token.value == :open
        case_expression
      when :access
        fail! :invalid_statement, token: token
      else
        fail! :not_implemented_token_category, token_category: token.category
      end
    end

    def prefix_operator(token)
      op = operation(token)
      too_few_operands!(op, peek ? 1 : 0) unless op.prefix?
      too_few_operands!(op, 0) if peek.nil?
      build(op, expression(op.precedence + 1))
    end

    def function_call(token)
      func = function_registry.get(token.value)
      fail! :undefined_function, function_name: token.value if func.nil?

      expect(:grouping, :open, :unbalanced_parenthesis)
      args = list(:grouping, :close, :unbalanced_parenthesis)
      check_arity!(func, args.length)
      build(func, *args)
    end

    # comma-separated expressions up to and including the closing token
    def list(category, closer, unbalanced)
      items = []
      return items if accept(category, closer)

      loop do
        items << expression
        break unless accept(:grouping, :comma)
      end
      expect(category, closer, unbalanced)
      items
    end

    def case_expression
      nodes = [build(AST::CaseSwitchVariable, expression)]

      while accept(:case, :when)
        condition = build(AST::CaseWhen, expression)
        expect(:case, :then, :invalid_statement)
        nodes << build(AST::CaseConditional, condition, build(AST::CaseThen, expression))
      end
      fail! :invalid_statement if nodes.length == 1

      nodes << build(AST::CaseElse, expression) if accept(:case, :else)
      expect(:case, :close, :invalid_statement)
      build(AST::Case, *nodes)
    end

    def build(node_class, *args)
      node = node_class.new(*args)
      node_class.callback&.call(args) if node_class.respond_to?(:callback)
      node
    rescue ::ArgumentError => e
      raise if e.is_a?(Dentaku::ArgumentError)
      raise Dentaku::ArgumentError.for(:invalid_value), e.message
    rescue NodeError => e
      raise ParseError.for(:node_invalid, operation: node_class, operand: e.operand, expected: e.expected, actual: e.actual), e.message
    end

    # a class added with register_class may leave its parameter counts nil
    def check_arity!(func, actual)
      min = func.arity || func.min_param_count || actual
      max = func.arity || func.max_param_count || actual
      return if actual.between?(min, max)

      fail! actual < min ? :too_few_operands : :too_many_operands,
            operation: func, expected: min == max ? min : min..max, actual: actual
    end

    def operation(token)
      AST_OPERATIONS.fetch(token.value)
    end

    def peek
      input[@position]
    end

    def advance
      token = input[@position]
      @position += 1
      token
    end

    def accept(category, value)
      token = peek
      advance if token && token.category == category && token.value == value
    end

    # an operand where a closer belongs (`max(1 2)`) is a missing operator or
    # comma; only the end of input or another closer is an unbalanced pair
    def expect(category, value, unbalanced)
      return if accept(category, value)

      fail!(peek.nil? || closer?(peek) ? unbalanced : :invalid_statement, token: peek)
    end

    def closer?(token)
      token.close? || %i[rbracket array_end].include?(token.value)
    end

    def unexpected!(token)
      reason =
        if token.close? then :unbalanced_parenthesis
        elsif closer?(token) then :unbalanced_bracket
        else :invalid_statement
        end
      fail! reason, token: token
    end

    def too_few_operands!(op, actual)
      fail! :too_few_operands, operation: op, expected: op.arity || 2, actual: actual
    end

    def fail!(reason, **meta)
      raise ParseError.for(reason, **meta)
    end
  end
end
