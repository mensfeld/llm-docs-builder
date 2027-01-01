# frozen_string_literal: true

source 'https://rubygems.org'

gemspec

group :development do
  gem 'yard-lint'
end

group :test do
  # Coverage runs only on Ruby 4.1, so SimpleCov may drop support for older versions we test on
  gem 'simplecov', '~> 1.0', install_if: -> { RUBY_ENGINE == 'ruby' && RUBY_VERSION.start_with?('4.1.') }
  gem 'warning'
end
