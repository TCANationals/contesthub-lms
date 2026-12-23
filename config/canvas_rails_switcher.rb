# frozen_string_literal: true

#
# Copyright (C) 2016 - present Instructure, Inc.
#
# This file is part of Canvas.
#
# Canvas is free software: you can redistribute it and/or modify it under
# the terms of the GNU Affero General Public License as published by the Free
# Software Foundation, version 3 of the License.
#
# Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
# WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
# A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
# details.
#
# You should have received a copy of the GNU Affero General Public License along
# with this program. If not, see <http://www.gnu.org/licenses/>.

# This config file is used for switching environment variables
# that need to be set before rails initialization even starts.
# That's why it is required directly from the Gemfile.

# You can set the Rails version to use by:
# 1. CANVAS_RAILS="<supported version>"
# 2. Create a file RAILS_VERSION with <supported version> as the contents

# the default version (corresponding to the bare Gemfile.lock) must be listed first
SUPPORTED_RAILS_VERSIONS = %w[8.0].freeze

unless defined?($canvas_rails)
  file_path = File.expand_path("RAILS_VERSION", __dir__)

  if ENV["CANVAS_RAILS"]
    $canvas_rails = ENV["CANVAS_RAILS"]
    source = "the CANVAS_RAILS environment variable"
  elsif File.exist?(file_path)
    $canvas_rails = File.read(file_path).strip
    source = file_path
  else
    $canvas_rails = SUPPORTED_RAILS_VERSIONS.first
  end
end

unless SUPPORTED_RAILS_VERSIONS.any?($canvas_rails)
  raise "unsupported Rails version #{$canvas_rails} specified in #{source}"
end
