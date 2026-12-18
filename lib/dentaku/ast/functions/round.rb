require_relative '../function'

Dentaku::AST::Function.register(:round, :numeric, lambda do |numeric, places = 0|
  Dentaku::NumericParser.ensure_numeric!(numeric).round(Dentaku::NumericParser.ensure_numeric!(places || 0).to_i)
rescue ::FloatDomainError => e
  raise Dentaku::ArgumentError.for(:invalid_value, actual: numeric, expected: 'finite number'), e.message
end)
