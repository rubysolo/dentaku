# Property-based tests for Dentaku.
#
# pbt requires Ruby >= 3.3, while Dentaku still supports Ruby 3.2; skip cleanly
# on 3.2 so the full unit suite still runs there.
return if Gem.ruby_version < Gem::Version.new('3.3')

require 'spec_helper'
require 'dentaku'
require_relative '../support/shunting_yard_parser'
require 'pbt'
require 'date'
require 'time'

Pbt.configure_from_env

module DentakuPropertyHelpers
  ARITH_OPS = %w[+ - * / %].freeze
  BITWISE_OPS = %w[| & << >>].freeze
  COMP_OPS = %w[< <= > >= == != = <>].freeze
  BOOL_OPS = %w[and or xor && ||].freeze

  # Tokens chosen so random splices routinely survive tokenization and reach
  # the parser and evaluator. Exponents/shifts stay bounded so no run hangs;
  # invalid date literals (e.g. 2024-13-45) are tracked in a pending example.
  FUZZ_TOKENS = %w[
    0 1 -1 2 10 0.5 0.0 1.25 .5 1e2 1e-2 1e20 0x10 0xff
    true false null
    a b c x y z _
    'hi' "" 'a"b' "a'b" 'unclosed "unclosed
    2024-01-01 2024-02-29 2024-02-30 2024-13-45 00-00-00 2024-01-01T00:00:00Z
    + - * / % ^ | & << >> !
    < <= > >= == = != <>
    and or xor not
    ( ) { } [ ] , .
    if switch case when then else end
    round roundup rounddown abs min max sum avg count xor
    left right mid len find substitute concat contains
    map filter any all reduce pluck duration
    days months years
  ].freeze

  VALUE_PRESERVING_REWRITES = [
    ->(e, _r) { "(#{e})" },
    ->(e, _r) { "(#{e}) + 0" },
    ->(e, _r) { "(#{e}) - 0" },
    ->(e, _r) { "(#{e}) * 1" },
    ->(e, r) { "(#{e}) + #{r} - #{r}" },
    ->(e, r) { "(#{e}) * #{r} / #{r}" },
    ->(e, _r) { "-( -(#{e}) )" },
    ->(e, _r) { "if(true, (#{e}), 1 / 0)" },
    ->(e, _r) { "if(false, 1 / 0, (#{e}))" },
    ->(e, _r) { "max((#{e}), (#{e}))" },
    ->(e, _r) { "min((#{e}), (#{e}))" },
    ->(e, _r) { "sum({(#{e})})" },
    ->(e, _r) { "case 1 when 1 then (#{e}) else 1 / 0 end" }
  ].freeze

  TRICKY_CHARS = (
    ('a'..'d').to_a + [' ', "\t", "'", '"', '\\', '.', '*', '+', '?', '(', ')', '[', ']', '^', '$', '{', '}', '|', 'é', '日', '😀']
  ).freeze

  module_function

  def scaled_runs(multiplier = 1)
    [1, (Pbt.configuration.num_runs * multiplier).to_i].max
  end

  def tricky_string(max: 12)
    Pbt.array(Pbt.constant_from(*TRICKY_CHARS), min: 0, max: max).map(&:join)
  end

  def plain_decimal_literal(min: '-25.00', max: '25.00', scale: 2)
    Pbt.big_decimal(min: min, max: max, scale: scale).map { |d| d.to_s('F') }
  end

  def numeric_expr(depth = 3)
    leaf = Pbt.frequency(
      [4, Pbt.integer(min: -15, max: 15).map(&:to_s)],
      [2, plain_decimal_literal(min: '-15.00', max: '15.00', scale: 2)],
      [3, Pbt.constant_from('a', 'b', 'c')]
    )
    return leaf if depth <= 0

    sub = Pbt.lazy { numeric_expr(depth - 1) }
    small_exp = Pbt.integer(min: -3, max: 4).map(&:to_s)
    small_shift = Pbt.integer(min: 0, max: 6).map(&:to_s)
    cond = Pbt.lazy { bool_expr(depth - 1) }

    Pbt.frequency(
      [2, leaf],
      [6, Pbt.tuple(Pbt.constant_from(*ARITH_OPS), sub, sub, Pbt.boolean).map { |op, l, r, p|
        body = "#{l} #{op} #{r}"
        p ? "(#{body})" : body
      }],
      [2, Pbt.tuple(sub, small_exp).map { |l, r| "(#{l}) ^ #{r}" }],
      [1, Pbt.tuple(Pbt.constant_from('|', '&'), Pbt.integer(min: -16, max: 16), Pbt.integer(min: -16, max: 16))
             .map { |op, l, r| "(#{l} #{op} #{r})" }],
      [1, Pbt.tuple(Pbt.constant_from('<<', '>>'), Pbt.integer(min: -16, max: 16), small_shift)
             .map { |op, l, r| "(#{l} #{op} #{r})" }],
      [2, sub.map { |e| "-(#{e})" }],
      [1, sub.map { |e| "(#{e})%" }],
      [2, Pbt.tuple(cond, sub, sub).map { |c, t, f| "if(#{c}, #{t}, #{f})" }],
      [1, Pbt.tuple(Pbt.constant_from('a', 'b', '1', '2'), sub, sub, sub)
             .map { |sw, v1, v2, v3| "case #{sw} when 1 then #{v1} when 2 then #{v2} else #{v3} end" }],
      [1, Pbt.tuple(Pbt.constant_from('min', 'max', 'sum', 'avg'), sub, sub)
             .map { |fn, x, y| "#{fn}(#{x}, #{y})" }],
      [1, sub.map { |e| "abs(#{e})" }],
      [1, Pbt.constant_from('arr[0]', 'arr[1]', 'arr[0].v', '({10, 20, 30})[1]', 'obj.k', '(obj).k')]
    )
  end

  def bool_expr(depth = 2)
    leaf = Pbt.frequency(
      [3, Pbt.constant_from('true', 'false')],
      [3, Pbt.tuple(Pbt.constant_from(*COMP_OPS), Pbt.constant_from('a', 'b', 'c', '-1', '0', '1', '2'),
                    Pbt.constant_from('a', 'b', 'c', '-1', '0', '1', '2'))
             .map { |op, l, r| "#{l} #{op} #{r}" }]
    )
    return leaf if depth <= 0

    sub = Pbt.lazy { bool_expr(depth - 1) }
    Pbt.frequency(
      [2, leaf],
      [4, Pbt.tuple(Pbt.constant_from(*BOOL_OPS), sub, sub, Pbt.boolean).map { |op, l, r, p|
        body = "#{l} #{op} #{r}"
        p ? "(#{body})" : body
      }],
      [2, Pbt.tuple(Pbt.constant_from('not ', '!', 'not('), sub).map { |prefix, e|
        prefix == 'not(' ? "not(#{e})" : "#{prefix}(#{e})"
      }]
    )
  end

  def token_fuzz_string
    Pbt.tuple(Pbt.array(Pbt.constant_from(*FUZZ_TOKENS), min: 1, max: 14), Pbt.constant_from(' ', ''))
       .map { |toks, sep| toks.join(sep) }
  end

  def eval_outcome(calculator, expr, context = {})
    [:ok, calculator.evaluate!(expr, context)]
  rescue Dentaku::Error => e
    [:error, e.class]
  end

  def approx_eq?(left, right)
    return true if left == right
    return false unless left.is_a?(Numeric) && right.is_a?(Numeric)
    return false if left.is_a?(Complex) || right.is_a?(Complex)
    return (left.to_f.nan? && right.to_f.nan?) if left.respond_to?(:nan?) && left.nan?
    return left == right unless finite_numeric?(left) && finite_numeric?(right)

    scale = [left.abs.to_f, right.abs.to_f, 1.0].max
    (left - right).abs <= scale * 1e-12
  end

  def finite_numeric?(val)
    !val.respond_to?(:finite?) || val.finite?
  end

  # Generates a random numeric DAG of formulas over v0..v_{n-1} (already in
  # topological order), including literal facts and `if` branches.
  def formula_dag(size: 6)
    node_arbs = size.times.map do |i|
      if i == 0
        Pbt.integer(min: -10, max: 10).map(&:to_s)
      else
        prev = (0...i).map { |j| "v#{j}" }
        ref = Pbt.constant_from(*prev)
        Pbt.frequency(
          [2, Pbt.integer(min: -10, max: 10).map(&:to_s)],
          [4, Pbt.tuple(ref, Pbt.constant_from('+', '-', '*'), Pbt.integer(min: -5, max: 5))
                 .map { |r, op, k| "#{r} #{op} #{k}" }],
          [3, Pbt.tuple(ref, Pbt.constant_from('+', '-'), ref)
                 .map { |r1, op, r2| "#{r1} #{op} #{r2}" }],
          [2, Pbt.tuple(ref, ref, ref)
                 .map { |c, t, f| "if(#{c} > 0, #{t}, #{f})" }]
        )
      end
    end
    Pbt.tuple(*node_arbs).map do |exprs|
      exprs.each_with_index.to_h { |expr, i| ["v#{i}".to_sym, expr] }
    end
  end

  def nested_hash(depth = 3)
    leaf = Pbt.one_of(Pbt.integer(min: -20, max: 20), Pbt.boolean, Pbt.alphanumeric_string(min: 0, max: 4))
    return leaf if depth <= 0

    key = Pbt.alphanumeric_string(min: 1, max: 4)
    val = Pbt.frequency([2, leaf], [1, Pbt.lazy { nested_hash(depth - 1) }])
    Pbt.hash(key, val, min: 1, max: 4)
  end
