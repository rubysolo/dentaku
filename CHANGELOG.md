# Change Log

## [UNRELEASED]
- `PLUCK` accepts a quoted string or numeric literal as its key, so keys with
  spaces or capitals can be read: `PLUCK(users, "Full Name")`,
  `PLUCK(items, 1)`. Bare names are still taken as the key itself, even when a
  variable of the same name is bound (#388, thanks @luojisama)
- deprecate bare key names in `PLUCK`: in 5.0, `PLUCK(users, age)` will read its
  key from the variable `age`. Quote the key to keep the current behavior:
  `PLUCK(users, "age")`. Each bare key warns once per process; set
  `Dentaku.silence_deprecations = true` to turn the warnings off (#347)
- a `WHEN` clause can use `AND`, `OR`, `XOR`, `|`, `&`, `<<` and `>>` without
  parentheses: `CASE x WHEN a OR b THEN 2 END` raised `ParseError` (#392)
- a percentage can be followed by `AND`, `OR`, `XOR`, `&&` or `||`:
  `x > 5% AND y` raised `ParseError`, and `x > 5% OR (y)` was read as `5`
  modulo a call to the `OR` function. A variable named `and`, `or` or `xor`
  now needs backticks right after `%` (#387, thanks @vikashagarwal)
- deprecate malformed formulas that 5.0 will reject or read differently: a
  trailing comma (`ABS(2,)`), an unclosed `[` or `{` (`a[1`), a missing operator
  or comma (`1 2 +`), a parenthesized argument list (`MAX((1, 2))`), a repeated
  `CASE` keyword, the wrong number of arguments in a nested call, and `{}` after
  another value (`ABS(1, {})`). They still work in 4.x; each one warns once per
  process, and `Dentaku.silence_deprecations = true` turns the warnings off
- `INTERCEPT` raises `Dentaku::ArgumentError` when there is no line to fit:
  both arrays empty, a single point, or x values that are all equal. It returned
  `NaN` or a meaningless number, or raised a plain `ZeroDivisionError` that
  `evaluate` didn't rescue (#393, thanks @muhammadrauf786). The README now says
  that it takes the x values first, the reverse of Excel
- `solve!` raises an error from inside `MAP`, `ANY` or `ALL` when the formula has
  no variables: `solve!(a: 'MAP({1, 0}, x, 1 / x)')` returned `[1, nil]` (#390)
- `<<` no longer accepts a string or array on its left. It appended to the value
  in place, modifying the caller's data or a stored variable: after
  evaluating `x << 65`, an `x` of `"hi"` was `"hiA"`. It now raises
  `Dentaku::ArgumentError`
- `LOG` raises `Dentaku::MathDomainError` for a base of `0` or `1`, where the
  logarithm is undefined: `LOG(8, 1)` returned `NaN` and `LOG(8, 0)` returned
  `-0.0`
- the 10,000-digit limit covers every shift. `1 >> -10000000000` and `1 << 1e10`
  skipped it and could use up the process's memory
- more errors are raised as `Dentaku::ArgumentError`, so `evaluate` returns `nil`
  for them: a shift by infinity or NaN, `LOG` with no arguments or more than two,
  `LDEXP` with an exponent out of range, and `DURATION` with a unit that isn't a
  bare name (`DURATION(1, "day")`)
- `XOR(...)`, `ANY(...)`, `ALL(...)`, and a `CASE` or `{...}[i]` that gives a
  boolean can be used beside `AND`, `OR` and `NOT` in a formula with no
  variables: `XOR(true, false) AND true` raised `ParseError`
- `ROUNDUP` and `ROUNDDOWN` accept a negative precision for a number of days from
  subtracting dates: `ROUNDUP(2024-03-01 - 2024-01-01, -1)` raised a plain
  `ArgumentError`
- infinity, NaN and very large numbers no longer raise plain Ruby errors from `%`,
  date arithmetic, `DURATION`, `x[i]`, `MAX`, `MIN`, `ROUND`, `ROUNDUP`,
  `ROUNDDOWN`, `LEFT`, `RIGHT` and `MID`. These raise `Dentaku::ArgumentError`, so
  `evaluate` returns `nil`. `CASE` and `SWITCH` treat a date and NaN as different
- the 10,000-digit limit covers `^` on a number of days from subtracting dates:
  `(2024-03-01 - 2024-01-01) ^ 1000000000000` could use up the process's memory
- multiplying an array by a number repeats it up to a limit of 1,000,000 elements:
  `{1} * 1000000000000` could use up the process's memory
- math functions raise `Dentaku::ArgumentError` instead of returning `NaN` for a
  number too large for a float, such as `SIN(1e400)`

## [v4.2.2] 2026-12-17
- `MID` with an offset of `0` now raises `Dentaku::ArgumentError`, like any
  other non-positive offset, instead of reading from the end of the string
  (`MID("hello", 0, 3)` returned `"o"`) (#378, thanks @amalsaidov)
- Tokenizing is faster and allocates less: `TokenScanner.scanners` caches its
  scanner list instead of rebuilding it on every token, conditional scanners
  check their context predicate before running their regex, and single-token
  matches skip intermediate array allocations. Uncached `Calculator#evaluate`
  is ~20% faster with ~18–23% fewer tokenizer allocations
- Registering a custom function is cheaper: generated classes inherit their
  methods from `Dentaku::AST::RegisteredFunction` instead of each defining its
  own copy. Creating a calculator, adding 50 functions and evaluating a formula
  drops from 745µs / 2509 allocations to 377µs / 1409 allocations
- dependency resolution no longer evaluates a settled guard more than once.
  `AND` / `OR`, `IF` and `CASE` probe a guard whose own dependencies are
  bound in order to prune the branches it rules out; every enclosing `AND` /
  `OR` repeated that probe over its whole left subtree, and `evaluate!` then
  repeated all of them during evaluation, so the work grew with the square
  of a chain's length -- a 16-term `AND` took 3x longer than on 3.5.8, and
  `Calculator#dependencies` grew the same way. Probe results are now kept
  for the rest of the resolution and the evaluation that follows, so each
  subexpression is evaluated at most once per `evaluate!`. Results and
  errors are unchanged; only the number of times a pure function runs
  differs, and volatile functions were never probed

## [v4.2.1] 2026-11-23
- `ROUNDUP` and `ROUNDDOWN` no longer hang on a very negative precision.
  Since 4.2.0, `ROUNDUP(7, -1000000000)` built a billion-digit power of ten
  in a single C call that `Timeout` can't interrupt, so one short formula
  could tie up a thread. A precision past the number's digits now returns
  `0` when rounding toward zero, and raises `Dentaku::ArgumentError` when
  rounding away from zero would need more than 10,000 digits
- **behavior change:** numbers are limited to 10,000 digits
  (`Dentaku::NumericLimits::MAX_DIGITS`). Ruby does bignum arithmetic in
  single C calls that `Timeout` can't interrupt, so `7 ^ 100000000`,
  `1 << 10000000000`, `ROUND(1e100000000)` or `LEFT("abc", 1e100000000)`
  could tie up a thread for hours. `^` and `<<` are checked before they run,
  arithmetic, bitwise and `MUL` results are checked after, and function
  arguments are checked when coerced. Past the limit they raise
  `Dentaku::ArgumentError` (`evaluate` returns `nil`)

## [v4.2.0] 2026-11-18
- `XOR` works as an operator, like `AND` and `OR`: `a XOR b` (#344). It
  shares their precedence and treats `null` as false, as the function does
- `NOT` works as a prefix operator, aliased as `!`: `NOT a`, `!(a > 5)`
  (#345). It binds looser than comparisons, so `NOT a > 5` is
  `NOT (a > 5)`. `NOT(...)` and `NOT (...)` are still the function
- `AND (a, b)` and `OR (a, b)` with a space before the parenthesis call the
  functions, as `XOR (a, b)` already did, instead of failing to parse
- `-` right after `CASE`, `WHEN`, `THEN` or `ELSE` is a negation:
  `CASE x WHEN 1 THEN -1 END` failed to parse
- `ROUNDUP` and `ROUNDDOWN` round the number as written. They scaled by a
  Float power of ten, so `ROUNDDOWN(x, 2)` with `x = 0.29` returned `0.28`
  and `ROUNDUP(x, 2)` with `x = 0.07` returned `0.08`. Like `ROUND`, they now
  return the input's type: a decimal literal gives a BigDecimal rather than a
  Float (#172)
- `solve` and `solve!` accept arrays of hashes and nested arrays, e.g.
  `percents: [{ percent: 75 }, { percent: "30 + bonus" }]`. They raised a
  `TokenizerError` because each hash was parsed as a formula string (#208).
  `evaluate` and `evaluate!` also take a hash, solving each of its values.
  A formula still can't reference another element of its own array
- `PrintVisitor` keeps the parentheses an index needs, as #268 and #316 did
  for operators: `(a + b)[0]` printed as `a + b[0]`, which indexes only `b`.
  `HumanizeVisitor` also groups function calls before an index, so
  `FILTER(...)[0]` no longer reads as `... greater than 20[0]`
- `PrintVisitor` prints array literals as written, e.g. `{a, 1 + 2}`.
  It printed the evaluated Ruby array, so `{1, 2}` became `[1, 2]`, which does
  not parse, and an array of variables raised `UnboundVariableError`
- `Calculator#store` skips nested-hash flattening when no value is a Hash,
  and builds Symbol keys' names from `Symbol#name`. Storing a flat 124-key
  hash drops from 51µs / 998 allocations to 16µs / 250 allocations
- `MUL` works: it was added in 3.2.0 (#158) but never loaded, so every call
  raised "Undefined function mul". `MUL(2, 3, 4)` now returns `24`
- remove `lib/dentaku/token_matchers.rb`, unused since the 2015 parser
  rewrite. `require 'dentaku'` never loaded it, so this only affects code that
  required `dentaku/token_matchers` itself
- add `Calculator#humanize` and `HumanizeVisitor`, which render a formula as
  plain English: `humanize('IF(tenure >= 2, base * 1.1, base)')` returns
  `"if tenure is greater than or equal to 2 then base times 1.1 else base"`.
  Values passed as the second argument replace their variables in the
  output. Nodes without a phrase (e.g. custom functions) fall back to
  `PrintVisitor` (#338)
- **behavior change:** when a key passed to `solve` / `solve!` is also stored
  in the calculator's memory, other formulas now see the solved value, no
  matter what order the keys are in. Previously they could read the stored
  value instead, depending on hash order (#256). Stored values still break
  cycles, so self-referential formulas such as `x: "x + 1"` work as before
- add member access: `.name` directly after `]`, `)` or another member
  access reads a hash value by name, so `FILTER(users, u, u.age > 20)[0].name`
  and `users[0].account.year` work (#208, #346). String and symbol keys are
  accepted (case-insensitively unless `case_sensitive: true`); a missing key
  or a non-hash operand raises `Dentaku::ArgumentError`. Member names must
  look like identifiers, whitespace before the dot is not allowed, and dotted
  identifiers such as `user.age` are unchanged. Custom visitors need a
  `visit_member_access` method to walk formulas that use it
- **behavior change:** accessing into `NULL` now returns `NULL` instead of
  raising, for both `a[0]` and `a.name`, so `FILTER(...)[0][0]` and
  `FILTER(...)[0].name` are `NULL` when nothing matches. Indexing into other
  non-indexable values (numbers, booleans) still raises

## [v4.1.0] 2026-10-14
- `NumericParser` compiles its regular expressions once instead of on every
  call. `Comparator#cast` runs one per string operand of every comparison,
  which made the regex compilation the single largest cost of evaluating a
  typical condition: `country = 'US'` evaluated 30k times drops from 0.47s
  to 0.07s
- fix dependency analysis of `AND` / `OR` chains taking exponential time
  when a short-circuit probe raises (e.g. a zero denominator), a 4.0.0
  regression on the normal `evaluate!` path (#355)
- `duration()` only accepts exact unit names (`day`, `days`, `month`,
  `months`, `year`, `years`); units merely containing one, such as
  `dayofmonth`, are now rejected
- `case_sensitive` is no longer shared between calculator instances. The
  tokenizer read the setting from a class-level variable that every
  calculator overwrote, so calculators with different settings running in
  parallel threads could silently fold identifiers to the wrong case and
  return wrong results. Casing is now applied only by the calculator's own
  parser; `Tokenizer#tokenize` keeps identifiers' source casing and
  `TokenScanner.case_sensitive` is removed
- key the bulk-solver dependency-order cache by the resolved dependency graph,
  so changing formulas or stored context cannot reuse an incompatible order
  from another solve with the same variable names.
- **behavior change:** `XOR` with three or more arguments is now the
  exclusive OR of all of them (true when an odd number are true), matching
  Excel and `XOR(XOR(a, b), c)`. It previously returned true only when
  exactly one argument was true, so `XOR(true, true, true)` changes from
  `false` to `true`. Results with one or two arguments are unchanged (#349)


## [v4.0.2] 2026-08-02
- the 4.0.1 guard against arithmetic that rejects a well-typed operand only
  worked on Ruby 3.4+. Ruby 3.2 and 3.3 do not raise for an oversized
  exponent: `Integer#**` warns and returns `Float::INFINITY`, so there was
  nothing to rescue and `Infinity` still leaked out of the non-bang
  `Calculator#evaluate` (#332). Arithmetic now also rejects a non-finite
  result computed from finite operands, so `evaluate` returns `nil` and
  `evaluate!` raises `Dentaku::ArgumentError` on every supported Ruby.
  Operands that are already infinite are passed through unchanged.

## [v4.0.1] 2026-08-02
- parsing no longer executes user functions. The three parse-time operand
  validators (`Arithmetic`, `Negation`, and the logical combinators) asked
  each operand for its dependencies without static mode, which evaluates
  short-circuit guards -- so an `IF` or `CASE` used as an operand ran its
  predicate while the parser was still building the node. `Calculator#ast`
  and `Calculator#identifiers` could therefore raise from inside a
  user-registered function, contrary to the documented contract that
  `identifiers` never evaluates guards or functions (#197). Regression
  introduced in 3.5.6 (ecd46bf); evaluation and short-circuiting during
  `evaluate`/`dependencies` are unchanged.
- functions registered under a name that another calculator already registered
  no longer render as `#<Class:0x...>` in error messages; every generated
  function class now has a stable `to_s` of
  `Dentaku::AST::Function::<Name>` (#264)
- arithmetic operations that reject an otherwise well-typed operand (notably
  `^` with an oversized exponent) now raise `Dentaku::ArgumentError` instead of
  leaking a raw Ruby `ArgumentError`, so the non-bang `Calculator#evaluate`
  returns `nil` as documented rather than raising (#332)
- `Calculator#store` restores only the keys it set instead of snapshotting the
  whole memory hash, so evaluation cost no longer scales with the number of
  stored variables (#336). Measured on 20k evaluations of a two-variable
  formula: 34.5 -> 18.6 us/eval with 20,000 variables in memory, and flat
  across memory sizes. Block-scoping semantics are unchanged; when the
  identifier cache is enabled the previous whole-hash snapshot is still used,
  because evaluation writes into memory in that mode.
- document what the `add_function` return type argument actually does: it is
  consulted at parse time to decide whether a call is a valid arithmetic
  operand, is never coerced or checked at runtime, and has no observable
  effect outside arithmetic (#303)
- the test suite no longer depends on example ordering: the module-level
  caching opt-ins are reset before each example, since they have no public
  disable and leaked between examples

## [v4.0.0] 2026-08-01
BREAKING CHANGES
- require Ruby 3.2 or newer
- `Calculator.new` takes keyword arguments; the AST cache must now be passed
  explicitly via `ast_cache:` instead of as leftover options, unknown options
  raise `ArgumentError`, and the passed values are no longer mutated
- `Dentaku::Error` is now a module included by all Dentaku exceptions, so
  `rescue Dentaku::Error` also catches `Dentaku::ArgumentError` and
  `Dentaku::ZeroDivisionError`; exceptions that previously subclassed
  `Dentaku::Error` now subclass `Dentaku::BaseError`
- unify exception metadata naming: the "required vs. received" pair is now
  `expected:` / `actual:` everywhere (previously a mix of `expect:`/`actual:`,
  `for:`/`value:`, `at_least:`/`given:`, and `exact:`/`given:`); arity
  expectations are an Integer or Range (`expected: 1..` means "at least one")
  and `actual:` always carries the offending value itself, not its class
- `meta[:operation]` is now always the AST class and `meta[:operator]` the
  method symbol (previously `ParseError` used `:operator` for the class);
  `NodeError#child` is renamed to `#operand` (it holds the failing operand's
  position, `:left` / `:right` / `:node`) and `NodeError#expect` to `#expected`;
  `function_name:` metadata carries bare names (`'AND'`, not `'AND()'`)
- `Dentaku::Error#recipient_variable` is renamed to `#assigned_to`
- bitwise operations on non-integer operands raise `:incompatible_type`
  (previously `:invalid_operator`) with a descriptive message instead of a
  bare "Dentaku::ArgumentError"
- indexing into a non-indexable value (e.g. `a[0]` where `a` is a number,
  `NULL`, or a boolean) now raises `Dentaku::ArgumentError` instead of
  silently returning a bit-reference result or leaking a raw Ruby
  `NoMethodError`; an incompatible index type (e.g. a string index into an
  array) raises `Dentaku::ArgumentError` instead of a raw `TypeError`
- `AND` / `OR` short-circuit: an unbound variable no longer raises when the
  bound operand already decides the result (#234); formulas are documented
  as pure, and misspelled identifiers on never-taken branches are no longer
  reported at evaluation time (use `dependencies` for static validation)
- `TokenMatcher` no longer builds function matchers via `method_missing`; use
  `TokenMatcher.function(name)` (the unused `math_neg_pow` / `math_neg_mul`
  matcher symbols were removed)

OTHER CHANGES
- add `volatile:` option to `add_function` / `add_functions` / function
  registration for functions that read external state or return different
  values across calls; volatile functions are never executed during
  dependency analysis, so a conditional guarded by one reports all branches
  as dependencies (and `evaluate!` requires variables from every branch),
  and the guard is evaluated exactly once per `evaluate!` instead of twice
  (#339, thanks @d-krushinsky)
- add `Calculator#identifiers`, a purely syntactic listing of every
  identifier a formula could reference regardless of branching -- nothing
  is evaluated and stored variables are not subtracted (#197, #339)
- cache flags can be set per calculator (`cache_ast:`,
  `cache_dependency_order:`), defaulting to the module-level settings
- module-level `Dentaku.aliases` is resolved lazily, so aliases set after a
  calculator was created (including the implicit top-level calculator) apply
- `CASE` expressions only report dependencies for the branch that would be
  taken when the switch value is resolvable
- operand type-mismatch parse errors now read as natural English: the parser
  preserves the node-level message ("Dentaku::AST::Addition requires operands
  that are numeric or compatible types, not string") instead of rebuilding a
  misleading one ("requires incompatible operands, but got string"); the
  metadata-derived fallback message says "compatible" rather than
  "incompatible" (idea from #341, thanks @moskvin)
- `Dentaku::ArgumentError`, `ParseError`, and `TokenizerError` build their own
  default messages from `reason` and `meta` (existing message text is
  unchanged); `Parser#fail!` and `Tokenizer#fail!` reduce to one-liners
- fix parsing of `CASE` statements with an unparenthesized operation as the
  switch expression (`CASE a % 5 WHEN ...`), which also makes `PrintVisitor`
  output for such statements re-parseable
- fix `recipient_variable` being nil inside `solve` blocks, a regression
  introduced in 3.5.4 (#333)
- fix crashes on two error paths: the parser's unbalanced-parenthesis report
  raised a Ruby `ArgumentError` instead of a `ParseError`, and the tokenizer's
  zero-width-match report raised a `KeyError` instead of a `TokenizerError`
- document Ruby compatibility policy
- modernize low-risk Ruby syntax
- remove Travis CI configuration

## [v3.5.8] 2026-08-01
- unify numeric matching and parsing
- fix frozen-string-literal warning
- fix alias function calls with whitespace before the opening parenthesis
  (#335, thanks @DirkDoes)
- declare `tsort` as an explicit dependency for Ruby 4.1 (#334, thanks @david942j)
- fix dependency resolution order for mixed-case variables in case-sensitive
  bulk expressions (#353, thanks @connortorrell)
- stop exposing downcased aliases of constants to case-sensitive bulk expressions,
  and fix the memory fallback missing mixed-case values
- return a String from `name` for Ruby Math functions and functions registered
  under a Symbol, per the `Module#name` contract (#348, thanks @toy)
- test against Ruby 3.0 through 4.0 (2.5 - 2.7 are no longer covered by CI)

## [v3.5.7] 2025-12-16
- fix misclassification of unary minus as subtraction
- fix parsing empty function call

## [v3.5.6] 2025-10-20
- fix comparison of Hash with integer
- refactor case parsing
- remove input mutation
- fix bug with arithmetic node validation

## [v3.5.5] 2025-08-20
- fix percentages in print visitor
- repo cleanup
- fix modulo zero
- fix array arithmetic
- refactor parser

## [v3.5.4] 2024-08-13
- add support for default value for PLUCK function
- improve error handling for MAP/ANY/ALL functions
- fix modulo / percentage operator determination
- fix string casing bug with bulk expressions
- add explicit gem dependency for BigDecimal

## [v3.5.3] 2024-07-04
- add support for empty array literals
- add support for quoted identifiers
- add REDUCE function
- add INTERCEPT function
- improve date/time parsing an arithmetic
- improve custom class arithmetic
- fix IF dependency

## [v3.5.2] 2023-12-06
- add ABS function
- add array support for AST visitors
- add support for function callbacks
- improve support for date / time values
- improve error messaging for invalid arity
- improve AVG function accuracy
- validate enum arguments at parse time
- support adding multiple functions at once to global registry
- fix bug in print visitor precedence checking
- fix handling of Math::DomainError
- fix invalid cast

## [v3.5.1] 2022-10-24
- add bitwise shift left and shift right operators
- improve numeric conversions
- improve parse exceptions
- improve bitwise exceptions
- include variable name in bulk expression exceptions

## [v3.5.0] 2022-03-17
- fix bug with function argument count
- add XOR operator
- make function args publicly accessible
- better argument handling for collection functions
- better dependency reporting for collection functions
- allow ruby math-backed functions to be serialized
- improve scientific notation handling
- improve comparator argument errors
- respect case sensitivity in nested case statments
- add visitor pattern

## [v3.4.2] 2021-07-14
- add FILTER function
- add concurrent-ruby dependency to make global calculator object thread safe
- add Ruby 3 support
- allow formulas to access intermediate context values
- fix incorrect Ruby Math function return type
- fix context mutation bug
- fix dependency resolution bug

## [v3.4.1] 2020-12-12
- prevent extra evaluations in bulk expression solver

## [v3.4.0] 2020-12-07
- allow access to intermediate values of flattened hashes
- catch invalid array syntax in the parse phase
- drop support for Ruby < 2.5, add support for Ruby 2.7
- add support for subtracting date literals
- improve error handling
- improve math function implementation
- add caching for calculated variable values
- allow custom unbound variable handling block at Dentaku module level
- add enum functions `ANY`, `ALL`, `MAP` and `PLUCK`
- allow self-referential formulas in bulk expression solver
- misc internal fixes and enhancements

## [v3.3.4] 2019-11-21
- bugfix release

## [v3.3.3] 2019-11-20
- date / duration addition and subtraction
- validate arity for custom functions with variable arity
- make AST serializable with Marshal.dump
- performance optimization for arithmetic node validation
- support lazy evaluation for expensive values
- short-circuit IF function
- better error when empty string is used in arithmetic operation

## [v3.3.2] 2019-06-10
- add ability to pre-load AST cache
- fix negation node bug

## [v3.3.1] 2019-03-26
- better errors for parse failures and exceptions in internal functions
- fix Ruby 2.6.0 deprecation warnings
- fix issue with functions in nested case statements

## [v3.3.0] 2018-12-04
- add array literal syntax
- return correct type from string function AST nodes

## [v3.2.1] 2018-10-24
- make `evaluate` rescue more exceptions

## [v3.2.0] 2018-03-14
- add `COUNT` and `AVG` functions
- add unicode support 😎
- fix CASE parsing bug
- allow dependency filtering based on context
- add variadic MUL function
- performance optimization

## [v3.1.0] 2018-01-10
- allow decimals with no leading zero
- nested hash and array support in bulk expression solver
- add a variadic SUM function
- support array arguments to min, max, sum, and Math functions
- add case-sensitive variable support
- allow opt-out of nested data for performance boost

## [v3.0.0] 2017-10-11
- add && and || as aliases for AND and OR
- add hexadecimal literal support
- add the SWITCH function
- add AND and OR functions
- add array access
- make UnboundVariableError show all missing values
- cast inputs to numeric function to numeric
- fix issue with zero-arity functions used as function args
- fix division when context values contain one or more strings
- drop Ruby 1.9 support

## [v2.0.11] 2017-05-08
- fix dependency checking for logical AST nodes
- make `CONCAT` variadic
- fix casting strings to numeric in negation operations
- add date/time support
- add `&` (bitwise and) and `|` (bitwise or) operators
- fix incompatibility with 'mathn' module
- add `CONTAINS` string function
- allow storage of nested hashes in calculator memory
- allow duck type arithmetic
- fix error handling code to work with Ruby 2.4.0
- allow calculators to store own registry of functions
- add timezone support to time literals
- optimizations

## [v2.0.10] 2016-12-30
- fix string function initialization bug
- fix issues with CASE statements
- allow injecting AST cache

## [v2.0.9] 2016-09-19
- namespace tokenization errors
- automatically coerce arguments to string functions as strings
- selectively disable or clear AST cache

## [v2.0.8] 2016-05-10
- numeric input validations
- fail with gem-specific error for invalid arithmetic operands
- add `LEFT`, `RIGHT`, `MID`, `LEN`, `FIND`, `SUBSTITUTE`, and `CONCAT` string functions

## [v2.0.7] 2016-02-25
- fail with gem-specific error for parsing issues
- support NULL literals and nil variables
- keep reference to variable that caused failure when bulk-solving

## [v2.0.6] 2016-01-26
- support array parameters for external functions
- support case statements
- support precision for `ROUNDUP` and `ROUNDDOWN` functions
- prevent errors from corrupting calculator memory

## [v2.0.5] 2015-09-03
- fix bug with detecting unbound nodes
- silence warnings
- allow registration of custom token scanners

## [v2.0.4] 2015-09-03
- fix BigDecimal conversion bug
- add caching for bulk expression solving dependency order
- allow for custom configuration for token scanners

## [v2.0.3] 2015-08-25
- bug fixes
- performance enhancements
- code cleanup

## [v2.0.1] 2015-08-15
- add support for boolean literals
- implement basic parse-time type checking

## [v2.0.0] 2015-08-07
- shunting-yard parser for performance enhancement and AST generation
- AST caching for performance enhancement
- support comments in formulas
- support all functions from the Ruby Math module

## [v1.2.6] 2015-05-30
- support custom error handlers for systems of formulas

## [v1.2.5] 2015-05-23
- fix memory leak

## [v1.2.2] 2014-12-19
- performance enhancements
- unary minus bug fixes
- preserve provided hash keys for systems of formulas

## [v1.2.0] 2014-10-21
- add dependency resolution to automatically solve systems of formulas

## [v1.1.0] 2014-07-30
- add strict evaluation mode to raise `UnboundVariableError` if not all variable values are provided
- return division results as `BigDecimal` values

## [v1.0.0] 2014-03-06
- cleanup and 1.0 release

## [v0.2.14] 2014-01-24
- add modulo operator
- add unary percentage operator
- support registration of custom functions at runtime

## [v0.2.10] 2012-12-10
- return integer result for exact division, decimal otherwise

## [v0.2.9] 2012-10-17
- add `ROUNDUP` / `ROUNDDOWN` functions

## [v0.2.8] 2012-09-30
- make function name matching case-insensitive

## [v0.2.7] 2012-09-26
- support passing arbitrary expressions as function arguments

## [v0.2.6] 2012-09-19
- add `NOT` function

## [v0.2.5] 2012-06-20
- add exponent operator
- add support for digits in variable identifiers

## [v0.2.4] 2012-02-29
- add support for `min < x < max` syntax for inequality ranges

## [v0.2.2] 2012-02-22
- support `ROUND` to arbitrary decimal place on older Rubies
- ensure case is preserved for string values

## [v0.2.1] 2012-02-12
- add `ROUND` function

## [v0.1.3] 2012-01-31
- add support for string datatype

## [v0.1.1] 2012-01-24
- change from square bracket to parentheses for top-level evaluation
- add `IF` function

## [v0.1.0] 2012-01-20
- initial release

[UNRELEASED]: https://github.com/rubysolo/dentaku/compare/v4.2.2...HEAD
[v4.2.2]: https://github.com/rubysolo/dentaku/compare/v4.2.1...v4.2.2
[v4.2.1]: https://github.com/rubysolo/dentaku/compare/v4.2.0...v4.2.1
[v4.2.0]: https://github.com/rubysolo/dentaku/compare/v4.1.0...v4.2.0
[v4.1.0]: https://github.com/rubysolo/dentaku/compare/v4.0.2...v4.1.0
[v4.0.2]: https://github.com/rubysolo/dentaku/compare/v4.0.1...v4.0.2
[v4.0.1]: https://github.com/rubysolo/dentaku/compare/v4.0.0...v4.0.1
[v4.0.0]: https://github.com/rubysolo/dentaku/compare/v3.5.8...v4.0.0
[v3.5.8]: https://github.com/rubysolo/dentaku/compare/v3.5.7...v3.5.8
[v3.5.7]: https://github.com/rubysolo/dentaku/compare/v3.5.6...v3.5.7
[v3.5.6]: https://github.com/rubysolo/dentaku/compare/v3.5.5...v3.5.6
[v3.5.5]: https://github.com/rubysolo/dentaku/compare/v3.5.4...v3.5.5
[v3.5.4]: https://github.com/rubysolo/dentaku/compare/v3.5.3...v3.5.4
[v3.5.3]: https://github.com/rubysolo/dentaku/compare/v3.5.2...v3.5.3
[v3.5.2]: https://github.com/rubysolo/dentaku/compare/v3.5.1...v3.5.2
[v3.5.1]: https://github.com/rubysolo/dentaku/compare/v3.5.0...v3.5.1
[v3.5.0]:  https://github.com/rubysolo/dentaku/compare/v3.4.2...v3.5.0
[v3.4.2]:  https://github.com/rubysolo/dentaku/compare/v3.4.1...v3.4.2
[v3.4.1]:  https://github.com/rubysolo/dentaku/compare/v3.4.0...v3.4.1
[v3.4.0]:  https://github.com/rubysolo/dentaku/compare/v3.3.4...v3.4.0
[v3.3.4]:  https://github.com/rubysolo/dentaku/compare/v3.3.3...v3.3.4
[v3.3.3]:  https://github.com/rubysolo/dentaku/compare/v3.3.2...v3.3.3
[v3.3.2]:  https://github.com/rubysolo/dentaku/compare/v3.3.1...v3.3.2
[v3.3.1]:  https://github.com/rubysolo/dentaku/compare/v3.3.0...v3.3.1
[v3.3.0]:  https://github.com/rubysolo/dentaku/compare/v3.2.1...v3.3.0
[v3.2.1]:  https://github.com/rubysolo/dentaku/compare/v3.2.0...v3.2.1
[v3.2.0]:  https://github.com/rubysolo/dentaku/compare/v3.1.0...v3.2.0
[v3.1.0]:  https://github.com/rubysolo/dentaku/compare/v3.0.0...v3.1.0
[v3.0.0]:  https://github.com/rubysolo/dentaku/compare/v2.0.11...v3.0.0
[v2.0.11]:  https://github.com/rubysolo/dentaku/compare/v2.0.10...v2.0.11
[v2.0.10]:  https://github.com/rubysolo/dentaku/compare/v2.0.9...v2.0.10
[v2.0.9]:  https://github.com/rubysolo/dentaku/compare/v2.0.8...v2.0.9
[v2.0.8]:  https://github.com/rubysolo/dentaku/compare/v2.0.7...v2.0.8
[v2.0.7]:  https://github.com/rubysolo/dentaku/compare/v2.0.6...v2.0.7
[v2.0.6]:  https://github.com/rubysolo/dentaku/compare/v2.0.5...v2.0.6
[v2.0.5]:  https://github.com/rubysolo/dentaku/compare/v2.0.4...v2.0.5
[v2.0.4]:  https://github.com/rubysolo/dentaku/compare/v2.0.3...v2.0.4
[v2.0.3]:  https://github.com/rubysolo/dentaku/compare/v2.0.1...v2.0.3
[v2.0.1]:  https://github.com/rubysolo/dentaku/compare/v2.0.0...v2.0.1
[v2.0.0]:  https://github.com/rubysolo/dentaku/compare/v1.2.6...v2.0.0
[v1.2.6]:  https://github.com/rubysolo/dentaku/compare/v1.2.5...v1.2.6
[v1.2.5]:  https://github.com/rubysolo/dentaku/compare/v1.2.2...v1.2.5
[v1.2.2]:  https://github.com/rubysolo/dentaku/compare/v1.2.0...v1.2.2
[v1.2.0]:  https://github.com/rubysolo/dentaku/compare/v1.1.0...v1.2.0
[v1.1.0]:  https://github.com/rubysolo/dentaku/compare/v1.0.0...v1.1.0
[v1.0.0]:  https://github.com/rubysolo/dentaku/compare/v0.2.14...v1.0.0
[v0.2.14]: https://github.com/rubysolo/dentaku/compare/v0.2.10...v0.2.14
[v0.2.10]: https://github.com/rubysolo/dentaku/compare/v0.2.9...v0.2.10
[v0.2.9]:  https://github.com/rubysolo/dentaku/compare/v0.2.8...v0.2.9
[v0.2.8]:  https://github.com/rubysolo/dentaku/compare/v0.2.7...v0.2.8
[v0.2.7]:  https://github.com/rubysolo/dentaku/compare/v0.2.6...v0.2.7
[v0.2.6]:  https://github.com/rubysolo/dentaku/compare/v0.2.5...v0.2.6
[v0.2.5]:  https://github.com/rubysolo/dentaku/compare/v0.2.4...v0.2.5
[v0.2.4]:  https://github.com/rubysolo/dentaku/compare/v0.2.2...v0.2.4
[v0.2.2]:  https://github.com/rubysolo/dentaku/compare/v0.2.1...v0.2.2
[v0.2.1]:  https://github.com/rubysolo/dentaku/compare/v0.1.3...v0.2.1
[v0.1.3]:  https://github.com/rubysolo/dentaku/compare/v0.1.1...v0.1.3
[v0.1.1]:  https://github.com/rubysolo/dentaku/compare/v0.1.0...v0.1.1
[v0.1.0]:  https://github.com/rubysolo/dentaku/commit/68724fd9c8fa637baf7b9d5515df0caa31e226bd
