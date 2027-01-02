# pbt requires Ruby >= 3.3, while Dentaku still supports Ruby 3.2
return if Gem.ruby_version < Gem::Version.new('3.3')

require 'spec_helper'
require 'dentaku'
require 'pbt'

Pbt.configure_from_env

# Builds syntax trees, so every formula is valid, and writes each one twice:
# with only the parentheses its precedences call for, and with all of them.
# Both must parse, and to the same AST.
module DentakuGrammar
  # from the operator tables in README.md
  PRECEDENCE = {
    '+' => 10, '-' => 10, '*' => 20, '/' => 20, '%' => 20, '^' => 30,
    '|' => 0, '&' => 0, '<<' => 0, '>>' => 0,
    '<' => 5, '<=' => 5, '>' => 5, '>=' => 5, '=' => 5, '==' => 5, '!=' => 5, '<>' => 5,
    'and' => 0, 'or' => 0, 'xor' => 0, 'AND' => 0, '&&' => 0, '||' => 0
  }.freeze
  PREFIX = { '-' => 40, '!' => 3, 'not ' => 3 }.freeze
  PERCENTAGE = 30

  ARITHMETIC = %w[+ - * / % ^ | & << >>].freeze
  COMPARISON = %w[< <= > >= = == != <>].freeze
  LOGICAL = %w[and or xor AND && ||].freeze

  Binary = Struct.new(:operator, :left, :right)
  Prefix = Struct.new(:operator, :operand)
  Percentage = Struct.new(:operand)
  # text with a %s for each part; the parts are delimited, so need no parentheses
  Template = Struct.new(:text, :parts)

  module_function

  def number(depth)
    leaf = Pbt.constant_from('1', '2', '0.5', '0x1F', 'a', 'b', 'obj.k', '`a b`', 'null').map { |text| Template.new(text, []) }
    return leaf if depth.zero?

    num, bool = operands(depth)
    Pbt.frequency(
      [1, leaf],
      [6, Pbt.tuple(Pbt.constant_from(*ARITHMETIC), num, num).map { |args| Binary.new(*args) }],
      [1, num.map { |operand| Prefix.new('-', operand) }],
      [2, num.map { |operand| Percentage.new(operand) }],
      [1, Pbt.tuple(bool, num, num).map { |parts| Template.new('if(%s, %s, %s)', parts) }],
      [1, Pbt.tuple(Pbt.constant_from('max(%s, %s)', '{%s, %s}[0]', 'sum({%s, %s})'), num, num)
             .map { |text, *parts| Template.new(text, parts) }],
      [1, num.map { |index| Template.new('a[%s]', [index]) }],
      [1, num.map { |index| Template.new('a[%s].k', [index]) }],
      [2, case_expression(num, bool, num)]
    )
  end

  def boolean(depth)
    leaf = Pbt.constant_from('true', 'false', 'null', 'p', 'q', '{true}[0]').map { |text| Template.new(text, []) }
    return leaf if depth.zero?

    num, bool = operands(depth)
    Pbt.frequency(
      [1, leaf],
      [4, Pbt.tuple(Pbt.constant_from(*COMPARISON), num, num).map { |args| Binary.new(*args) }],
      [6, Pbt.tuple(Pbt.constant_from(*LOGICAL), bool, bool).map { |args| Binary.new(*args) }],
      [2, Pbt.tuple(Pbt.constant_from('!', 'not '), bool).map { |args| Prefix.new(*args) }],
      [1, Pbt.tuple(Pbt.constant_from('and(%s, %s)', 'xor (%s, %s)'), bool, bool)
             .map { |text, *parts| Template.new(text, parts) }],
      [1, Pbt.tuple(Pbt.constant_from('any({%s}, i, %s)', 'all({%s}, i, %s)'), num, bool)
             .map { |text, *parts| Template.new(text, parts) }],
      [1, case_expression(num, bool, bool)]
    )
  end

  def operands(depth)
    [Pbt.lazy { number(depth - 1) }, Pbt.lazy { boolean(depth - 1) }]
  end

  def case_expression(num, bool, result)
    subject = Pbt.one_of(num, bool)
    Pbt.one_of(
      Pbt.tuple(subject, subject, result).map { |parts| Template.new('case %s when %s then %s end', parts) },
      Pbt.tuple(subject, subject, result, subject, result, result)
         .map { |parts| Template.new('CASE %s WHEN %s THEN %s WHEN %s THEN %s ELSE %s END', parts) }
    )
  end

  # @param full [Boolean] parenthesize every operand
  def write(node, full, minimum = 0)
    text, precedence =
      case node
      when Template
        return format(node.text, *node.parts.map { |part| write(part, full) })
      when Binary
        # operators are left-associative, so an equal precedence on the right
        # needs parentheses
        precedence = PRECEDENCE.fetch(node.operator)
        ["#{write(node.left, full, precedence)} #{node.operator} #{write(node.right, full, precedence + 1)}", precedence]
      when Prefix
        precedence = PREFIX.fetch(node.operator)
        operand = write(node.operand, full, precedence)
        # `not (a)` is a call to the NOT function
        operator = operand.start_with?('(') ? node.operator.sub('not ', '!') : node.operator
        ["#{operator}#{operand}", precedence]
      when Percentage
        ["#{write(node.operand, full, PERCENTAGE)}%", PERCENTAGE]
      end

    full || precedence < minimum ? "(#{text})" : text
  end
end

RSpec.describe 'the grammar' do
  def structure(node)
    case node
    when Dentaku::AST::Node
      [node.class, (node.instance_variables - %i[@pure @prunable]).map { |v| structure(node.instance_variable_get(v)) }]
    when Dentaku::Token then node.value
    when Array then node.map { |n| structure(n) }
    else node
    end
  end

  def parse(formula)
    structure(Dentaku::Calculator.new.ast(formula))
  rescue Dentaku::Error => e
    raise "#{formula} doesn't parse: #{e.message}"
  end

  it 'parses every valid formula, with the documented precedence' do
    Pbt.assert(num_runs: [1, Pbt.configuration.num_runs * 5].max) do
      Pbt.property(Pbt.one_of(DentakuGrammar.number(3), DentakuGrammar.boolean(3))) do |tree|
        short = DentakuGrammar.write(tree, false)
        full = DentakuGrammar.write(tree, true)
        raise "#{short} isn't parsed as #{full}" unless parse(short) == parse(full)
      end
    end
  end
end
