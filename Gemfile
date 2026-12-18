source "https://rubygems.org"

# Specify your gem's dependencies in dentaku.gemspec
gemspec

group :development, :test do
  # pbt requires Ruby >= 3.3; property specs skip themselves on 3.2.
  gem 'pbt', '~> 1.1' if Gem.ruby_version >= Gem::Version.new('3.3')
  gem 'pry'
  gem 'pry-byebug'
  gem 'pry-stack_explorer'
  gem 'rake'
  gem 'rspec'
  gem 'rubocop'
  # Stay on the 0.x line: simplecov 1.0 (2026-07) removed SimpleCov.running,
  # which the RubyMine/IntelliJ coverage runner still relies on. Lift this
  # once the IDE integration supports 1.0.
  gem 'simplecov', '< 1.0'
end
