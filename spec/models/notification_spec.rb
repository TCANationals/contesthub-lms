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

describe Notification do
  it "creates a new instance given valid attributes" do
    Notification.create!(notification_valid_attributes)
  end

  it "has a default delay_for" do
    notification_model
    expect(@notification.delay_for).to be >= 0
  end

  it "always has some subject" do
    expect(Notification.create!(name: "Testing").subject).not_to be_nil
  end

end
