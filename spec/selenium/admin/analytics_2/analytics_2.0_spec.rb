# frozen_string_literal: true

#
# Copyright (C) 2019 - present Instructure, Inc.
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

require_relative "../../common"
require_relative "../pages/admin_account_page"

describe "analytics in Canvas" do
  include_context "in-process server selenium tests"
  include AdminSettingsPage

  it "does not expose analytics in account navigation" do
    admin = account_admin_user(active_all: true)
    user_session(admin)
    visit_admin_settings_tab(admin.account.id)
    expect(admin_left_nav_menu.text.split("\n")).not_to include("Analytics")
  end
end
