require 'spec_helper'
require 'dentaku'

describe Dentaku::AST::BitwiseShiftLeft do
  let(:calculator) { Dentaku::Calculator.new }

  it 'shifts integers' do
    expect(calculator.evaluate!('x << 3', x: 5)).to eq(40)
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
