require 'spec_helper'
require 'dentaku/token'
require 'dentaku/tokenizer'
require 'dentaku/parser'

describe Dentaku::Parser do
  it 'parses an integer literal' do
    node = parse('5')
    expect(node.value).to eq(5)
  end

  it 'performs simple addition' do
    node = parse('5 + 4')
    expect(node.value).to eq(9)
  end

  it 'compares two numbers' do
    node = parse('5 < 4')
    expect(node.value).to eq(false)
  end

  it 'calculates unary percentage' do
    node = parse('5%')
    expect(node.value).to eq(0.05)
  end

  it 'calculates bitwise OR' do
    node = parse('2|3')
    expect(node.value).to eq(3)

    node = parse('(5 | 2) + 1')
    expect(node.value).to eq(8)
  end

  it 'performs multiple operations in one stream' do
    node = parse('5 * 4 + 3')
    expect(node.value).to eq(23)
  end

  it 'respects order of operations' do
    node = parse('5 + 4*3')
    expect(node.value).to eq(17)
  end

  it 'respects grouping by parenthesis' do
    node = parse('(5 + 4) * 3')
    expect(node.value).to eq(27)
  end

  it 'evaluates functions' do
    node = parse('IF(5 < 4, 3, 2)')
    expect(node.value).to eq(2)
  end

  it 'parses multiple zero-argument functions in sequence' do
    node = parse('count() + count()') # count() without arguments returns 0
    expect(node.value).to eq(0)
  end

  it 'represents formulas with variables' do
    node = parse('5 * x')
    expect { node.value }.to raise_error(Dentaku::UnboundVariableError)
    expect(node.value("x" => 3)).to eq(15)
  end

  it 'evaluates access into data structures' do
    node = parse('a[1]')
    expect { node.value }.to raise_error(Dentaku::UnboundVariableError)
    expect(node.value("a" => [1, 2, 3])).to eq(2)
  end

  it 'evaluates access directly on array literal' do
    expect(parse('{10, 20, 30}[0]').value).to eq(10)
    expect(parse('{10, 20, 30}[-1]').value).to eq(30)
  end

  it 'evaluates boolean expressions' do
    node = parse('true AND false')
    expect(node.value).to eq(false)
  end

  it 'evaluates a case statement' do
    node = parse('CASE x WHEN 1 THEN 2 WHEN 3 THEN 4 END')
    expect(node.value("x" => 3)).to eq(4)
  end

  it 'evaluates a nested case statement with case-sensitivity' do
    node = parse('CASE x WHEN 1 THEN CASE Y WHEN "A" THEN 2 WHEN "B" THEN 3 END END', { case_sensitive: true }, { case_sensitive: true })
    expect(node.value("x" => 1, "y" => "A", "Y" => "B")).to eq(3)
  end

  it 'evaluates a case statement with an unparenthesized operation as switch' do
    node = parse('CASE a % 5 WHEN 0 THEN a ELSE b END')
    expect(node.value("a" => 10, "b" => 1)).to eq(10)
    expect(node.value("a" => 7, "b" => 1)).to eq(1)
  end

  it 'evaluates a case statement with a comparator as switch' do
    node = parse('CASE a > 5 WHEN true THEN a ELSE b END')
    expect(node.value("a" => 10, "b" => 1)).to eq(10)
  end

  it 'parses every binary operator in a WHEN clause' do
    %w[+ - * / % ^ | & << >> < > <= >= = != AND OR XOR && ||].each do |operator|
      clause = "a #{operator} b"
      node = parse("CASE x WHEN #{clause} THEN 2 WHEN 1 THEN 3 END")

      expect(node.conditions.length).to eq(2), clause
      expect(node.conditions.first.when.node).to be_a(parse(clause).class), clause
    end
  end

  it 'evaluates a combinator in a WHEN clause' do
    node = parse('CASE true WHEN a OR b THEN 1 WHEN a = b AND NOT a THEN 2 END')
    expect(node.value('a' => false, 'b' => true)).to eq(1)
    expect(node.value('a' => false, 'b' => false)).to eq(2)
  end

  it 'evaluates arrays' do
    node = parse('{}')
    expect(node.value).to eq([])

    node = parse('{1, 2, 3}')
    expect(node.value).to eq([1, 2, 3])

    node = parse('{1, 2, 3} + {4,5,6}')
    expect(node.value).to eq([1, 2, 3, 4, 5, 6])

    node = parse('{1, 2, 3} - {2,3}')
    expect(node.value).to eq([1])

    node = parse('{{1, 2}, {3, 4}}')
    expect(node.value).to eq([[1, 2], [3, 4]])
  end

  it 'parses operators of any precedence in CASE clauses' do
    ['or', '|', '&', '<<', '>>'].each do |op|
      node = parse("CASE x WHEN a #{op} b THEN 2 ELSE 3 END")
      expect(node.conditions.length).to eq(1)
    end

    node = parse('CASE true WHEN a OR b THEN 2 END')
    expect(node.value('a' => true, 'b' => false)).to eq(2)
  end

  it 'parses an empty array after another operand' do
    expect(parse('a = {}').value('a' => [])).to eq(true)
    expect(parse('{1} + {}').value).to eq([1])
    expect(parse('COUNT(1, {})').value).to eq(2)
  end

  it 'accepts any number of arguments for a function class without parameter counts' do
    function = Class.new(Dentaku::AST::Function) do
      def self.min_param_count; end

      def self.max_param_count; end
    end
    registry = Dentaku::AST::FunctionRegistry.new
    registry.register_class(:uncounted, function)

    expect(parse('UNCOUNTED(1, 2)', function_registry: registry).args.length).to eq(2)
  end

  context 'invalid expression' do
    it 'rejects operators that are not between their operands' do
      ['1 2 +', '+ 1 2', 'a b =', '{1 2', '{1 2}', '2 2 ['].each do |expression|
        expect { parse(expression) }.to raise_error(Dentaku::ParseError), expression
      end
    end

    it 'rejects operands with no comma or operator between them' do
      expect { parse('MAX(1 2)') }.to raise_error(Dentaku::ParseError, 'Invalid statement')
      expect { parse('IF(true 1, 2)') }.to raise_error(Dentaku::ParseError, 'Invalid statement')
    end

    it 'rejects trailing commas and empty groups without calling them unbalanced' do
      ['ABS(2,)', 'MAX(1,)', '{1, }', '()', '1 + ()'].each do |expression|
        expect { parse(expression) }.to raise_error(Dentaku::ParseError, 'Invalid statement'), expression
      end
    end

    it 'rejects unclosed brackets and repeated CASE keywords' do
      ['a[1', '(a[1)', '{1, 2'].each do |expression|
        expect { parse(expression) }.to raise_error(Dentaku::ParseError, 'Unbalanced bracket'), expression
      end

      ['CASE x WHEN WHEN 1 THEN 2 END', 'CASE x WHEN 1 THEN THEN 2 END'].each do |expression|
        expect { parse(expression) }.to raise_error(Dentaku::ParseError), expression
      end
    end

    it 'reports an arity error against the function that has it' do
      expect { parse('1 + ABS()') }.to raise_error(Dentaku::ParseError, /Abs has too few operands \(given 0, expected 1\)/)
      expect { parse('1 + ABS(1, 2)') }.to raise_error(Dentaku::ParseError, /Abs has too many operands \(given 2, expected 1\)/)
    end

    it 'raises a parse error when nesting exhausts the stack' do
      tokens = Dentaku::Tokenizer.new.tokenize('(1)')
      tokens = [tokens[0]] * 100_000 + [tokens[1]] + [tokens[2]] * 100_000

      expect { described_class.new(tokens).parse }.to raise_error(Dentaku::ParseError, /nested too deeply/)
      expect {
        Fiber.new { described_class.new(tokens).parse }.resume
      }.to raise_error(Dentaku::ParseError, /nested too deeply/)
    end

    it 'raises a parse error for bad math' do
      expect {
        parse("5 * -")
      }.to raise_error(Dentaku::ParseError)
    end

    it 'raises a parse error for bad logic' do
      expect {
        parse("TRUE AND")
      }.to raise_error(Dentaku::ParseError)
    end

    it 'preserves the node-level message for incompatible operands' do
      expect {
        parse('"hello" + 1')
      }.to raise_error(
        Dentaku::ParseError,
        /requires operands that are numeric or compatible types, not string/
      )
    end

    it 'preserves the node-level message for non-logical combinator operands' do
      expect {
        parse('1 AND 2')
      }.to raise_error(Dentaku::ParseError, /requires logical operands/)
    end

    it 'raises a parse error for too many operands' do
      expect {
        parse("IF(1, 0, IF(1, 2, 3, 4))")
      }.to raise_error(Dentaku::ParseError)

      expect {
        parse("CASE a WHEN 1 THEN true ELSE THEN IF(1, 2, 3, 4) END")
      }.to raise_error(Dentaku::ParseError)
    end

    it 'raises a parse error for bad grouping structure' do
      expect {
        parse(",")
      }.to raise_error(Dentaku::ParseError)

      expect {
        parse("5, x")
        described_class.new([five, comma, x]).parse
      }.to raise_error(Dentaku::ParseError)

      expect {
        parse("5 + 5, x")
      }.to raise_error(Dentaku::ParseError)

      expect {
        parse("{1, 2, }")
      }.to raise_error(Dentaku::ParseError)

      expect {
        parse("CONCAT('1', '2', )")
      }.to raise_error(Dentaku::ParseError)
    end

    it 'raises parse errors for malformed case statements' do
      expect {
        parse("CASE a when 'one' then 1")
      }.to raise_error(Dentaku::ParseError)

      expect {
        parse("case a whend 'one' then 1 end")
      }.to raise_error(Dentaku::ParseError)

      expect {
        parse("CASE a WHEN 'one' THEND 1 END")
      }.to raise_error(Dentaku::ParseError)

      expect {
        parse("CASE a when 'one' then end")
      }.to raise_error(Dentaku::ParseError)
    end

    it 'raises a parse error when trying to access an undefined function' do
      expect {
        parse("undefined()")
      }.to raise_error(Dentaku::ParseError)
    end

    it 'raises a parse error for an unbalanced closing parenthesis' do
      # the tokenizer catches unbalanced parentheses in a string expression,
      # so exercise the parser directly with a hand-built token list
      rparen = Dentaku::Token.new(:grouping, :close)
      expect {
        described_class.new([rparen]).parse
      }.to raise_error(Dentaku::ParseError)
    end
  end

  it "evaluates explicit 'NULL' as nil" do
    node = parse("NULL")
    expect(node.value).to eq(nil)
  end

  private

  def parse(expr, parser_options = {}, tokenizer_options = {})
    tokens = Dentaku::Tokenizer.new.tokenize(expr, tokenizer_options)
    described_class.new(tokens, parser_options).parse
  end
end
