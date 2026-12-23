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

require "nokogiri"

describe GroupsController do
  it "returns team details rather than a social workspace" do
    user_session(account_admin_user)
    group = Account.default.groups.create!(name: "Uncategorized")
    get "/api/v1/groups/#{group.id}"
    expect(response).to be_successful
    expect(response.parsed_body.fetch("name")).to eq(group.name)
  end
end
