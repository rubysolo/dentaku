require "bigdecimal"
require "concurrent"
require "dentaku/calculator"
require "dentaku/version"

module Dentaku
  @enable_ast_caching = false
  @enable_dependency_order_caching = false
  @enable_identifier_caching = false
  @aliases = {}
  @silence_deprecations = false
  @issued_deprecations = Concurrent::Map.new

  def self.evaluate(expression, data = {}, &block)
    calculator.value.evaluate(expression, data, &block)
  end

  def self.evaluate!(expression, data = {}, &block)
    calculator.value.evaluate!(expression, data, &block)
  end

  def self.enable_caching!
    enable_ast_cache!
    enable_dependency_order_cache!
    enable_identifier_cache!
  end

  def self.enable_ast_cache!
    @enable_ast_caching = true
  end

  def self.cache_ast?
    @enable_ast_caching
  end

  def self.enable_dependency_order_cache!
    @enable_dependency_order_caching = true
  end

  def self.cache_dependency_order?
    @enable_dependency_order_caching
  end

  def self.enable_identifier_cache!
    @enable_identifier_caching = true
  end

  def self.cache_identifier?
    @enable_identifier_caching
  end

  def self.aliases
    @aliases
  end

  def self.aliases=(hash)
    @aliases = hash
  end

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

  def self.calculator
    @calculator ||= Concurrent::ThreadLocalVar.new { Dentaku::Calculator.new }
  end
end

def Dentaku(expression, data = {})
  Dentaku.evaluate(expression, data)
end

def Dentaku!(expression, data = {})
  Dentaku.evaluate!(expression, data)
end
