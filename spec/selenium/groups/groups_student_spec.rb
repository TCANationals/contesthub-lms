# frozen_string_literal: true

#
# Copyright (C) 2012 - present Instructure, Inc.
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

require_relative "../common"
require_relative "../helpers/groups_common"

describe "student groups" do
  include_context "in-process server selenium tests"
  include GroupsCommon

  let(:group_name) { "Windfury" }
  let(:group_category_name) { "cat1" }

  def wait_for_spinner(&)
    wait_for_transient_element(".spinner-container", &)
  end
  describe "as a student" do
    before do
      course_with_student_logged_in(active_all: true)
    end

    it "restricts students from accessing groups in unpublished course", priority: "1" do
      group_test_setup(1, 1, 1)
      add_user_to_group(@students.first, @testgroup[0])
      @course.workflow_state = "unpublished"
      @course.save!
      user_session(@students.first)
      get "/courses/#{@course.id}/groups"
      expect(f("#unauthorized_message")).to be_displayed
    end

    describe "student group search" do
      before do
        seed_students(2)
        seed_groups(1, 2)
        add_users_to_group(@students, @testgroup.first)
        get "/courses/#{@course.id}/groups"
      end

      it "works for searching by user's name" do
        wait_for_spinner { f('[data-testid="group-search-input"]').send_keys(@students.first.name) }
        wait_for_ajaximations
        expect(ff("div[role='listitem']").length).to eq 1
        f("[data-testid=\"open-group-dropdown-#{@testgroup.first.name}\"]").click
        expect(f("div[role='listitem']")).to include_text(@students.first.name)
      end

      it "works for searching by group's name" do
        wait_for_spinner { f('[data-testid="group-search-input"]').send_keys(@testgroup.last.name) }
        wait_for_ajaximations
        expect(ff("div[role='listitem']").length).to eq 1
        expect(f("div[role='listitem']")).to include_text(@testgroup.last.name)
      end
    end
  end
end
