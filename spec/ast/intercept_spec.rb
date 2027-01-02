require 'spec_helper'
require 'dentaku/ast/functions/intercept'
require 'dentaku'

describe 'Dentaku::AST::Function::Intercept' do
  it 'returns the correct intercept for given x and y arrays' do
    x_values = [-1, 8, 8,  13, 3, 15]
    y_values = [6, 13, 15, 10, 11, 10]
    result = Dentaku('INTERCEPT(xs, ys)', xs: x_values, ys: y_values)
    expect(result).to be_within(0.001).of(9.437)
  end

  it 'takes the x values first, unlike Excel' do
    expect(Dentaku!('INTERCEPT({1, 2, 3}, {12, 14, 16})')).to eq(10)
  end

  context 'checking errors' do
    it 'raises an error if arguments are not arrays' do
      expect { Dentaku!("INTERCEPT(1, 2)") }.to raise_error(Dentaku::ArgumentError)
    end

    it 'raises an error if the arrays are not of equal length' do
      x_values = [1, 2, 3]
      y_values = [2, 3, 5, 4]
      expect { Dentaku!("INTERCEPT(x, y)", x: x_values, y: y_values) }.to raise_error(Dentaku::ArgumentError)
    end

    it 'raises an error if only one of the arrays is empty' do
      expect { Dentaku!("INTERCEPT(x, y)", x: [], y: [2, 3]) }.to raise_error(Dentaku::ArgumentError, /equal length/)
    end

    # [0.1] * 3 has a mean that isn't exactly 0.1, so its variance isn't zero
    {
      'both arrays are empty'    => [[], []],
      'there is only one point'  => [[2], [5]],
      'the x values are equal'   => [[2, 2.0, '2'], [1, 3, 5]],
      'rounding hides equal x values' => [[0.1] * 3, [1, 2, 3]],
    }.each do |condition, (x_values, y_values)|
      it "raises an error if #{condition}" do
        expect { Dentaku!("INTERCEPT(x, y)", x: x_values, y: y_values) }
          .to raise_error(Dentaku::ArgumentError, /at least two different x values/)
        expect(Dentaku("INTERCEPT(x, y)", x: x_values, y: y_values)).to be_nil
      end
    end

    it 'accepts equal y values' do
      expect(Dentaku!('INTERCEPT({1, 2}, {3, 3})')).to eq(3)
    end
  end
end
