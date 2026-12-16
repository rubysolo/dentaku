require 'spec_helper'
require 'dentaku'

describe Dentaku::AST::FunctionRegistry do
  let(:registry) { described_class.new }

  describe '#register' do
    it 'returns the function class it stores' do
      function = registry.register(:stored, :numeric, ->(x) { x })

      expect(function).to be < Dentaku::AST::Function
      expect(registry.get(:stored)).to equal(function)
      expect(registry['stored']).to equal(function)
      expect(registry.fetch('stored')).to equal(function)
      expect(registry.values).to eq([function])
      expect(registry.each.to_a).to eq([['stored', function]])
    end

    it 'keeps the attributes of each function apart' do
      callback = ->(args) { args }
      first = registry.register(:first_fn, :numeric, ->(x, y = 0) { x + y }, callback, volatile: true)
      second = registry.register(:second_fn, :string, ->(*args) { args.join })

      expect(first).to have_attributes(
        name: 'first_fn', to_s: 'Dentaku::AST::Function::First_fn', inspect: 'Dentaku::AST::Function::First_fn',
        type: :numeric, callback: callback, volatile?: true, arity: nil, min_param_count: 1, max_param_count: 2
      )
      expect(second).to have_attributes(
        name: 'second_fn', to_s: 'Dentaku::AST::Function::Second_fn', inspect: 'Dentaku::AST::Function::Second_fn',
        type: :string, callback: nil, volatile?: false, arity: nil, min_param_count: 0, max_param_count: Float::INFINITY
      )
    end

    it 'replaces an earlier function with the same name' do
      calculator = Dentaku::Calculator.new
      calculator.add_function(:replaced, :numeric, ->(x) { x + 1 })
      expect(calculator.evaluate!('REPLACED(1)')).to eq(2)

      calculator.add_function(:replaced, :numeric, ->(x, y) { x * y })
      expect(calculator.evaluate!('REPLACED(3, 4)')).to eq(12)
    end

    it 'gives the constant to the first function registered with a name' do
      first = registry.register(:claimed, :numeric, ->(x) { x })
      described_class.new.register(:claimed, :numeric, ->(x) { x * 2 })

      expect(Dentaku::AST::Function::Claimed).to equal(first)
    end

    it 'supports marshaling a call to a custom function' do
      calculator = Dentaku::Calculator.new
      calculator.add_function(:marshaled, :numeric, ->(x) { x * 2 })
      ast = Marshal.load(Marshal.dump(calculator.ast('MARSHALED(21)')))

      expect(ast.value).to eq(42)
    end
  end

  it 'does not rename the class the generated functions inherit from' do
    expect(Dentaku::AST::RegisteredFunction.name).to eq('Dentaku::AST::RegisteredFunction')
    expect(Dentaku::AST::RegisteredFunction.to_s).to eq('Dentaku::AST::RegisteredFunction')
  end
end
