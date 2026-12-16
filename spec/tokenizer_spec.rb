require 'dentaku/exceptions'
require 'dentaku/tokenizer'

describe Dentaku::Tokenizer do
  let(:tokenizer) { described_class.new }

  it 'handles an empty expression' do
    expect(tokenizer.tokenize('')).to be_empty
  end

  it 'tokenizes numeric literal in decimal' do
    token = tokenizer.tokenize('80').first
    expect(token.category).to eq(:numeric)
    expect(token.value).to eq(80)
  end

  it 'tokenizes numeric literal in hexadecimal' do
    token = tokenizer.tokenize('0x80').first
    expect(token.category).to eq(:numeric)
    expect(token.value).to eq(128)
  end

  it 'tokenizes numeric literal in scientific notation' do
    %w( 6.02e23 .602E+24 ).each do |s|
      tokens = tokenizer.tokenize(s)
      expect(tokens.map(&:category)).to eq([:numeric])
      expect(tokens.map(&:value)).to eq([6.02e23])
    end

    tokens = tokenizer.tokenize('6E23')
    expect(tokens.map(&:value)).to eq([0.6e24])

    tokens = tokenizer.tokenize('6e-23')
    expect(tokens.map(&:value)).to eq([0.6e-22])
  end

  it 'tokenizes addition' do
    tokens = tokenizer.tokenize('1+1')
    expect(tokens.map(&:category)).to eq([:numeric, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([1, :add, 1])
  end

  it 'tokenizes unary minus' do
    tokens = tokenizer.tokenize('-5')
    expect(tokens.map(&:category)).to eq([:operator, :numeric])
    expect(tokens.map(&:value)).to eq([:negate, 5])

    tokens = tokenizer.tokenize('(-5)')
    expect(tokens.map(&:category)).to eq([:grouping, :operator, :numeric, :grouping])
    expect(tokens.map(&:value)).to eq([:open, :negate, 5, :close])

    tokens = tokenizer.tokenize('{-5, -2}[-1]')
    expect(tokens.map(&:category)).to eq([
      :array,                                   # {
      :operator, :numeric, :grouping,           # -5,
      :operator, :numeric, :array,              # -2}
      :access, :operator, :numeric, :access     # [-1]
    ])
    expect(tokens.map(&:value)).to eq([
      :array_start,                     # {
      :negate, 5, :comma,               # -5,
      :negate, 2, :array_end,           # -2}
      :lbracket, :negate, 1, :rbracket  # [-1]
    ])

    tokens = tokenizer.tokenize('if(-5 > x, -7, -8) - 9')
    expect(tokens.map(&:category)).to eq([
      :function, :grouping,                                      # if(
      :operator, :numeric, :comparator, :identifier, :grouping,  # -5 > x,
      :operator, :numeric, :grouping,                            # -7,
      :operator, :numeric, :grouping,                            # -8)
      :operator, :numeric                                        # - 9
    ])
    expect(tokens.map(&:value)).to eq([
      :if, :open,                   # if(
      :negate, 5, :gt, 'x', :comma, # -5 > x,
      :negate, 7, :comma,           # -7,
      :negate, 8, :close,           # -8)
      :subtract, 9                  # - 9
    ])
  end

  it 'tokenizes comparison with =' do
    tokens = tokenizer.tokenize('number = 5')
    expect(tokens.map(&:category)).to eq([:identifier, :comparator, :numeric])
    expect(tokens.map(&:value)).to eq(['number', :eq, 5])
  end

  it 'tokenizes comparison with alternate ==' do
    tokens = tokenizer.tokenize('number == 5')
    expect(tokens.map(&:category)).to eq([:identifier, :comparator, :numeric])
    expect(tokens.map(&:value)).to eq(['number', :eq, 5])
  end

  it 'tokenizes bitwise OR' do
    tokens = tokenizer.tokenize('2 | 3')
    expect(tokens.map(&:category)).to eq([:numeric, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([2, :bitor, 3])
  end

  it 'tokenizes bitwise AND' do
    tokens = tokenizer.tokenize('2 & 3')
    expect(tokens.map(&:category)).to eq([:numeric, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([2, :bitand, 3])
  end

  it 'tokenizes bitwise SHIFT LEFT' do
    tokens = tokenizer.tokenize('2 << 3')
    expect(tokens.map(&:category)).to eq([:numeric, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([2, :bitshiftleft, 3])
  end

  it 'tokenizes bitwise SHIFT RIGHT' do
    tokens = tokenizer.tokenize('2 >> 3')
    expect(tokens.map(&:category)).to eq([:numeric, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([2, :bitshiftright, 3])
  end

  it 'ignores whitespace' do
    tokens = tokenizer.tokenize('1     / 1     ')
    expect(tokens.map(&:category)).to eq([:numeric, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([1, :divide, 1])
  end

  it 'tokenizes power operations in simple expressions' do
    tokens = tokenizer.tokenize('10 ^ 2')
    expect(tokens.map(&:category)).to eq([:numeric, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([10, :pow, 2])
  end

  it 'tokenizes power operations in complex expressions' do
    tokens = tokenizer.tokenize('0 * 10 ^ -5')
    expect(tokens.map(&:category)).to eq([:numeric, :operator, :numeric, :operator, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([0, :multiply, 10, :pow, :negate, 5])
  end

  it 'handles floating point operands' do
    tokens = tokenizer.tokenize('1.5 * 3.7')
    expect(tokens.map(&:category)).to eq([:numeric, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([1.5, :multiply, 3.7])
  end

  it 'does not require leading zero' do
    tokens = tokenizer.tokenize('.5 * 3.7')
    expect(tokens.map(&:category)).to eq([:numeric, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([0.5, :multiply, 3.7])
  end

  it 'accepts arbitrary identifiers' do
    tokens = tokenizer.tokenize('sea_monkeys > 1500')
    expect(tokens.map(&:category)).to eq([:identifier, :comparator, :numeric])
    expect(tokens.map(&:value)).to eq(['sea_monkeys', :gt, 1500])
  end

  it 'recognizes double-quoted strings' do
    tokens = tokenizer.tokenize('animal = "giraffe"')
    expect(tokens.map(&:category)).to eq([:identifier, :comparator, :string])
    expect(tokens.map(&:value)).to eq(['animal', :eq, 'giraffe'])
  end

  it 'recognizes single-quoted strings' do
    tokens = tokenizer.tokenize("animal = 'giraffe'")
    expect(tokens.map(&:category)).to eq([:identifier, :comparator, :string])
    expect(tokens.map(&:value)).to eq(['animal', :eq, 'giraffe'])
  end

  it 'recognizes binary minus operator' do
    tokens = tokenizer.tokenize('2 - 3')
    expect(tokens.map(&:category)).to eq([:numeric, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([2, :subtract, 3])
  end

  it 'recognizes unary minus operator applied to left operand' do
    tokens = tokenizer.tokenize('-2 + 3')
    expect(tokens.map(&:category)).to eq([:operator, :numeric, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([:negate, 2, :add, 3])
  end

  it 'recognizes unary minus operator applied to right operand' do
    tokens = tokenizer.tokenize('2 - -3')
    expect(tokens.map(&:category)).to eq([:numeric, :operator, :operator, :numeric])
    expect(tokens.map(&:value)).to eq([2, :subtract, :negate, 3])
  end

  it 'matches "<=" before "<"' do
    tokens = tokenizer.tokenize('perimeter <= 7500')
    expect(tokens.map(&:category)).to eq([:identifier, :comparator, :numeric])
    expect(tokens.map(&:value)).to eq(['perimeter', :le, 7500])
  end

  it 'tokenizes "and" for logical expressions' do
    tokens = tokenizer.tokenize('octopi <= 7500 AND sharks > 1500')
    expect(tokens.map(&:category)).to eq([:identifier, :comparator, :numeric, :combinator, :identifier, :comparator, :numeric])
    expect(tokens.map(&:value)).to eq(['octopi', :le, 7500, :and, 'sharks', :gt, 1500])
  end

  it 'tokenizes "or" for logical expressions' do
    tokens = tokenizer.tokenize('size < 3 or admin = 1')
    expect(tokens.map(&:category)).to eq([:identifier, :comparator, :numeric, :combinator, :identifier, :comparator, :numeric])
    expect(tokens.map(&:value)).to eq(['size', :lt, 3, :or, 'admin', :eq, 1])
  end

  it 'tokenizes "&&" for logical expressions' do
    tokens = tokenizer.tokenize('octopi <= 7500 && sharks > 1500')
    expect(tokens.map(&:category)).to eq([:identifier, :comparator, :numeric, :combinator, :identifier, :comparator, :numeric])
    expect(tokens.map(&:value)).to eq(['octopi', :le, 7500, :and, 'sharks', :gt, 1500])
  end

  it 'tokenizes "||" for logical expressions' do
    tokens = tokenizer.tokenize('size < 3 || admin = 1')
    expect(tokens.map(&:category)).to eq([:identifier, :comparator, :numeric, :combinator, :identifier, :comparator, :numeric])
    expect(tokens.map(&:value)).to eq(['size', :lt, 3, :or, 'admin', :eq, 1])
  end

  it 'tokenizes curly brackets for array literals' do
    tokens = tokenizer.tokenize('{}')
    expect(tokens.map(&:category)).to eq(%i(array array))
    expect(tokens.map(&:value)).to eq(%i(array_start array_end))
  end

  it 'tokenizes square brackets for data structure access' do
    tokens = tokenizer.tokenize('a[1]')
    expect(tokens.map(&:category)).to eq(%i(identifier access numeric access))
    expect(tokens.map(&:value)).to eq(['a', :lbracket, 1, :rbracket])
  end

  it 'tokenizes member access after brackets and parentheses' do
    tokens = tokenizer.tokenize('a[0].b.c + (d).e')
    expect(tokens.map(&:category)).to eq(
      %i(identifier access numeric access member_access member_access operator grouping identifier grouping member_access)
    )
    expect(tokens.map(&:value)).to eq(['a', :lbracket, 0, :rbracket, 'b', 'c', :add, :open, 'd', :close, 'e'])
  end

  it 'rejects whitespace before member access' do
    expect { tokenizer.tokenize('a[0] .b') }.to raise_error(Dentaku::TokenizerError, /parse error at: '.b'/)
    expect(tokenizer.tokenize('a[0].b + c').map(&:category)).to eq(%i(identifier access numeric access member_access operator identifier))
  end

  it 'keeps dots inside identifiers' do
    tokens = tokenizer.tokenize('a.b.c')
    expect(tokens.map(&:category)).to eq(%i(identifier))
    expect(tokens.map(&:value)).to eq(['a.b.c'])
  end

  it 'detects unbalanced parentheses' do
    expect { tokenizer.tokenize('(5+3') }.to raise_error(Dentaku::TokenizerError, /too many opening parentheses/)
    expect { tokenizer.tokenize(')')    }.to raise_error(Dentaku::TokenizerError, /too many closing parentheses/)
  end

  it 'recognizes identifiers that share initial substrings with combinators' do
    tokens = tokenizer.tokenize('andover < 10')
    expect(tokens.length).to eq(3)
    expect(tokens.map(&:category)).to eq([:identifier, :comparator, :numeric])
    expect(tokens.map(&:value)).to eq(['andover', :lt, 10])
  end

  it 'tokenizes TRUE and FALSE literals' do
    tokens = tokenizer.tokenize('true and false')
    expect(tokens.length).to eq(3)
    expect(tokens.map(&:category)).to eq([:logical, :combinator, :logical])
    expect(tokens.map(&:value)).to eq([true, :and, false])

    tokens = tokenizer.tokenize('true_lies and falsehoods')
    expect(tokens.length).to eq(3)
    expect(tokens.map(&:category)).to eq([:identifier, :combinator, :identifier])
    expect(tokens.map(&:value)).to eq(['true_lies', :and, 'falsehoods'])
  end

  it 'tokenizes Time literals' do
    tokens = tokenizer.tokenize('2017-01-01 2017-01-2 2017-1-03 2017-01-04 12:23:42 2017-1-5 1:2:3 2017-1-06 1:02:30 2017-01-07 12:34:56 Z 2017-01-08 1:2:3 +0800 2017-01-08T01:02:03.456Z')
    expect(tokens.length).to eq(9)
    expect(tokens.map(&:category)).to eq([:datetime, :datetime, :datetime, :datetime, :datetime, :datetime, :datetime, :datetime, :datetime])
    expect(tokens.map(&:value)).to eq([
      Time.local(2017, 1, 1).to_datetime,
      Time.local(2017, 1, 2).to_datetime,
      Time.local(2017, 1, 3).to_datetime,
      Time.local(2017, 1, 4, 12, 23, 42).to_datetime,
      Time.local(2017, 1, 5, 1, 2, 3).to_datetime,
      Time.local(2017, 1, 6, 1, 2, 30).to_datetime,
      Time.utc(2017, 1, 7, 12, 34, 56).to_datetime,
      Time.new(2017, 1, 8, 1, 2, 3, "+08:00").to_datetime,
      Time.utc(2017, 1, 8, 1, 2, 3, 456000).to_datetime
    ])
  end

  describe 'tokenizing function calls' do
    it 'handles IF' do
      tokens = tokenizer.tokenize('if(x < 10, y, z)')
      expect(tokens.length).to eq(10)
      expect(tokens.map(&:category)).to eq([:function, :grouping, :identifier, :comparator, :numeric, :grouping, :identifier, :grouping, :identifier, :grouping])
      expect(tokens.map(&:value)).to eq([:if, :open, 'x', :lt, 10, :comma, 'y', :comma, 'z', :close])
    end

    it 'handles ROUND/UP/DOWN' do
      tokens = tokenizer.tokenize('round(8.2)')
      expect(tokens.length).to eq(4)
      expect(tokens.map(&:category)).to eq([:function, :grouping, :numeric, :grouping])
      expect(tokens.map(&:value)).to eq([:round, :open, BigDecimal('8.2'), :close])

      tokens = tokenizer.tokenize('round(8.75, 1)')
      expect(tokens.length).to eq(6)
      expect(tokens.map(&:category)).to eq([:function, :grouping, :numeric, :grouping, :numeric, :grouping])
      expect(tokens.map(&:value)).to eq([:round, :open, BigDecimal('8.75'), :comma, 1, :close])

      tokens = tokenizer.tokenize('ROUNDUP(8.2)')
      expect(tokens.length).to eq(4)
      expect(tokens.map(&:category)).to eq([:function, :grouping, :numeric, :grouping])
      expect(tokens.map(&:value)).to eq([:roundup, :open, BigDecimal('8.2'), :close])

      tokens = tokenizer.tokenize('RoundDown(8.2)')
      expect(tokens.length).to eq(4)
      expect(tokens.map(&:category)).to eq([:function, :grouping, :numeric, :grouping])
      expect(tokens.map(&:value)).to eq([:rounddown, :open, BigDecimal('8.2'), :close])
    end

    it 'handles NOT' do
      tokens = tokenizer.tokenize('not(8 < 5)')
      expect(tokens.length).to eq(6)
      expect(tokens.map(&:category)).to eq([:function, :grouping, :numeric, :comparator, :numeric, :grouping])
      expect(tokens.map(&:value)).to eq([:not, :open, 8, :lt, 5, :close])
    end

    it 'handles ANY/ALL' do
      %i( any all ).each do |fn|
        tokens = tokenizer.tokenize("#{fn}(users, u, u.age > 18)")
        expect(tokens.length).to eq(10)
        expect(tokens.map { |t| [t.category, t.value] }).to eq([
          [:function,   fn     ], # function call (any/all)
          [:grouping,   :open  ], # (
          [:identifier, "users"], # users
          [:grouping,   :comma ], # ,
          [:identifier, "u"    ], # u
          [:grouping,   :comma ], # ,
          [:identifier, "u.age"], # u.age
          [:comparator, :gt    ], # >
          [:numeric,    18     ], # 18
          [:grouping,   :close ]  # )
        ])
      end
    end

    it 'handles whitespace after function name' do
      tokens = tokenizer.tokenize('not (8 < 5)')
      expect(tokens.length).to eq(6)
      expect(tokens.map(&:category)).to eq([:function, :grouping, :numeric, :comparator, :numeric, :grouping])
      expect(tokens.map(&:value)).to eq([:not, :open, 8, :lt, 5, :close])
    end

    it 'handles when function ends with a bang' do
      tokens = tokenizer.tokenize('exp!(5 * 3)')
      expect(tokens.length).to eq(6)
      expect(tokens.map(&:category)).to eq([:function, :grouping, :numeric, :operator, :numeric, :grouping])
      expect(tokens.map(&:value)).to eq([:exp!, :open, 5, :multiply, 3, :close])
    end
  end

  describe 'aliases' do
    let(:aliases) {
      {
        round: ['rrrrround!', 'redond'],
        roundup: ['округлвверх'],
        rounddown: ['округлвниз'],
        if: ['если', 'cuando', '如果'],
        max: ['макс', 'maximo'],
        min: ['мин', 'minimo']
      }
    }

    it 'replaced with function name' do
      input = 'rrrrround!(8.2) + minimo(4,6,2)'
      tokenizer.tokenize(input, aliases: aliases)
      expect(tokenizer.replace_aliases(input)).to eq('round(8.2) + min(4,6,2)')
    end

    it 'case insensitive' do
      input = 'MinImO(4,6,2)'
      tokenizer.tokenize(input, aliases: aliases)
      expect(tokenizer.replace_aliases(input)).to eq('min(4,6,2)')
    end

    it 'replaces aliases with whitespace before parentheses' do
      input = 'rrrrround! (8.2) + minimo (4,6,2)'
      tokenizer.tokenize(input, aliases: aliases)
      expect(tokenizer.replace_aliases(input)).to eq('round (8.2) + min (4,6,2)')
    end

    it 'replace only whole aliases without word parts' do
      input = 'maximo(2,minimoooo())' # `minimoooo` doesn't match `minimo`
      tokenizer.tokenize(input, aliases: aliases)
      expect(tokenizer.replace_aliases(input)).to eq('max(2,minimoooo())')
    end

    it 'work with non-latin symbols' do
      input = '如果(1,2,3)'
      tokenizer.tokenize(input, aliases: aliases)
      expect(tokenizer.replace_aliases(input)).to eq('if(1,2,3)')
    end
  end

  describe 'context-sensitive and scanner configuration edge cases' do
    it 'distinguishes unary and binary minus across contexts' do
      tokens = tokenizer.tokenize('2 - - -3')
      expect(tokens.map(&:value)).to eq([2, :subtract, :negate, :negate, 3])

      tokens = tokenizer.tokenize('a[0] - 1')
      expect(tokens.map(&:value)).to eq(['a', :lbracket, 0, :rbracket, :subtract, 1])

      tokens = tokenizer.tokenize('CASE x WHEN 1 THEN -1 ELSE -2 END - 3')
      expect(tokens.map(&:value)).to eq([:open, 'x', :when, 1, :then, :negate, 1, :else, :negate, 2, :close, :subtract, 3])

      tokens = tokenizer.tokenize('not -5')
      expect(tokens.map(&:value)).to eq([:not, :negate, 5])
    end

    it 'tokenizes combinator keywords as functions or identifiers when operand is expected' do
      %w[AND OR XOR].each do |kw|
        tokens = tokenizer.tokenize("#{kw} (true, false)")
        expect(tokens.map(&:category)).to eq(%i[function grouping logical grouping logical grouping])
        expect(tokens.map(&:value)).to eq([kw.downcase.to_sym, :open, true, :comma, false, :close])
      end

      tokens = tokenizer.tokenize('a XOR (true)')
      expect(tokens.map(&:category)).to eq(%i[identifier combinator grouping logical grouping])
      expect(tokens.map(&:value)).to eq(['a', :xor, :open, true, :close])

      tokens = tokenizer.tokenize('xor + 1')
      expect(tokens.map(&:category)).to eq(%i[identifier operator numeric])
      expect(tokens.map(&:value)).to eq(['xor', :add, 1])
    end

    it 'falls through from member_access to identifier after END and array literals' do
      tokens = tokenizer.tokenize('CASE 1 WHEN 1 THEN a END.x')
      expect(tokens.last.category).to eq(:identifier)
      expect(tokens.last.value).to eq('.x')

      tokens = tokenizer.tokenize('{1, 2}.a')
      expect(tokens.last.category).to eq(:identifier)
      expect(tokens.last.value).to eq('.a')
    end

    it 'respects raw_date_literals option without cache cross-contamination' do
      date_tokens = tokenizer.tokenize('2020-01-01', raw_date_literals: true)
      expect(date_tokens.map(&:category)).to eq([:datetime])

      arith_tokens = tokenizer.tokenize('2020-01-01', raw_date_literals: false)
      expect(arith_tokens.map(&:category)).to eq(%i[numeric operator numeric operator numeric])
      expect(arith_tokens.map(&:value)).to eq([2020, :subtract, 1, :subtract, 1])

      date_tokens_again = tokenizer.tokenize('2020-01-01', raw_date_literals: true)
      expect(date_tokens_again.map(&:category)).to eq([:datetime])
    end

    it 'handles multibyte UTF-8 strings accurately' do
      tokens = tokenizer.tokenize('"日本語" = "日本語"')
      expect(tokens.map(&:category)).to eq(%i[string comparator string])
      expect(tokens.map(&:value)).to eq(['日本語', :eq, '日本語'])
    end

    describe 'custom scanners' do
      after { Dentaku::TokenScanner.register_default_scanners }

      it 'uses custom unconditional scanners registered on TokenScanner' do
        custom = Dentaku::TokenScanner.new(:identifier, '#\w+\b', ->(raw) { raw[1..].to_sym })
        Dentaku::TokenScanner.register_scanner(:custom, custom)

        tokens = tokenizer.tokenize('#apple + #pear')
        expect(tokens.map(&:category)).to eq(%i[identifier operator identifier])
        expect(tokens.map(&:value)).to eq([:apple, :add, :pear])
      end

      it 'falls through when a custom conditional scanner condition is false' do
        # Matches "foo" only right after "+", otherwise should fall through to normal identifier
        conditional = Dentaku::TokenScanner.new(
          :string,
          'foo\b',
          ->(_raw) { 'matched_after_plus' },
          ->(last_token) { last_token&.value == :add }
        )
        # Register before identifier by rebuilding scanner list
        Dentaku::TokenScanner.register_scanners(%i[whitespace operator identifier])
        # Put conditional before identifier
        Dentaku::TokenScanner.register_scanners(%i[whitespace operator])
        Dentaku::TokenScanner.register_scanner(:conditional_foo, conditional)
        Dentaku::TokenScanner.register_scanner(:identifier, Dentaku::TokenScanner.identifier)

        tokens = tokenizer.tokenize('foo + foo')
        expect(tokens.map(&:category)).to eq(%i[identifier operator string])
        expect(tokens.map(&:value)).to eq(['foo', :add, 'matched_after_plus'])
      end

      it 'handles custom scanners with start anchors' do
        anchored = Dentaku::TokenScanner.new(:identifier, '^\$\w+\b', ->(raw) { raw[1..] })
        Dentaku::TokenScanner.register_scanner(:anchored, anchored)

        tokens = tokenizer.tokenize('$a + $b')
        expect(tokens.map(&:category)).to eq(%i[identifier operator identifier])
        expect(tokens.map(&:value)).to eq(['a', :add, 'b'])
      end

      it 'respects restricted TokenScanner.scanners=' do
        Dentaku::TokenScanner.scanners = [:whitespace, :numeric]

        expect(tokenizer.tokenize('1 2').map(&:value)).to eq([1, 2])
        expect { tokenizer.tokenize('1 + 2') }.to raise_error(Dentaku::TokenizerError, /parse error at: '\+ 2'/)
      end

      it 'raises on zero-width custom scanner matches' do
        zero_width = Dentaku::TokenScanner.new(:custom, '')
        Dentaku::TokenScanner.register_scanners([])
        Dentaku::TokenScanner.register_scanner(:zero_width, zero_width)

        expect { tokenizer.tokenize('abc') }.to raise_error(Dentaku::TokenizerError, /zero-width/)
      end
    end
  end
end
