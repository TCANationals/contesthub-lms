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
require_relative "../helpers/course_common"
require_relative "../helpers/files_common"
require_relative "../helpers/groups_common"
require_relative "../helpers/groups_shared_examples"
require_relative "../helpers/wiki_and_tiny_common"

describe "groups" do
  include_context "in-process server selenium tests"
  include CourseCommon
  include FilesCommon
  include GroupsCommon
  include WikiAndTinyCommon

  setup_group_page_urls

  context "as a student" do
    before :once do
      @student = User.create!(name: "Student 1")
      @teacher = User.create!(name: "Teacher 1")
      course_with_student({ user: @student, active_course: true, active_enrollment: true })
      @course.enroll_teacher(@teacher).accept!
      group_test_setup(4, 1, 1)
      # adds all students to the group
      add_users_to_group(@students + [@student], @testgroup.first)
    end

    before do
      user_session(@student)
    end

    #-------------------------------------------------------------------------------------------------------------------
    describe "home page" do
      it_behaves_like "home_page", :student

      it "only allows group members to access the group home page", priority: "1" do
        get url
        expect(f(".recent-activity-header")).to be_displayed
        verify_no_course_user_access(url)
      end

      describe "for concluded course" do
        it "is not accessible to students" do
          course = Course.create!(name: "course 1")
          teacher = User.create!(name: "Teacher 1")
          course.enroll_teacher(teacher).accept!
          student = User.create!(name: "Student 1")
          en = course.enroll_student(student)
          en.workflow_state = "active"
          en.save!
          course.reload

          category = course.group_categories.create!(name: "category")
          course.groups.create!(name: "Test Group", group_category: category)
          course.groups.first.add_user student
          course.update(conclude_at: 1.day.ago, workflow_state: "completed")

          user_session(student)
          get "/groups/#{course.groups.first.id}"

          expect(driver.current_url).to eq dashboard_url
          expect(f(".ic-flash-error")).to be_displayed
        end

        it "is accessible to teachers" do
          course = Course.create!(name: "course 1")
          teacher = User.create!(name: "Teacher 1")
          course.enroll_teacher(teacher).accept!
          student = User.create!(name: "Student 1")
          en = course.enroll_student(student)
          en.workflow_state = "active"
          en.save!
          course.reload

          category = course.group_categories.create!(name: "category")
          course.groups.create!(name: "Test Group", group_category: category)
          course.groups.first.add_user student
          course.update(conclude_at: 1.day.ago, workflow_state: "completed")

          user_session(teacher)
          url = "/groups/#{course.groups.first.id}"
          get url

          expect(driver.current_url).to end_with url
        end
      end

      it "hides groups for inaccessible courses in groups list", priority: "2" do
        term = EnrollmentTerm.find(@course.enrollment_term_id)
        term.end_at = 2.days.ago
        term.save!
        @course.restrict_student_past_view = true
        @course.save
        get "/groups"
        expect(f("#content")).not_to contain_css(".previous_groups")
      end
    end

    #-------------------------------------------------------------------------------------------------------------------
    describe "people page" do

      it "displays and show a list of group members", priority: "1" do
        get people_page
        # Checks that all students and teachers created in setup are listed on page
        expect(ff(".student_roster .user_name").size).to eq 5
        expect(ff(".teacher_roster .user_name").size).to eq 1
      end

      it "shows only active members in groups to students", priority: "2" do
        get people_page
        student_enrollment = StudentEnrollment.last
        student = User.find(student_enrollment.user_id)
        expect(f(".student_roster")).to contain_css("a[href*='#{student.id}']")
        student_enrollment.workflow_state = "inactive"
        student_enrollment.save!
        refresh_page
        expect(f(".student_roster")).not_to contain_css("a[href*='#{student.id}']")
      end

      it "allows access to people page only within the scope of a group", priority: "1" do
        get people_page
        expect(f(".roster.student_roster")).to be_displayed
        verify_no_course_user_access(people_page)
      end
    end

    #-------------------------------------------------------------------------------------------------------------------

    #-------------------------------------------------------------------------------------------------------------------
    # We have the funky indenting here because we will remove this once the granular
    # permission stuff is released, and I don't want to complicate the git history
    # for this file
    RSpec.shared_examples "group_pages_student_granular_permissions" do
      describe "pages page" do
        it_behaves_like "pages_page", :student

        it "allows group members to create a page", priority: "1" do
          skip_if_firefox("known issue with firefox https://bugzilla.mozilla.org/show_bug.cgi?id=1335085")
          get pages_page
          manually_create_wiki_page("yo", "this be a page")
        end

        it "allows all group members to access a page", priority: "1" do
          @page = @testgroup.first.wiki_pages.create!(title: "Page", user: @teacher)
          # Verifying with a few different group members should be enough to ensure all group members can see it
          verify_member_sees_group_page

          user_session(@students.first)
          verify_member_sees_group_page
        end

        it "only allows group members to access pages", priority: "1" do
          get pages_page
          expect(f(".new_page")).to be_displayed
          verify_no_course_user_access(pages_page)
        end
      end
    end

    describe "With granular permissions" do
      it_behaves_like "group_pages_student_granular_permissions"
    end

    #-------------------------------------------------------------------------------------------------------------------
    describe "Files page on old UI" do
      before(:once) do
        Account.site_admin.enable_feature! :files_a11y_rewrite
        Account.site_admin.enable_feature! :files_a11y_rewrite_toggle
      end

      before do
        @student.set_preference(:files_ui_version, "v1")
      end

      it_behaves_like "files_page_old_ui", :student

      it "only allows group members to access files", priority: "1" do
        get files_page
        verify_no_course_user_access(files_page)
      end
    end

    describe "Files page on files rewrite UI" do
      before(:once) do
        Account.site_admin.enable_feature! :files_a11y_rewrite
        Account.site_admin.enable_feature! :files_a11y_rewrite_toggle
      end

      before do
        @student.set_preference(:files_ui_version, "v2")
      end

      it_behaves_like "files_page_files_rewrite_ui", :student

      it "only allows group members to access files on new files UI", priority: "1" do
        get files_page
        verify_no_course_user_access(files_page)
      end
    end
  end
end
