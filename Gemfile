# frozen_string_literal: true

source "https://rubygems.org/"

require_relative "config/canvas_rails_switcher"

gem "bundler", "~> 2.2"
ruby ">= 3.4.1"

gem "bootsnap", "~> 1.27", require: false
gem "rails", "~> 8.0.0", ">= 8.0.5.2"
gem "rack", "~> 3.2"
gem "sqlite3", "~> 2.10", ">= 2.10.2"

gem "switchman", "~> 4.4"
gem "guardrail", "~> 3.1"
gem "switchman-inst-jobs", "~> 4.4"

gem "active_model_serializers", "~> 0.10.16"
gem "activerecord-pg-extensions", "~> 0.8", require: false
gem "addressable", "~> 2.10", require: false
gem "after_transaction_commit", require: false
gem "authlogic", github: "binarylogic/authlogic", ref: "d155fff4672595af99cb3488d9731f1efc595049"
gem "aws-sdk-applicationautoscaling", "~> 1.142", require: false
gem "aws-sdk-dynamodb", "~> 1.190", require: false
gem "aws-sdk-s3", "~> 1.249", require: false
gem "aws-sdk-sqs", "~> 1.134", require: false
gem "base64", require: false
gem "bcrypt", "~> 3.1"
gem "benchmark", "~> 0.4", require: false
gem "bigdecimal", "~> 3.1"
gem "browser", "~> 6.0", require: false
gem "business_time", "0.13.0"
gem "canvas_link_migrator", "~> 1.0"
gem "code_ownership", "~> 2.3"
gem "css_parser", "~> 3.0"
gem "csv", require: false
gem "datadog", "~> 2.32", require: false
gem "digest-murmurhash", ">= 1.1.0", require: false
gem "encrypted_cookie_store-instructure", "~> 1.2", require: "encrypted_cookie_store"
gem "folio-pagination", "~> 0.0.12", require: false
gem "graphql", "~> 2.6", ">= 2.6.15"
gem "graphql-batch", "~> 0.5"
gem "hashdiff", "~> 1.1", require: false
gem "highline", "~> 3.0", require: false
gem "httparty", "~> 0.25"
gem "i18n", "~> 1.15", require: false
gem "i18nliner", "~> 0.3"
gem "inst-jobs", "~> 3.7"
gem "inst-jobs-autoscaling", "2.1.1"
gem "inst-jobs-statsd", "~> 4.0"
gem "inst_access", "0.4.4"
gem "inst_statsd", "~> 3.0"
gem "json", "~> 2.19", ">= 2.19.9", require: false
gem "json-jwt", "~> 1.17", require: false
gem "json_schemer", "~> 2.0"
gem "link_header", "0.0.8"
gem "logger", "~> 1.5"
gem "mail", "~> 2.9", ">= 2.9.1", require: false
gem "method_source", "~> 1.1"
gem "mime-types", "~> 3.7"
gem "mini_magick", "~> 5.4"
gem "multi_json", "~> 1.21"
gem "net-http", "~> 0.11", require: false
gem "net-imap", require: false
gem "net-pop", require: false
gem "net-smtp", require: false
gem "nokogiri", require: false
gem "oj", "~> 3.17", ">= 3.17.3"
gem "ostruct", "~> 0.6", require: false
gem "outrigger", "~> 3.0"
gem "parallel", "~> 1.23", require: false
gem "pdf-reader", "~> 2.17"
gem "pg_query", "~> 6.0", require: false
gem "prosopite", "~> 2.6"
gem "pstore", "~> 0.3", require: false
gem "puma", "~> 7.0", require: false
gem "rails-observers", "0.1.5"
gem "redcarpet", "~> 3.6", require: false
gem "redis", "~> 5.0", require: false
gem "retriable", "~> 3.1"
gem "ritex", "1.0.1", require: false
gem "rotp", "~> 6.4", require: false
gem "rqrcode", "~> 3.0", require: false
gem "rss", "~> 0.3", require: false
gem "ruby-duration", "3.2.3", require: false
gem "rubyzip", "~> 3.9", require: "zip"
gem "saml2", "~> 3.1"
gem "sanitize", "~> 7.0", require: false
gem "scrypt", "~> 3.0"
gem "sexp_processor", "~> 4.17", require: false
gem "stackprof", github: "instructure/stackprof", branch: "switch-d3-data-to-iterative"
gem "swearjar", "~> 1.4", require: false
gem "syslog", "~> 0.1"
gem "twitter-text", "~> 3.1", require: false
gem "tzinfo", require: false
gem "wcag_color_contrast", "0.1.0"
gem "will_paginate", ">= 3.0", "< 5.0", require: false

group :icu do
  gem "ffi-icu", "~> 0.8"
end

group :jobs_server do
  gem "mimemagic", "~> 0.4.3"
end

group :postgres do
  gem "pg", "~> 1.7"
end

group :redis do
  gem "redis-clustering", "~> 5.0"
  gem "redis-scripting", "1.0.1"
end

group :development do
  gem "letter_opener", "~> 1.8"
  gem "spring-commands-parallel-rspec", "1.1.0"
  gem "spring-commands-rspec", "1.0.4"
  gem "spring-commands-rubocop", "~> 0.4"
  gem "ruby-lsp-rspec", "~> 0.1.18", require: false

  gem "debug", "~> 1.13", platform: :mri, require: false
end

group :test do
  gem "rails-controller-testing", "1.0.5"

  gem "dotenv", "~> 3.0", require: false
  gem "brakeman", "~> 8.1", require: false
  gem "simplecov-rcov", "~> 0.3", require: false

  gem "db-query-matchers", "~> 0.12"
  gem "rspec", "~> 3.12"
  gem "rspec_around_all", "0.2.0"
  gem "rspec-rails", "~> 8.1"
  gem "rspec-collection_matchers", "~> 1.2"

  gem "once-ler", "~> 2.3"

  gem "selenium-webdriver", "~> 4.55", require: false
  gem "testrailtagging", "0.3.8.7", require: false

  gem "webmock", "~> 3.18", require: false
  gem "timecop", "~> 0.9"
  gem "headless", "~> 3.0", require: false
  gem "luminosity_contrast", "0.2.1"
  gem "database_cleaner", "~> 2.0"
  gem "json-schema", "~> 6.2"
  gem "fakefs", "~> 1.2", require: false
  gem "webrick", require: false

  gem "jira_ref_parser", "1.0.1", require: false
  gem "rubocop", "~> 1.93", require: false
  gem "colorize", "~> 1.0", require: false
  gem "gergich", "~> 2.1", require: false

  gem "rubocop-performance", "~> 1.27", require: false
  gem "rubocop-factory_bot", "~> 2.22", require: false
  gem "rubocop-graphql", "~> 1.9", require: false
  gem "rubocop-rails", "~> 2.38", require: false
  gem "rubocop-rake", "~> 0.6", require: false
  gem "rubocop-rspec", "~> 3.11", require: false
  gem "rubocop-rspec_rails", "~> 2.33", require: false
end
