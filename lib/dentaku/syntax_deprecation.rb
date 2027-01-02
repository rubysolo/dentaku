require 'dentaku/deprecation'
require 'dentaku/parser'

module Dentaku
  # Warns about malformed formulas that the 4.x parser accepts and 5.0 will
  # reject or read differently. Remove it in 5.0.
  #
  # Walks the tokens of a formula that parsed, tracking whether a value or an
  # operator should come next and which brackets, calls and CASEs are open.
  class SyntaxDeprecation
    Frame = Struct.new(:kind, :opener, :function, :commas)

    CLOSERS = { close: %i[call group], array_end: %i[array], rbracket: %i[index] }.freeze
    CASE_ORDER = { when: %i[switch then], then: %i[when], else: %i[then], close: %i[then else] }.freeze

    def self.check(expression, tokens, function_registry)
      return if Dentaku.silence_deprecations?

      problem = new(tokens, function_registry).problem
      return unless problem

      text = expression.to_s.gsub(/[[:space:][:cntrl:]]+/, ' ')
      Dentaku.deprecate("5.0 will not accept this formula as written: #{problem} in `#{text}`")
    end

    def initialize(tokens, function_registry)
      @tokens = tokens
      @function_registry = function_registry
      @frames = []
      @value_expected = true
      @value_seen = false
    end

    # a description of the first problem, or nil
    def problem
      return if @tokens.empty?

      @tokens.each_with_index do |token, index|
        found = @value_expected ? check_value(token, index) : check_operator(token, index)
        return found if found
      end

      return "missing value at the end" if @value_expected

      "unclosed `#{@frames.last.opener}`" if @frames.any?
    end

    private

    def check_value(token, index)
      case token.category
      when :function
        @function = token
        nil
      when :operator, :comparator, :combinator
        missing_value(token) unless operation(token).prefix?
      when :grouping
        return open_parenthesis if token.open?
        return missing_value(token) unless token.close? && empty?(:call, index)

        close_call(0)
      when :array
        return open_frame(:array, '{') if token.value == :array_start
        return missing_value(token) unless empty?(:array, index)
        return "`{}` after another value" if @value_seen

        close_frame
      when :case
        token.value == :open ? open_frame(:switch, 'CASE') : missing_value(token)
      when :access
        missing_value(token)
      else
        value_complete
      end
    end

    def check_operator(token, index)
      case token.category
      when :operator, :comparator, :combinator
        operator = operation(token).resolve_class(@tokens[index + 1])
        return missing_operator(token) if operator.prefix?

        @value_expected = operator.arity != 1
        nil
      when :grouping, :array, :access
        check_punctuation(token)
      when :case
        check_case(token)
      when :member_access
        nil
      else
        missing_operator(token)
      end
    end

    def check_punctuation(token)
      case token.value
      when :lbracket
        open_frame(:index, '[')
      when :comma
        return "misplaced `,`" unless %i[call array].include?(frame_kind)

        @frames.last.commas += 1
        @value_expected = true
        nil
      when *CLOSERS.keys
        return "unexpected `#{text(token)}`" unless CLOSERS[token.value].include?(frame_kind)

        frame_kind == :call ? close_call(@frames.last.commas + 1) : close_frame
      else
        missing_operator(token)
      end
    end

    def check_case(token)
      return missing_operator(token) if token.value == :open
      return "unexpected `#{text(token)}`" unless CASE_ORDER[token.value].include?(frame_kind)
      return close_frame if token.value == :close

      @frames.last.kind = token.value
      @value_expected = true
      nil
    end

    def open_parenthesis
      return open_frame(:group, '(') unless @function

      open_frame(:call, "#{text(@function)}(", @function_registry.get(@function.value))
      @function = nil
    end

    def open_frame(kind, opener, function = nil)
      @frames.push(Frame.new(kind, opener, function, 0))
      @value_expected = true
      nil
    end

    def close_call(count)
      function = @frames.last.function
      min = function.arity || function.min_param_count || count
      max = function.arity || function.max_param_count || count
      return "wrong number of arguments for `#{@frames.last.opener}...)`" unless count.between?(min, max)

      close_frame
    end

    def close_frame
      @frames.pop
      value_complete
    end

    def value_complete
      @value_expected = false
      @value_seen = true
      nil
    end

    def frame_kind
      @frames.last&.kind
    end

    # whether the bracket that opened the current frame is the previous token
    def empty?(kind, index)
      frame_kind == kind && %i[open array_start].include?(@tokens[index - 1].value)
    end

    def operation(token)
      Parser::AST_OPERATIONS.fetch(token.value)
    end

    def missing_value(token)
      "missing value before `#{text(token)}`"
    end

    def missing_operator(token)
      "missing operator or comma before `#{text(token)}`"
    end

    # a custom scanner may give its tokens a raw value that isn't a String
    def text(token)
      token.to_s.to_s.strip
    end
  end
end
