# frozen_string_literal: true

#
# Copyright (C) 2018 - present Instructure, Inc.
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
#
class TokenScopes
  def self.all_scopes
    @_all_scopes ||= api_routes.pluck(:scope).freeze
  end

  def self.api_routes
    return @_api_routes if @_api_routes

    regex = %r{^/(api/v1/.+|.*files/:(file_)?id/download)(\(\.:format\))?$}
    routes = Rails.application.routes.routes.filter_map do |route|
      next unless regex.match?(route.path.spec.to_s)

      {
        controller: route.defaults[:controller]&.to_sym,
        action: route.defaults[:action]&.to_sym,
        verb: route.verb,
        path: TokenScopesHelper.path_without_format(route),
        scope: TokenScopesHelper.scope_from_route(route).freeze,
      }
    end
    @_api_routes = routes.uniq { |route| route[:scope] }.freeze
  end

  def self.reset!
    @_api_routes = nil
    @_all_scopes = nil
  end
end
