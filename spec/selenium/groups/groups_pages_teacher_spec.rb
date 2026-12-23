# frozen_string_literal: true

#
# Copyright (C) 2015 - present Instructure, Inc.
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
require_relative "../helpers/wiki_and_tiny_common"
require_relative "../helpers/files_common"
require_relative "../helpers/course_common"
require_relative "../helpers/groups_shared_examples"
require_relative "../files_v2/pages/files_page"

describe "groups" do
  include_context "in-process server selenium tests"
  include CourseCommon
  include FilesCommon
  include GroupsCommon
  include WikiAndTinyCommon
  include FilesPage

  setup_group_page_urls

  context "as a teacher" do
    before :once do
      @course = course_model.tap(&:offer!)
      @teacher = teacher_in_course(course: @course, name: "teacher", active_all: true).user
      group_test_setup(4, 1, 1)
      # adds all students to the group
      add_users_to_group(@students, @testgroup.first)
    end

    before do
      user_session(@teacher)
    end

    #-------------------------------------------------------------------------------------------------------------------
    describe "home page" do
      it_behaves_like "home_page", :teacher
    end

    #-------------------------------------------------------------------------------------------------------------------
    describe "people page" do

      it "displays and show a list of group members", priority: "2" do
        get people_page
        # Checks that all students and teachers created in setup are listed on page
        expect(ff(".student_roster .user_name").size).to eq 4
        expect(ff(".teacher_roster .user_name").size).to eq 2
      end

      it "shows both active and inactive members in groups to teachers", priority: "2" do
        get people_page
        expect(ff(".student_roster .user_name").size).to eq 4
        student_enrollment = StudentEnrollment.last
        student_enrollment.workflow_state = "inactive"
        student_enrollment.save!
        refresh_page
        expect(ff(".student_roster .user_name").size).to eq 4
      end
    end

    #-------------------------------------------------------------------------------------------------------------------

    #-------------------------------------------------------------------------------------------------------------------
    # We have the funky indenting here because we will remove this once the granular
    # permission stuff is released, and I don't want to complicate the git history
    # for this file
    RSpec.shared_examples "group_pages_teacher_granular_permissions" do
      describe "pages page" do
        it_behaves_like "pages_page", :teacher

        it "allows teachers to create a page", priority: "1" do
          skip_if_firefox("known issue with firefox https://bugzilla.mozilla.org/show_bug.cgi?id=1335085")
          get pages_page
          manually_create_wiki_page("stuff", "it happens")
        end

        it "allows teachers to access a page", priority: "1" do
          @page = @testgroup.first.wiki_pages.create!(title: "Page", user: @students.first)
          # Verifies teacher can access the group page & that it's the correct page
          verify_member_sees_group_page
        end

        it "has unique pages in the cloned groups", priority: "2" do
          @page = @testgroup.first.wiki_pages.create!(title: "Page", user: @students.first)
          get pages_page
          expect(f(".index-content")).to contain_css(".wiki-page-link")

          category = @course.group_categories.create!(name: "Group Category")
          @group_category.first.clone_groups_and_memberships(category)
          category.reload
          new_group = category.groups.first

          get "/groups/#{new_group.id}/pages"
          expect(f(".index-content")).not_to contain_css(".wiki-page-link")
        end
      end
    end

    describe "With granular permission on" do
      it_behaves_like "group_pages_teacher_granular_permissions"
    end

    #-------------------------------------------------------------------------------------------------------------------
    describe "Files page on old UI" do
      before(:once) do
        Account.site_admin.enable_feature! :files_a11y_rewrite
        Account.site_admin.enable_feature! :files_a11y_rewrite_toggle
      end

      before do
        @teacher.set_preference(:files_ui_version, "v1")
      end

      it_behaves_like "files_page_old_ui", :teacher
    end

    #-------------------------------------------------------------------------------------------------------------------
    describe "Files page on files rewrite UI" do
      before(:once) do
        Account.site_admin.enable_feature! :files_a11y_rewrite
        Account.site_admin.enable_feature! :files_a11y_rewrite_toggle
      end

      before do
        @teacher.set_preference(:files_ui_version, "v2")
      end

      it_behaves_like "files_page_files_rewrite_ui", :teacher
    end
  end
end
