require "concurrent"

module Dentaku
  @silence_deprecations = false
  @issued_deprecations = Concurrent::Map.new

  def self.silence_deprecations?
    @silence_deprecations
  end

  def self.silence_deprecations=(value)
    @silence_deprecations = value
  end

  # Warns once per message: formulas may be parsed on every evaluation.
  def self.deprecate(message)
    return if silence_deprecations?
    return if @issued_deprecations.put_if_absent(message, true)

    warn("[DEPRECATION] Dentaku: #{message}")
  end
end
