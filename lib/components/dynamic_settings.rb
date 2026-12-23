# frozen_string_literal: true

#
# Copyright (C) 2021 - present Instructure, Inc.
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

require "config_file"
require "active_support/core_ext/hash/indifferent_access"
require "dynamic_settings/prefix_proxy"

module DynamicSettings
  def self.config_data
    ConfigFile.load("dynamic_settings")
  end

  def self.find(prefix = nil, tree: :config, service: :canvas)
    data = config_data&.dig(tree, service)
    data = data&.[](prefix) if prefix
    PrefixProxy.new(data)
  end
end
