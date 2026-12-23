# frozen_string_literal: true

#
# Copyright (C) 2011 - present Instructure, Inc.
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

require_relative "../views_helper"

describe "users/user_dashboard" do
  it "welcomes a newly provisioned user before their first enrollment" do
    user = User.create!
    view_context(Account.default, user)
    render partial: "shared/dashboard_messages"
    expect(rendered).to include("Welcome to Canvas!", "Information")
  end

  it "offers the deployed source without the Instructure footer" do
    allow(Canvas).to receive(:revision).and_return("abc123")
    course_with_student
    view_context(@course, @user)
    assign(:courses, [@course])
    assign(:enrollments, [@enrollment])
    assign(:group_memberships, [])
    assign(:topics, [])
    assign(:upcoming_events, [])
    assign(:stream_items, [])

    render "users/user_dashboard"
    expect(rendered).to include('href="/contesthub-abc123.tar.gz"')
    expect(rendered).not_to include("ic-app-footer", "By Instructure")
  end

end
