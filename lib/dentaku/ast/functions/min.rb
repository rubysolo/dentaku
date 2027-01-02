require_relative '../function'

Dentaku::AST::Function.register(:min, :numeric, lambda do |*args|
  args.flatten.map { |arg| Dentaku::NumericParser.ensure_numeric!(arg) }.min
rescue ::ArgumentError => e
  raise if e.is_a?(Dentaku::Error)
  # NaN can't be compared
  raise Dentaku::ArgumentError.for(:invalid_value, function_name: 'MIN'), "MIN() #{e.message}"
end)
