require 'spec_helper'
require 'dentaku'

describe Dentaku::AST::Bitwise do
  let(:calculator) { Dentaku::Calculator.new }

  it 'rejects shift counts that are not finite' do
    ['1 << x', '1 >> x', '0 << x', 'd >> x'].each do |formula|
      [Float::INFINITY, -Float::INFINITY, Float::NAN, BigDecimal('NaN')].each do |x|
        data = { x: x, d: Date.new(2027, 3, 15) }
        expect { calculator.evaluate!(formula, data) }.to raise_error(Dentaku::ArgumentError), "#{formula} #{x}"
        expect(calculator.evaluate(formula, data)).to be_nil
      end
    end
  end
end

describe Dentaku::AST::BitwiseShiftLeft do
  let(:calculator) { Dentaku::Calculator.new }

  it 'shifts integers' do
    expect(calculator.evaluate!('x << 3', x: 5)).to eq(40)
  end

  it 'moves a date back by months' do
    expect(calculator.evaluate!('x << 1', x: Date.new(2027, 3, 15))).to eq(Date.new(2027, 2, 15))
    expect(calculator.evaluate!('2027-03-15 << 1').to_date).to eq(Date.new(2027, 2, 15))
  end

  # Ruby's String#<< and Array#<< append in place
  { 'a string' => 'hi', 'a numeric string' => '5', 'an array' => [1, 2] }.each do |type, value|
    it "rejects #{type} without modifying it" do
      x = value.dup

      expect { calculator.evaluate!('x << 65', x: x) }.to raise_error(Dentaku::ArgumentError, /requires integer operands/)
      expect(calculator.evaluate('x << 65', x: x)).to be_nil
      expect(x).to eq(value)
    end
  end

  it 'does not leak the RangeError Ruby raises for an invalid character code' do
    expect { calculator.evaluate!('x << 16785442', x: +'hi') }.to raise_error(Dentaku::ArgumentError)
  end
end
