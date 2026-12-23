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
module Csp::CourseHelper
  def self.included(course_class)
    course_class.add_setting :csp_disabled, boolean: true, default: false
  end

  def can_update_csp_settings?(user, session)
    account.grants_right?(user, session, :manage_courses_admin) && !csp_locked?
  end

  def can_view_csp_settings?
    # must be enabled at account level to see course settings
    root_account.feature_enabled?(:javascript_csp) && account.csp_enabled?
  end

  def csp_enabled?
    account.csp_enabled? && csp_inherited?
  end

  def csp_inherited?
    csp_locked? || !csp_disabled?
  end

  delegate :csp_locked?, to: :account

  def inherit_csp!
    self.csp_disabled = false
    save!
  end

  def disable_csp!
    self.csp_disabled = true
    save!
  end

  def csp_whitelisted_domains(request = nil, include_files:)
    account.csp_whitelisted_domains(request, include_files:)
  end
end
