require 'spec_helper'
require 'dentaku'

describe Dentaku::SyntaxDeprecation do
  let(:calculator) { Dentaku::Calculator.new }

  before do
    Dentaku.silence_deprecations = false
    Dentaku.instance_variable_get(:@issued_deprecations).clear
  end

  after { Dentaku.silence_deprecations = true }

  {
    '1 2 +'                          => 'missing operator or comma before `2`',
    '+ 1 2'                          => 'missing value before `+`',
    'ABS(2,)'                        => 'missing value before `)`',
    'MAX((1, 2))'                    => 'misplaced `,`',
    'a[1'                            => 'unclosed `[`',
    '{1, 2'                          => 'unclosed `{`',
    'CASE a WHEN WHEN 1 THEN 2 END'  => 'missing value before `WHEN`',
    'ATAN2(ABS(1, 2))'               => 'wrong number of arguments for `ABS(...)`',
    'ABS(1, {})'                     => '`{}` after another value',
  }.each do |formula, problem|
    it "warns that 5.0 will not accept #{formula}" do
      expect { calculator.ast(formula) }.to output(
        "[DEPRECATION] Dentaku: 5.0 will not accept this formula as written: #{problem} in `#{formula}`\n"
      ).to_stderr
    end
  end

  [
    '', '-a + 5% * (b - 1)', 'a % -2', 'NOT a AND !b', 'COUNT()', 'MAX(1, COUNT(), {1, 2})', '{}', '{}[0]',
    '{{1}, {2}}[0][1]', '(a).b.c', 'IF(a, (b), {1}[0])', 'PLUCK(a, "b", 1)', 'x > 5% OR (y)',
    'CASE a + 1 WHEN b OR c THEN CASE 1 WHEN 1 THEN 2 END WHEN 2 THEN 3 ELSE -4 END + 1',
  ].each do |formula|
    it "does not warn about #{formula.inspect}" do
      expect { calculator.ast(formula) }.not_to output.to_stderr
    end
  end

  it 'checks the arguments of custom functions' do
    calculator.add_function(:double, :numeric, ->(a) { a * 2 })
    calculator.add_function(:pair, :numeric, ->(a, b = 1) { a + b })

    expect { calculator.ast('PAIR(1) + PAIR(1, 2)') }.not_to output.to_stderr
    expect { calculator.ast('ATAN2(DOUBLE(1, 2))') }.to output(/wrong number of arguments for `DOUBLE\(/).to_stderr
  end

  it 'still evaluates the formula, and warns once' do
    expect { expect(calculator.evaluate!('ABS(-2,)')).to eq(2) }.to output(/DEPRECATION/).to_stderr
    expect { calculator.evaluate!('ABS(-2,)') }.not_to output.to_stderr
  end

  it 'prints the formula on one line' do
    expect { calculator.ast("1 +\n  ABS(2,)") }.to output(/in `1 \+ ABS\(2,\)`\n\z/).to_stderr
  end

  it 'accepts function tokens whose raw value is not a string' do
    function = Dentaku::Token.new(:function, :abs, :abs)
    tokens = [function, *token_stream(:open, 1, :close)]
    expect(described_class.new(tokens, Dentaku::AST::FunctionRegistry.new).problem).to be_nil
  end

  it 'can be silenced' do
    Dentaku.silence_deprecations = true
    expect { calculator.ast('ABS(2,)') }.not_to output.to_stderr
  end
end
