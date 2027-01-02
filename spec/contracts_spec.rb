require 'spec_helper'
require 'dentaku'

# Runs every binary operator and every built-in function over a fixed list of
# awkward values. New functions are covered as soon as they're registered.
describe 'evaluation contracts' do
  # built fresh for each evaluation, so that one can't affect the next
  def awkward_values
    [
      0, 1, -1, 2, 1.5, -0.0, BigDecimal('0.1'), 3r, 2**40, 2**64, -2**64, 1e300, BigDecimal('1e400'),
      Float::INFINITY, -Float::INFINITY, Float::NAN, BigDecimal('NaN'),
      +'', +'hi', +'42', +'é', nil, true, false,
      [], [0], [3, 1, 2], [0.1, 0.1, 0.1], [+'b', +'a'], [[1], [2]], {}, { a: +'x' }, [{ a: 1 }, {}],
      Date.new(2024, 2, 29), Time.utc(2024, 2, 29), DateTime.new(2024, 2, 29)
    ]
  end

  def finite?(value)
    case value
    when Array then value.all? { |v| finite?(v) }
    when Hash  then value.values.all? { |v| finite?(v) }
    when Numeric then !value.respond_to?(:finite?) || value.finite?
    else true
    end
  end

  def nan?(value)
    value.is_a?(Array) ? value.any? { |v| nan?(v) } : value.respond_to?(:nan?) && value.nan?
  end

  def violation(formula, data)
    before = data.inspect
    result = begin
      calculator.evaluate!(formula, data)
    rescue Dentaku::Error
      nil
    rescue StandardError, NoMemoryError, SystemStackError => e
      return "#{formula} leaks #{e.class} (#{e.message[0, 60]}) for #{before}"
    end

    return "#{formula} changes its input from #{before} to #{data.inspect}" if data.inspect != before

    "#{formula} returns NaN for #{before}" if nan?(result) && finite?(data.values)
  end

  def violations(formula, arity)
    count = awkward_values.length
    return [violation(formula, {})].compact if arity.zero?

    (0...count).to_a.repeated_permutation([arity, 2].min).filter_map do |i, j|
      data = { x: awkward_values[i] }
      data[:y] = awkward_values[j] if j
      violation(formula, data)
    end
  end

  # one example for each kind of violation is enough to report
  def expect_none(found)
    examples = found.uniq { |message| message[/\A.*?(leaks \S+|changes|returns NaN)/] }
    expect(examples).to be_empty, examples.join("\n")
  end

  let(:calculator) { Dentaku::Calculator.new(cache_ast: true) }

  %w[+ - * / % ^ | & << >> < <= > >= = != AND OR XOR].each do |operator|
    it "holds for the #{operator} operator" do
      expect_none(violations("x #{operator} y", 2))
    end
  end

  it 'holds for the unary operators, indexing and member access' do
    expect_none(['-x', '!x', 'x%', '(x).a', 'IF(x, 1, 2)', 'CASE x WHEN 1 THEN 2 ELSE 3 END'].flat_map { |f| violations(f, 1) })
    expect_none(['x[y]', 'CASE x WHEN y THEN 1 ELSE 2 END'].flat_map { |f| violations(f, 2) })
  end

  # functions whose arguments aren't all plain values
  special = {
    'all'      => ['ALL(x, i, i = y)'],
    'any'      => ['ANY(x, i, i = y)'],
    'filter'   => ['FILTER(x, i, i = y)'],
    'map'      => ['MAP(x, i, i)', 'MAP(x, i, i + y)'],
    'pluck'    => ['PLUCK(x, "a")', 'PLUCK(x, "a", y)'],
    'reduce'   => ['REDUCE(x, memo, i, memo + i, y)', 'REDUCE(x, memo, i, i)'],
    'duration' => ['DURATION(x, day)', 'DURATION(x, y)', 'DURATION(x, "day")', 'y + DURATION(x, day)',
                   'y - DURATION(x, month)', 'y + DURATION(x, year)'],
  }

  Dentaku::AST::Function.registry.each do |name, function|
    it "holds for #{name.upcase}" do
      formulas = special.fetch(name) do
        min = function.arity || function.min_param_count
        max = function.arity || function.max_param_count
        # a third argument reuses y
        (min..[max, [min, 3].max].min).map { |n| "#{name}(#{%w[x y y y].first(n).join(', ')})" }
      end

      expect_none(formulas.flat_map { |formula| violations(formula, formula.scan(/\b[xy]\b/).uniq.length) })
    end
  end

  # bugs the sweep and spec/property/grammar_spec.rb have found
  {
    'XOR(true, false) AND true'               => true,
    'ANY({1, 2}, x, x > 1) AND true'          => true,
    'ALL({1, 2}, x, x > 1) OR false'          => false,
    '(CASE 1 WHEN 1 THEN true END) AND true'  => true,
    'NOT {false}[0]'                          => true,
    'ROUNDUP(2024-03-01 - 2024-01-01, -1)'    => 60,
    'ROUNDUP(2024-01-01 - 2024-03-01, -1)'    => -60,
    'ROUNDDOWN(2024-03-01 - 2024-01-01, -3)'  => 0,
    'CASE date WHEN nan THEN 1 ELSE 2 END'    => 2,
    'SWITCH(date, nan, 1, 2)'                 => 2,
    'IF(false, XOR(true, false), 5) + 1'      => 6,
    '-IF(false, ALL({1}, x, x > 0), 5)'       => -5,
    'ROUNDDOWN(5, -3000000000)'               => 0,
    'LEFT("hi", 9223372036854775807)'         => 'hi',
    'RIGHT("hi", 9223372036854775807)'        => 'hi',
    'MID("hi", 1, 9223372036854775807)'       => 'hi'
  }.each do |formula, expected|
    it "evaluates #{formula}" do
      expect(calculator.evaluate!(formula, date: Date.new(2024, 1, 1), nan: Float::NAN)).to eq(expected)
    end
  end

  ['date + inf', 'date + DURATION(inf, day)', 'list[inf]', 'list[1e30]', 'MAX(1, nan)', 'MIN(1, nan)', 'SIN(1e400)',
   'ROUND(5.5, 1000000000000)', 'ROUNDUP(5.5, 1000000000000)', 'LEFT("hi", inf)',
   '(2024-03-01 - 2024-01-01) ^ 1000000000000', '{1} * 1000000000000', 'MID("hi", 1e30, 1)'].each do |formula|
    it "raises Dentaku::ArgumentError for #{formula}" do
      data = { date: Date.new(2024, 1, 1), inf: Float::INFINITY, nan: Float::NAN, list: [1, 2] }
      expect { calculator.evaluate!(formula, data) }.to raise_error(Dentaku::ArgumentError)
    end
  end
end
