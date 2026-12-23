# frozen_string_literal: true

require_relative "../../spec/coverage_tool"

SimpleCov.root File.expand_path("../../lib/components", __dir__)
SimpleCov.coverage_dir "../../coverage"
CoverageTool.start("component-#{File.basename(Dir.pwd)}")
