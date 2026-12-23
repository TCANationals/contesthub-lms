# frozen_string_literal: true

#
# Copyright (C) 2014 - present Instructure, Inc.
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

class AuthenticationProvider::Canvas < AuthenticationProvider
  def self.sti_name
    "canvas"
  end

  def self.singleton?
    true
  end

  def auth_provider_filter
    [nil, self]
  end

  def slo?
    false
  end

  def user_logout_redirect(controller, _current_user)
    controller.canvas_login_url unless controller.instance_variable_get(:@domain_root_account).auth_discovery_url
  end
end
