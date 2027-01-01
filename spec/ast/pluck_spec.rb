require 'spec_helper'
require 'dentaku/ast/functions/pluck'
require 'dentaku'

describe Dentaku::AST::Pluck do
  let(:calculator) { Dentaku::Calculator.new }

  it 'operates on each value in an array' do
    result = Dentaku('PLUCK(users, age)', users: [
      {name: "Bob",  age: 44},
      {name: "Jane", age: 27}
    ])
    expect(result).to eq([44, 27])
  end

  it 'allows specifying a default for missing values' do
    result = Dentaku!('PLUCK(users, age, -1)', users: [
      {name: "Bob"},
      {name: "Jane", age: 27}
    ])
    expect(result).to eq([-1, 27])
  end

  it 'returns nil if pluck key is missing from a hash' do
    result = Dentaku!('PLUCK(users, age)', users: [
      {name: "Bob"},
      {name: "Jane", age: 27}
    ])
    expect(result).to eq([nil, 27])
  end

  it 'works with an empty array' do
    result = Dentaku('PLUCK(users, age)', users: [])
    expect(result).to eq([])
  end

  it 'accepts quoted keys without changing their case' do
    users = [{ "Full Name" => "Sam" }, { "full name" => "Pat" }]
    expect(calculator.evaluate!('PLUCK(users, "Full Name", "unknown")', users: users)).to eq(["Sam", "unknown"])
    expect(calculator.evaluate!('PLUCK(users, "age")', users: [{age: 27}])).to eq([27])
  end

  it 'accepts a numeric key' do
    expect(calculator.evaluate!('PLUCK(items, 1)', items: [{1 => 2}, {"1" => 3}])).to eq([2, 3])
  end

  it 'accepts a decimal key' do
    items = [{1.5 => 2}, {"1.5" => 3}, {BigDecimal("1.5") => 4}, {2.5 => 5}]
    expect(calculator.evaluate!('PLUCK(items, 1.5, 0)', items: items)).to eq([2, 3, 4, 0])
  end

  it 'keeps treating an unquoted identifier as a key even when it is bound' do
    expect(calculator.evaluate!('PLUCK(users, age)', users: [{age: 27}], age: "other")).to eq([27])
  end

  it 'tracks the collection and default as dependencies, but not a literal key' do
    expect(calculator.dependencies('PLUCK(users, "age", fallback)')).to match_array(%w[users fallback])
  end

  it 'rejects an expression in place of a key' do
    expect { calculator.evaluate!('PLUCK(users, 1 + 1)', users: []) }.to raise_error(Dentaku::ParseError)
  end

  describe 'bare key deprecation' do
    before do
      Dentaku.silence_deprecations = false
      Dentaku.instance_variable_get(:@issued_deprecations).clear
    end

    it 'warns with the normalized key as the replacement' do
      expect { calculator.ast('PLUCK(users, Age)') }.to output(
        /PLUCK\(\.\.\., age\) .* variable `age` in 5\.0\. Use PLUCK\(\.\.\., "age"\)/
      ).to_stderr
    end

    it 'suggests a replacement that returns the same result' do
      users = [{ "age" => 27, "Age" => 1 }]
      bare = nil
      expect { bare = calculator.evaluate!('PLUCK(users, Age)', users: users) }.to output(/"age"/).to_stderr
      expect(calculator.evaluate!('PLUCK(users, "age")', users: users)).to eq(bare)
    end

    it 'preserves case in the replacement when case sensitive' do
      calculator = Dentaku::Calculator.new(case_sensitive: true)
      expect { calculator.ast('PLUCK(users, Age)') }.to output(/Use PLUCK\(\.\.\., "Age"\)/).to_stderr
    end

    it 'warns once per key' do
      expect {
        3.times { calculator.evaluate!('PLUCK(users, age)', users: []) }
        calculator.evaluate!('PLUCK(users, name)', users: [])
      }.to output(/\A.*"age".*\n.*"name".*\n\z/).to_stderr
    end

    it 'does not warn for quoted or numeric keys' do
      expect {
        calculator.ast('PLUCK(users, "age")')
        calculator.ast('PLUCK(users, 1, fallback)')
      }.not_to output.to_stderr
    end

    it 'can be silenced' do
      Dentaku.silence_deprecations = true
      expect { calculator.ast('PLUCK(users, age)') }.not_to output.to_stderr
    end
  end

  it 'raises argument error if a non array of hashes is passed as collection' do
    expect { calculator.evaluate!('PLUCK({1, 2, 3}, age)') }.to raise_error(
      Dentaku::ArgumentError, 'PLUCK() requires first argument to be an array of hashes'
    )
  end
end