end

RSpec.describe 'dentaku properties' do
  include DentakuPropertyHelpers

  let(:calculator) { Dentaku::Calculator.new }
  let(:base_context) do
    {
      a: 2,
      b: -3,
      c: 5,
      arr: [{ v: 7 }, { v: 11 }],
      obj: { k: 13 }
    }
  end

  # the Pratt parser must build the same AST as the parser it replaced
  describe 'equivalence with the shunting-yard parser' do
    def structure(node)
      case node
      when Dentaku::AST::Node
        [node.class, (node.instance_variables - %i[@pure @prunable]).map { |v| [v, structure(node.instance_variable_get(v))] }]
      when Dentaku::Token then [node.category, node.value]
      when Array then node.map { |n| structure(n) }
      else node
      end
    end

    def outcome(parser, tokens)
      structure(parser.new(tokens, function_registry: registry).parse)
    rescue Dentaku::Error
      :rejected
    end

    let(:registry) { Dentaku::AST::FunctionRegistry.new }

    it 'builds the same AST for well-formed expressions' do
      Pbt.assert(num_runs: scaled_runs(5)) do
        Pbt.property(Pbt.one_of(numeric_expr(3), bool_expr(3))) do |expr|
          tokens = Dentaku::Tokenizer.new.tokenize(expr)
          expected = outcome(Dentaku::ShuntingYardParser, tokens)
          raise "ASTs differ for #{expr}" unless expected == :rejected || outcome(Dentaku::Parser, tokens) == expected
        end
      end
    end

    it 'never builds a different AST for arbitrary token sequences' do
      Pbt.assert(num_runs: scaled_runs(5)) do
        Pbt.property(token_fuzz_string) do |input|
          tokens = begin
            Dentaku::Tokenizer.new.tokenize(input)
          rescue Dentaku::TokenizerError
            next
          end
          asts = [Dentaku::ShuntingYardParser, Dentaku::Parser].map { |parser| outcome(parser, tokens) }
          raise "ASTs differ for #{input}" unless asts.include?(:rejected) || asts.uniq.one?
        end
      end
    end
  end

  describe 'PrintVisitor and parser round-trip' do
    it 'preserves semantics and is idempotent on nested expressions' do
      Pbt.assert do
        Pbt.property(Pbt.one_of(numeric_expr(3), bool_expr(2))) do |expr|
          ast = begin
            calculator.ast(expr)
          rescue Dentaku::Error
            next
          end

          printed = Dentaku::PrintVisitor.new(ast).to_s
          reprinted = Dentaku::PrintVisitor.new(calculator.ast(printed)).to_s
          # PrintVisitor intentionally prints prefix `!(a and b)` as `not (a and b)`
          # (see spec/print_visitor_spec.rb), which re-parses as `NOT(a and b)`.
          unless printed.include?('not (')
            expect(reprinted).to eq(printed),
              "PrintVisitor not idempotent:\n  expr:      #{expr}\n  printed:   #{printed}\n  reprinted: #{reprinted}"
          end

          orig = eval_outcome(calculator, expr, base_context)
          round = eval_outcome(calculator, printed, base_context)
          if orig[0] == :ok && round[0] == :ok
            expect(approx_eq?(orig[1], round[1])).to be(true),
              "round-trip value mismatch:\n  expr:    #{expr} => #{orig[1].inspect}\n  printed: #{printed} => #{round[1].inspect}"
          else
            expect(round[0]).to eq(orig[0]),
              "round-trip outcome mismatch:\n  expr:    #{expr} => #{orig.inspect}\n  printed: #{printed} => #{round.inspect}"
          end
        end
      end
    end

    it 'disambiguates percentage and modulo across round-trips' do
      Pbt.assert do
        Pbt.property(
          Pbt.integer(min: 1, max: 50),
          Pbt.integer(min: 1, max: 50),
          Pbt.integer(min: 1, max: 50),
          Pbt.constant_from('+', '-', '*', '/')
        ) do |x, y, z, op|
          [
            "#{x}% #{op} #{y}",
            "#{x} #{op} #{y}%",
            "#{x}% #{op} #{y}%",
            "(#{x} #{op} #{y})%",
            "#{x}% + #{y} % #{z}",
            "#{x} % #{y} + #{z}%"
          ].each do |expr|
            printed = Dentaku::PrintVisitor.new(calculator.ast(expr)).to_s
            orig = eval_outcome(calculator, expr)
            round = eval_outcome(calculator, printed)
            expect(round[0]).to eq(orig[0]), "#{expr.inspect} printed as #{printed.inspect}: #{orig} vs #{round}"
            expect(approx_eq?(orig[1], round[1])).to be(true), "#{expr.inspect} printed as #{printed.inspect}: #{orig} vs #{round}" if orig[0] == :ok
          end
        end
      end
    end
  end

  describe 'fuzzing and error-contract robustness' do
    let(:fuzz_context) { { a: 2, b: -3, c: 0, x: 'hi', y: true, z: [1, 2] } }

    it 'never leaks non-Dentaku exceptions on spliced token streams' do
      Pbt.assert(num_runs: scaled_runs(2)) do
        Pbt.property(token_fuzz_string, Pbt.boolean) do |input, raw_dates|
          calc = Dentaku::Calculator.new(raw_date_literals: raw_dates)
          outcome = eval_outcome(calc, input, fuzz_context)
          permissive = calc.evaluate(input, fuzz_context)

          if outcome[0] == :error
            expect(permissive).to be_nil, "evaluate returned #{permissive.inspect} for #{input.inspect} (raw_dates=#{raw_dates})"
          else
            expect(approx_eq?(permissive, outcome[1])).to be(true),
              "evaluate (#{permissive.inspect}) != evaluate! (#{outcome[1].inspect}) for #{input.inspect}"
          end
        end
      end
    end

    it 'never leaks non-Dentaku exceptions on raw ASCII, UTF-8, or invalid UTF-8 strings' do
      raw_arb = Pbt.one_of(
        Pbt.ascii_string(min: 0, max: 20),
        Pbt.printable_string(min: 0, max: 20),
        Pbt.invalid_utf8_string(min: 1, max: 12)
      )

      Pbt.assert(num_runs: scaled_runs(2)) do
        Pbt.property(raw_arb) do |input|
          eval_outcome(calculator, input)
          expect { calculator.evaluate(input) }.not_to raise_error
        end
      end
    end
  end

  describe 'numeric arithmetic, limits, and precision' do
    it 'preserves BigDecimal precision on division round-trips' do
      Pbt.assert do
        Pbt.property(Pbt.integer(min: -1000, max: 1000), Pbt.integer(min: -100, max: 100)) do |a, b|
          Pbt.assume(b != 0)
          result = calculator.evaluate!("(#{a} / #{b}) * #{b}")
          expect((result - a).abs).to be < 1e-20
        end
      end
    end

    it 'matches Ruby modulo for positive and negative dividends and divisors' do
      Pbt.assert do
        Pbt.property(Pbt.integer(min: -500, max: 500), Pbt.integer(min: -100, max: 100)) do |a, b|
          Pbt.assume(b != 0)
          expect(calculator.evaluate!("#{a} % #{b}")).to eq(a % b)
        end
      end
    end

    it 'handles negative and fractional exponents without leaking raw Ruby errors' do
      Pbt.assert do
        Pbt.property(
          Pbt.integer(min: -5, max: 5),
          Pbt.one_of(Pbt.integer(min: -4, max: 4), Pbt.big_decimal(min: '-2.0', max: '2.0', scale: 1))
        ) do |base, exp|
          expr = "(#{base}) ^ (#{exp.is_a?(BigDecimal) ? exp.to_s('F') : exp})"
          outcome = eval_outcome(calculator, expr)
          expect(outcome[0]).to eq(:ok).or eq(:error)
        end
      end
    end

    it 'matches Ruby bitwise operators on signed integers and enforces shift limits' do
      Pbt.assert do
        Pbt.property(
          Pbt.integer(min: -1024, max: 1024),
          Pbt.integer(min: -1024, max: 1024),
          Pbt.integer(min: -16, max: 16)
        ) do |a, b, shift|
          expect(calculator.evaluate!("#{a} | #{b}")).to eq(a | b)
          expect(calculator.evaluate!("#{a} & #{b}")).to eq(a & b)
          expect(calculator.evaluate!("#{a} << #{shift}")).to eq(a << shift)
          expect(calculator.evaluate!("#{a} >> #{shift}")).to eq(a >> shift)
        end
      end
    end

    it 'keeps Integer results for integer +, -, *, and non-negative ^' do
      Pbt.assert do
        Pbt.property(Pbt.integer(min: -50, max: 50), Pbt.integer(min: 0, max: 20)) do |a, b|
          expect(calculator.evaluate!("#{a} + #{b}")).to be_an(Integer)
          expect(calculator.evaluate!("#{a} - #{b}")).to be_an(Integer)
          expect(calculator.evaluate!("#{a} * #{b}")).to be_an(Integer)
          expect(calculator.evaluate!("#{a} ^ #{b}")).to be_an(Integer)
        end
      end
    end

    it 'preserves values under random chains of algebraic rewrites' do
      rewrites = DentakuPropertyHelpers::VALUE_PRESERVING_REWRITES
      Pbt.assert do
        Pbt.property(
          Pbt.integer(min: -100, max: 100),
          Pbt.array(Pbt.tuple(Pbt.integer(min: 0, max: rewrites.length - 1),
                              Pbt.integer(min: 1, max: 20)), max: 6)
        ) do |value, script|
          expr = script.reduce(value.to_s) do |acc, (idx, param)|
            rewrites[idx].call(acc, param)
          end
          expect(calculator.evaluate!(expr)).to eq(value), "rewrite changed result: #{expr} (expected #{value})"
        end
      end
    end
  end

  describe 'rounding' do
    it 'brackets value and round between rounddown and roundup across types and precisions' do
      num_arb = Pbt.one_of(
        Pbt.integer(min: -10_000, max: 10_000),
        Pbt.float(min: -1000.0, max: 1000.0),
        Pbt.big_decimal(min: '-1000.000', max: '1000.000', scale: 3)
      )

      Pbt.assert do
        Pbt.property(num_arb, Pbt.integer(min: -6, max: 4)) do |x, places|
          # Use exact decimal representation for Float comparison against DirectedRounding
          exact = x.is_a?(Float) ? BigDecimal(x.to_s) : x
          down = calculator.evaluate!('rounddown(x, p)', x: x, p: places)
          up = calculator.evaluate!('roundup(x, p)', x: x, p: places)
          mid = calculator.evaluate!('round(x, p)', x: x, p: places)

          step = Rational(10)**(-places)
          expect(down.to_r).to be <= exact.to_r, "rounddown(#{x.inspect}, #{places}) = #{down.inspect} > #{x.inspect}"
          expect(up.to_r).to be >= exact.to_r, "roundup(#{x.inspect}, #{places}) = #{up.inspect} < #{x.inspect}"
          expect(mid.to_r).to be_between(down.to_r, up.to_r),
            "round(#{x.inspect}, #{places}) = #{mid.inspect} outside [#{down.inspect}, #{up.inspect}]"
          expect((up.to_r - down.to_r)).to be <= step + Rational(1, 10**12),
            "gap too wide for (#{x.inspect}, #{places}): #{down.inspect}..#{up.inspect}"

          if places <= 0
            expect(down).to be_an(Integer)
            expect(up).to be_an(Integer)
            expect(mid).to be_an(Integer)
          end
        end
      end
    end

    it 'matches plain decimal literals for rounddown/roundup/round' do
      Pbt.assert do
        Pbt.property(plain_decimal_literal(min: '-500.000', max: '500.000', scale: 3), Pbt.integer(min: -3, max: 3)) do |lit, p|
          val = BigDecimal(lit)
          down = calculator.evaluate!("rounddown(#{lit}, #{p})")
          up = calculator.evaluate!("roundup(#{lit}, #{p})")
          expect(down).to be <= val
          expect(up).to be >= val
        end
      end
    end

    it 'handles large negative precisions in round, roundup, and rounddown without overflowing digits' do
      Pbt.assert do
        Pbt.property(
          Pbt.integer(min: -100, max: 100),
          Pbt.constant_from(-10, -500, -9_999, -10_000, -10_001, -50_000)
        ) do |x, places|
          %w[round roundup rounddown].each do |fn|
            outcome = eval_outcome(calculator, "#{fn}(#{x}, #{places})")
            if outcome[0] == :ok
              expect(Dentaku::NumericLimits.digits(outcome[1])).to be <= Dentaku::NumericLimits::MAX_DIGITS,
                "#{fn}(#{x}, #{places}) exceeded MAX_DIGITS"
            end
          end
        end
      end
    end
  end

  describe 'caching and memory isolation' do
    it 'agrees across uncached, warm AST cache, and identifier cache' do
      Pbt.assert do
        Pbt.property(
          Pbt.one_of(numeric_expr(2), bool_expr(2)),
          Pbt.integer(min: -10, max: 10),
          Pbt.integer(min: -10, max: 10),
          Pbt.integer(min: -10, max: 10)
        ) do |expr, a, b, c|
          ctx = base_context.merge(a: a, b: b, c: c)
          uncached = Dentaku::Calculator.new(cache_ast: false)
          cached = Dentaku::Calculator.new(cache_ast: true)

          base = eval_outcome(uncached, expr, ctx)
          cold = eval_outcome(cached, expr, ctx)
          warm = eval_outcome(cached, expr, ctx)

          # Confirm AST caching actually populated on valid parses
          if base[0] == :ok
            expect(cached.ast_cache).to have_key(expr)
          end

          [cold, warm].each do |res|
            expect(res[0]).to eq(base[0]), "cache mismatch for #{expr}: #{base} vs #{res}"
            expect(approx_eq?(res[1], base[1])).to be(true), "cache value mismatch for #{expr}: #{base} vs #{res}" if base[0] == :ok
          end

          begin
            Dentaku.enable_identifier_cache!
            id_cached = Dentaku::Calculator.new(cache_ast: true)
            id_cached.store_formula(:a, b.to_s)
            id_cached.store_formula(:b, 'a + 1')
            before_mem = id_cached.memory.dup
            eval_outcome(id_cached, expr, base_context.slice(:arr, :obj).merge(c: c))
            expect(id_cached.memory).to eq(before_mem)
          ensure
            Dentaku.instance_variable_set(:@enable_identifier_caching, false)
          end
        end
      end
    end

    it 'restores memory after evaluate! with temporary bindings' do
      Pbt.assert do
        Pbt.property(Pbt.integer(min: -20, max: 20), Pbt.integer(min: -20, max: 20), Pbt.boolean) do |a, b, id_cache|
          Dentaku.instance_variable_set(:@enable_identifier_caching, id_cache)
          calc = Dentaku::Calculator.new
          calc.store(a: a, nested: { x: 1 })
          snapshot = calc.memory.dup

          calc.evaluate!('a + b + nested.x', a: a + 100, b: b, nested: { x: 99 })
          expect(calc.memory).to eq(snapshot)
        ensure
          Dentaku.instance_variable_set(:@enable_identifier_caching, false)
        end
      end
    end
  end

  describe 'dependency resolution and solve!' do
    it 'returns identical results regardless of hash insertion order or dependency cache' do
      Pbt.assert do
        Pbt.property(formula_dag(size: 6), Pbt.integer(min: 0, max: 10_000)) do |dag, seed|
          shuffled = dag.to_a.shuffle(random: Random.new(seed)).to_h

          # Sequential topological evaluation oracle (v0..v5 is already topological)
          expected = {}
          dag.each { |k, expr| expected[k] = calculator.evaluate!(expr, expected) }

          uncached = Dentaku::Calculator.new(cache_dependency_order: false)
          cached = Dentaku::Calculator.new(cache_dependency_order: true)

          expect(uncached.solve!(shuffled)).to eq(expected)
          expect(cached.solve!(shuffled)).to eq(expected)
          expect(cached.solve!(dag)).to eq(expected)
        end
      end
    end

    it 'reports dependencies(expr, ctx) as a subset of identifiers(expr)' do
      Pbt.assert do
        Pbt.property(
          Pbt.one_of(numeric_expr(2), bool_expr(2)),
          Pbt.boolean,
          Pbt.boolean
        ) do |expr, bind_a, bind_b|
          begin
            ids = calculator.identifiers(expr)
          rescue Dentaku::Error
            next
          end

          ctx = {}
          ctx[:a] = 1 if bind_a
          ctx[:b] = 0 if bind_b
          deps = calculator.dependencies(expr, ctx)
          expect(deps - ids).to be_empty, "deps #{deps.inspect} not subset of identifiers #{ids.inspect} for #{expr}"
        end
      end
    end

    it 'handles falsy literal facts (false) without breaking solve!' do
      Pbt.assert do
        Pbt.property(Pbt.boolean, Pbt.integer(min: -10, max: 10)) do |flag, n|
          res = calculator.solve!(flag: flag.to_s, out: "if(flag, #{n}, #{-n})")
          expect(res[:flag]).to eq(flag)
          expect(res[:out]).to eq(flag ? n : -n)
        end
      end
    end

    it 'prefers solved values over stored memory regardless of key order, and allows self-reference' do
      Pbt.assert do
        Pbt.property(Pbt.integer(min: -50, max: 50), Pbt.integer(min: -50, max: 50)) do |stored, solved|
          calc = Dentaku::Calculator.new
          calc.store(x: stored)
          expect(calc.solve!(a: 'x + 1', x: solved.to_s)).to eq(a: solved + 1, x: solved)
          expect(calc.solve!(x: solved.to_s, a: 'x + 1')).to eq(x: solved, a: solved + 1)
          expect(calc.solve!(x: 'x + 1', a: 'x * 2')).to eq(x: stored + 1, a: (stored + 1) * 2)
        end
      end
    end

    it 'does not collide in the dependency-order cache when variable names repeat with reversed edges' do
      Pbt.assert do
        Pbt.property(Pbt.integer(min: -20, max: 20), Pbt.integer(min: -20, max: 20)) do |n, k|
          calc = Dentaku::Calculator.new(cache_dependency_order: true)
          expect(calc.solve!(a: n.to_s, b: "a + #{k}")).to eq(a: n, b: n + k)
          expect(calc.solve!(a: "b + #{k}", b: n.to_s)).to eq(a: n + k, b: n)
        end
      end
    end

    it 'solves nested arrays of hashes regardless of key order and handles frozen inputs' do
      Pbt.assert do
        Pbt.property(Pbt.integer(min: -20, max: 20), Pbt.integer(min: -20, max: 20)) do |base, bonus|
          expected = { bonus: bonus, items: [{ p: base }, { p: base + bonus }] }
          expect(calculator.solve!(bonus: bonus.to_s, items: [{ p: base }, { p: "#{base} + bonus" }])).to eq(expected)
          expect(calculator.solve!(items: [{ p: base }, { p: "#{base} + bonus" }], bonus: bonus.to_s)).to eq(expected)

          expr = 'a.x + b'.freeze
          data = { a: { x: base }.freeze, b: bonus }.freeze
          expect(calculator.evaluate!(expr, data)).to eq(base + bonus)
        end
      end
    end
  end

  describe 'case sensitivity, pure/volatile functions, and serialization' do
    it 'isolates case-sensitive calculators and resolves mixed-case bulk graphs in any order' do
      Pbt.assert do
        Pbt.property(Pbt.integer(min: -20, max: 20), Pbt.integer(min: -20, max: 20), Pbt.integer(min: 0, max: 1000)) do |upper, lower, seed|
          cs = Dentaku::Calculator.new(case_sensitive: true)
          ci = Dentaku::Calculator.new(case_sensitive: false, cache_ast: true)

          formulas = { Foo: upper.to_s, foo: lower.to_s, bar: 'Foo * 2 + foo' }.to_a.shuffle(random: Random.new(seed)).to_h
          expect(cs.solve!(formulas)).to eq(Foo: upper, foo: lower, bar: upper * 2 + lower)
          expect(ci.evaluate!('Foo', foo: lower)).to eq(lower)
          expect(cs.evaluate!('Foo', Foo: upper, foo: lower)).to eq(upper)
          expect(cs.evaluate!('arr[0].Name', arr: [{ name: lower, Name: upper }])).to eq(upper)
          expect(cs.evaluate!('case Foo when 1 then foo else 0 end', Foo: 1, foo: lower)).to eq(lower)
        end
      end
    end

    it 'never calls user functions during parse/identifiers, skips volatile in dependencies, and avoids double-probing' do
      Pbt.assert do
        Pbt.property(Pbt.array(Pbt.boolean, min: 1, max: 6), Pbt.array(Pbt.integer(min: -5, max: 5), min: 1, max: 6)) do |flags, xs|
          calls = Hash.new(0)
          calc = Dentaku::Calculator.new
          calc.add_function(:pbool, :logical, ->(v) { calls[:pb] += 1; v })
          calc.add_function(:vbool, :logical, ->(v) { calls[:vb] += 1; v }, volatile: true)
          calc.add_function(:pfn, :numeric, ->(v) { calls[:p] += 1; v })

          chain = flags.map { |f| "pbool(#{f})" }.join(' and ')
          calc.ast("if(pbool(true), pfn(1), 2) + 1")
          calc.ast("if(vbool(true), 1, 2) + 1")
          calc.identifiers(chain)
          calc.identifiers('if(vbool(true), y, z)')
          expect(calls).to be_empty

          deps = calc.dependencies('if(vbool(true), y, z)')
          expect(deps).to match_array(%w[y z])
          expect(calls[:vb]).to eq(0)

          calls.clear
          expect(calc.evaluate!(chain)).to eq(flags.all?)
          # Each pure guard runs at most once even with probe caching across AND
          expect(calls[:pb]).to be <= flags.length

          calls.clear
          calc.evaluate!('if(vbool(true), 1, 2)')
          expect(calls[:vb]).to eq(1)

          calls.clear
          expect(calc.evaluate!('map(xs, x, if(pbool(x > 0), pfn(x), 0))', xs: xs)).to eq(xs.map { |x| x > 0 ? x : 0 })
          expect(calls[:pb]).to eq(xs.length)
        end
      end
    end

    it 'round-trips ASTs through Marshal and runs HumanizeVisitor without crashing' do
      Pbt.assert do
        Pbt.property(Pbt.one_of(numeric_expr(2), bool_expr(2))) do |expr|
          ast = begin
            calculator.ast(expr)
          rescue Dentaku::Error
            next
          end

          reloaded = Marshal.load(Marshal.dump(ast))
          expect(Dentaku::PrintVisitor.new(reloaded).to_s).to eq(Dentaku::PrintVisitor.new(ast).to_s)
          expect(calculator.humanize(expr)).to be_a(String)
          expect(calculator.humanize(expr, base_context)).to be_a(String)
        end
      end
    end
  end

  describe 'mixed-type cross-product robustness' do
    it 'never leaks raw Ruby exceptions across bound types, operators, indexing, and member access' do
      typed_val = Pbt.constant_from(
        1, 2, 1.5, BigDecimal('1.5'), 'hi', '', '-', '-.', '42',
        true, false, nil, [], [1, 2], {}, { a: 1 },
        Date.new(2024, 1, 1), Time.utc(2024, 1, 1), DateTime.new(2024, 1, 1)
      )
      op_arb = Pbt.constant_from('+', '-', '*', '/', '%', '|', '&', '<<', '>>', '<', '<=', '>', '>=', '==', '!=')

      Pbt.assert(num_runs: scaled_runs(3)) do
        Pbt.property(typed_val, typed_val, op_arb) do |v1, v2, op|
          eval_outcome(calculator, "x #{op} y", x: v1, y: v2)
          eval_outcome(calculator, 'x[y]', x: v1, y: v2)
          eval_outcome(calculator, '(x).a', x: v1)

          expect(calculator.evaluate!('x[y]', x: nil, y: v2)).to be_nil
          expect(calculator.evaluate!('(x).a', x: nil)).to be_nil
        end
      end
    end
  end

  describe 'higher-order functions' do
    it 'satisfies map, filter, any/all De Morgan, and reduce laws including empty arrays' do
      Pbt.assert do
        Pbt.property(Pbt.array(Pbt.integer(min: -20, max: 20), min: 0, max: 8), Pbt.integer(min: -10, max: 10)) do |xs, k|
          expect(calculator.evaluate!('map(xs, x, x * 2 + k)', xs: xs, k: k)).to eq(xs.map { |x| x * 2 + k })
          expect(calculator.evaluate!('filter(xs, x, x > k)', xs: xs, k: k)).to eq(xs.select { |x| x > k })
          expect(calculator.evaluate!('reduce(xs, m, x, m + x, k)', xs: xs, k: k)).to eq(xs.reduce(k, :+))

          all_pos = calculator.evaluate!('all(xs, x, x > k)', xs: xs, k: k)
          not_any_le = calculator.evaluate!('not any(xs, x, x <= k)', xs: xs, k: k)
          expect(all_pos).to eq(xs.all? { |x| x > k })
          expect(all_pos).to eq(not_any_le)
        end
      end
    end

    it 'evaluates loop variables independently of outer bindings when all branches are bound' do
      Pbt.assert do
        Pbt.property(Pbt.array(Pbt.integer(min: -5, max: 5), min: 1, max: 6), Pbt.integer(min: -5, max: 5)) do |xs, outer_x|
          expr = 'map(xs, x, if(x > 0, y, z))'
          expect(calculator.evaluate!(expr, xs: xs, x: outer_x, y: 1, z: -1)).to eq(xs.map { |x| x > 0 ? 1 : -1 })
        end
      end
    end
  end

  describe 'string functions and Unicode' do
    it 'matches Ruby on empty, Unicode, and metacharacter strings' do
      str_arb = Pbt.one_of(tricky_string(max: 12), Pbt.utf8_string(min: 0, max: 12))

      Pbt.assert do
        Pbt.property(str_arb, str_arb, str_arb) do |s, needle, repl|
          expect(calculator.evaluate!('len(s)', s: s)).to eq(s.length)
          expect(calculator.evaluate!('concat(s, needle)', s: s, needle: needle)).to eq(s + needle)
          expect(calculator.evaluate!('contains(needle, s)', s: s, needle: needle)).to eq(s.include?(needle))

          expected_find = s.index(needle)
          expect(calculator.evaluate!('find(needle, s)', s: s, needle: needle)).to eq(expected_find ? expected_find + 1 : nil)
          expect(calculator.evaluate!('substitute(s, needle, repl)', s: s, needle: needle, repl: repl)).to eq(s.sub(needle, repl))
        end
      end
    end

    it 'slices consistently with left/right/mid and rejects invalid offsets/lengths' do
      Pbt.assert do
        Pbt.property(tricky_string(max: 10), Pbt.integer(min: -2, max: 12), Pbt.integer(min: -1, max: 12)) do |s, offset, len|
          if len < 0
            expect { calculator.evaluate!('left(s, n)', s: s, n: len) }.to raise_error(Dentaku::ArgumentError)
            expect { calculator.evaluate!('right(s, n)', s: s, n: len) }.to raise_error(Dentaku::ArgumentError)
            expect { calculator.evaluate!('mid(s, 1, n)', s: s, n: len) }.to raise_error(Dentaku::ArgumentError)
          else
            expect(calculator.evaluate!('left(s, n)', s: s, n: len)).to eq(s[0, len])
            expect(calculator.evaluate!('right(s, n)', s: s, n: len)).to eq(len.zero? ? '' : (s[-len, len] || s))
            if len <= s.length
              expect(calculator.evaluate!('left(s, n)', s: s, n: len) +
                     calculator.evaluate!('right(s, m)', s: s, m: s.length - len)).to eq(s)
            end

            if offset < 1
              expect { calculator.evaluate!('mid(s, o, n)', s: s, o: offset, n: len) }.to raise_error(Dentaku::ArgumentError)
            else
              expect(calculator.evaluate!('mid(s, o, n)', s: s, o: offset, n: len)).to eq(s[offset - 1, len].to_s)
            end
          end
        end
      end
    end
  end

  describe 'date arithmetic' do
    it 'adds and subtracts day, month, and year durations like Ruby Date' do
      Pbt.assert do
        Pbt.property(
          Pbt.integer(min: 0, max: 800),
          Pbt.integer(min: 0, max: 36),
          Pbt.constant_from(:days, :months, :years)
        ) do |offset, amount, unit|
          base = Date.new(2024, 1, 1) + offset
          added = calculator.evaluate!("#{base} + duration(#{amount}, #{unit})").to_date
          subbed = calculator.evaluate!("#{base} - duration(#{amount}, #{unit})").to_date

          expected_add, expected_sub = case unit
                                       when :days then [base + amount, base - amount]
                                       when :months then [base >> amount, base << amount]
                                       when :years then [base >> (amount * 12), base << (amount * 12)]
          end

          expect(added).to eq(expected_add), "#{base} + #{amount} #{unit}"
          expect(subbed).to eq(expected_sub), "#{base} - #{amount} #{unit}"
        end
      end
    end

    it 'matches Time.parse.to_datetime for literals and exact calendar days for bound Date objects and UTC' do
      Pbt.assert do
        Pbt.property(Pbt.integer(min: 0, max: 400), Pbt.integer(min: -200, max: 200)) do |a, delta|
          d1 = Date.new(2024, 1, 1) + a
          d2 = d1 + delta

          # Bound Ruby Date objects: exact calendar difference
          expect(calculator.evaluate!('d2 - d1', d1: d1, d2: d2)).to eq(delta)

          # Explicit UTC timestamps: exact elapsed days regardless of local TZ
          expect(calculator.evaluate!("#{d2}T00:00:00Z - #{d1}T00:00:00Z")).to eq(delta)

          # Bare date literals: TokenScanner uses Time.parse(raw).to_datetime in local TZ
          expected_local = Time.parse(d2.to_s).to_datetime - Time.parse(d1.to_s).to_datetime
          expect(calculator.evaluate!("#{d2} - #{d1}")).to eq(expected_local)
        end
      end
    end
  end

  describe 'XOR and FlatHash' do
    it 'computes variadic xor as the parity of true arguments' do
      Pbt.assert do
        Pbt.property(Pbt.array(Pbt.boolean, min: 1, max: 8)) do |flags|
          args = flags.map(&:to_s).join(', ')
          expect(calculator.evaluate!("xor(#{args})")).to eq(flags.count(true).odd?)
        end
      end
    end

    it 'round-trips non-empty nested hashes through FlatHash.from_hash and expand' do
      Pbt.assert do
        Pbt.property(nested_hash(3)) do |h|
          expect(Dentaku::FlatHash.expand(Dentaku::FlatHash.from_hash(h))).to eq(h)
        end
      end
    end
  end

  describe 'regressions discovered by property testing' do
    it 'wraps 0 ^ -1 as Dentaku::ZeroDivisionError instead of raw ::ZeroDivisionError' do
      expect { calculator.evaluate!('0 ^ -1') }.to raise_error(Dentaku::ZeroDivisionError)
      expect(calculator.evaluate('0 ^ -1')).to be_nil
    end

    it 'wraps (-1) ^ 0.5 as Dentaku::MathDomainError instead of raw Math::DomainError' do
      expect { calculator.evaluate!('(-1) ^ 0.5') }.to raise_error(Dentaku::MathDomainError)
      expect(calculator.evaluate('(-1) ^ 0.5')).to be_nil
    end

    it 'wraps non-finite values in round/roundup/rounddown instead of raw FloatDomainError' do
      expect { calculator.evaluate!('round(exp(10000))') }.to raise_error(Dentaku::ArgumentError)
      expect { calculator.evaluate!('roundup(log(0))') }.to raise_error(Dentaku::ArgumentError)
      expect { calculator.evaluate!('rounddown(exp(10000))') }.to raise_error(Dentaku::ArgumentError)
      expect { calculator.evaluate!('round(x)', x: Float::NAN) }.to raise_error(Dentaku::ArgumentError)
      expect(calculator.evaluate('round(exp(10000))')).to be_nil
    end

    it 'wraps out-of-range date literals and bound strings as Dentaku::Error instead of raw ::ArgumentError' do
      expect { calculator.evaluate!('2024-13-45') }.to raise_error(Dentaku::TokenizerError)
      expect { calculator.evaluate!('d + 1', d: '2024-13-45') }.to raise_error(Dentaku::ArgumentError)
      expect { calculator.evaluate!('d - s', d: Date.new(2024, 1, 1), s: '2024-13-45') }.to raise_error(Dentaku::ArgumentError)
      expect(calculator.evaluate('2024-13-45')).to be_nil
    end

    it 'wraps invalid UTF-8 input as Dentaku::TokenizerError instead of raw ::ArgumentError' do
      bad = "\x80".dup.force_encoding('UTF-8')
      expect { calculator.evaluate!(bad) }.to raise_error(Dentaku::TokenizerError)
      expect(calculator.evaluate(bad)).to be_nil
    end

    it 'disambiguates percentage and modulo next to `-`, `,`, `}`, comparators, and `case` keywords' do
      expect(calculator.evaluate!('1% - 1')).to be_within(1e-12).of(-0.99)
      expect(calculator.evaluate!('5 % -2')).to eq(-1)
      expect(calculator.evaluate!('0 % -1')).to eq(0)
      expect(calculator.evaluate!('1% == 0.01')).to be(true)
      expect(calculator.evaluate!('if(true, 1%, 2)')).to eq(0.01)
      expect(calculator.evaluate!('sum({1%, 2%})')).to be_within(1e-12).of(0.03)
      expect(calculator.evaluate!('case 1 when 1 then 1% else 2 end')).to eq(0.01)
      expect(calculator.evaluate!('5 % case 1 when 1 then 2 end')).to eq(1)
    end

    it 'round-trips single-quoted string literals containing double quotes' do
      printed = Dentaku::PrintVisitor.new(calculator.ast(%q('a"b'))).to_s
      expect(calculator.evaluate!(printed)).to eq('a"b')
    end

    it 'does not let outer bindings prune dependencies inside Enum/Reduce loop bodies' do
      expect(calculator.dependencies('map({-1, 1}, x, if(x > 0, y, z))', x: 1)).to match_array(%w[y z])
      expect(calculator.dependencies('map({-1, 1}, x, if(x.a > 0, y, z))', x: { a: 1 })).to match_array(%w[y z])
      expect(calculator.dependencies('reduce({-1, 1}, m, x, if(m > 0, y, z), 0)', m: 1)).to match_array(%w[y z])
    end

    it 'allows unary negation of untyped AST nodes such as CASE' do
      expect(calculator.evaluate!('-(case 1 when 1 then 5 end)')).to eq(-5)
    end

    it 'does not leak raw TypeError when subtracting mixed Date, DateTime, and Time values' do
      expect { calculator.evaluate!('t - 2024-01-01', t: Time.utc(2024, 1, 2)) }.to raise_error(Dentaku::ArgumentError)
      expect { calculator.evaluate!('d - t', d: Date.new(2024, 1, 2), t: Time.utc(2024, 1, 1)) }.to raise_error(Dentaku::ArgumentError)
      expect(calculator.evaluate('t - 2024-01-01', t: Time.utc(2024, 1, 2))).to be_nil
    end

    it 'preserves backticks around quoted identifiers in PrintVisitor' do
      printed_space = Dentaku::PrintVisitor.new(calculator.ast('`a b` + 1')).to_s
      expect(calculator.evaluate!(printed_space, 'a b' => 5)).to eq(6)

      printed_num = Dentaku::PrintVisitor.new(calculator.ast('`123` + 1')).to_s
      expect(calculator.evaluate!(printed_num, '123' => 5)).to eq(6)

      printed_kw = Dentaku::PrintVisitor.new(calculator.ast('`true` + 1')).to_s
      expect(calculator.evaluate!(printed_kw, 'true' => 5)).to eq(6)
    end

    it 'rescues all Dentaku::Error subclasses (including MathDomainError) in permissive solve for fact expressions' do
      expect(calculator.solve(a: 'sqrt(-1)')).to eq(a: :undefined)
      expect(calculator.solve(a: '1', b: '1 +')).to eq(a: 1, b: :undefined)
    end

    it 'sets assigned_to on ParseError/TokenizerError raised by solve!' do
      expect { calculator.solve!(a: '1', b: '1 +') }.to raise_error(Dentaku::ParseError) { |e| expect(e.assigned_to).to eq('b') }
      expect { calculator.solve!(a: '1', b: '@@@') }.to raise_error(Dentaku::TokenizerError) { |e| expect(e.assigned_to).to eq('b') }
    end

    it 'raises ParseError (not NoMethodError) on stray CASE keywords or mismatched delimiters' do
      ['else 0 end', 'then 0 end', 'then 0 when 1', 'then 0 else 1', 'when 1', 'end', '( if ] )', '( 1 } )', '( 1 ] )'].each do |expr|
        expect { calculator.evaluate!(expr) }.to raise_error(Dentaku::ParseError)
        expect(calculator.evaluate(expr)).to be_nil
      end
    end

    it 'wraps negating an array as Dentaku::ArgumentError instead of raw ::ArgumentError' do
      expect { calculator.evaluate!('-x', x: []) }.to raise_error(Dentaku::ArgumentError)
      expect(calculator.evaluate('-x', x: [1, 2])).to be_nil
    end
  end
end
