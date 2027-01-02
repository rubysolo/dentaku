require_relative '../function'

Dentaku::AST::Function.register(:round, :numeric, lambda do |numeric, places = 0|
  places = Dentaku::NumericParser.ensure_integer!(places || 0, bits: 31)
  numeric = Dentaku::NumericParser.ensure_numeric!(numeric)
  # Rational#round builds 10**places
  Dentaku::NumericLimits.check_digits!(places.abs) if numeric.is_a?(Rational)
  numeric.round(places)
rescue ::FloatDomainError => e
  raise Dentaku::ArgumentError.for(:invalid_value, actual: numeric, expected: 'finite number'), e.message
end)
