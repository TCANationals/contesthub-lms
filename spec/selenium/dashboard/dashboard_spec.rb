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

require_relative "../common"
require_relative "../helpers/notifications_common"
require_relative "pages/k5_dashboard_page"
require_relative "pages/dashboard_page"

describe "dashboard" do
  include NotificationsCommon
  include K5DashboardPageObject
  include DashboardPage

  include_context "in-process server selenium tests"

  shared_examples_for "load events list" do
    it "loads events list sidebar", priority: "2" do
      get "/"
      wait_for_ajaximations
      expect(f(".events_list")).to be_displayed
    end
  end

  context "as a student" do
    before do
      course_with_student_logged_in(active_all: true)
      @course.default_view = "feed"
      @course.save!
    end

    it "shows an assignment stream item under Recent Activity in dashboard", priority: "1" do
      setup_notification(@student, name: "Assignment Created")
      assignment_model({ submission_types: ["online_text_entry"], course: @course })
      get "/"
      f("#DashboardOptionsMenu_Container button").click
      fj('span[role="menuitemradio"]:contains("Recent Activity")').click
      find(".toggle-details").click
      expect(fj('.fake-link:contains("Unnamed")')).to be_present
    end

    describe "course menu" do
      before do
        @course.update(start_at: 2.days.from_now, conclude_at: 4.days.from_now, restrict_enrollments_to_course_dates: false)
        Enrollment.update_all(created_at: 1.minute.ago)
        get "/"
      end

      it "displays course name in course menu", priority: "1" do
        f("#global_nav_courses_link").click
        expect(driver.current_url).not_to match(%r{/courses$})
        expect(fj("[aria-label='Courses tray'] h2:contains('Courses')")).to be_displayed
        wait_for_ajax_requests
        expect(fj("[aria-label='Courses tray'] a:contains('#{@course.name}')")).to be_displayed
      end

      it "displays student groups in header nav", priority: "2" do
        group = Group.create!(name: "group1", context: @course)
        group.add_user(@user)

        other_unpublished_course = course_factory
        other_group = Group.create!(name: "group2", context: other_unpublished_course)
        other_group.add_user(@user)

        get "/"

        f("#global_nav_groups_link").click
        expect(fj("[aria-label='Groups tray'] h2:contains('Groups')")).to be_displayed
        wait_for_ajax_requests

        list = fj("[aria-label='Groups tray']")
        expect(list).to include_text(group.name)
        expect(list).not_to include_text(other_group.name)
      end

      it "goes to a course when clicking a course link from the menu", priority: "1" do
        f("#global_nav_courses_link").click
        fj("[aria-label='Courses tray'] li a:contains('#{@course.name}')").click
        expect(driver.current_url).to match "/courses/#{@course.id}"
      end
    end

    it "validates the functionality of soft concluded courses in dropdown", priority: "1" do
      course_with_student(active_all: true, course_name: "a_soft_concluded_course", user: @user)
      c1 = @course
      c1.conclude_at = 1.week.ago
      c1.start_at = 1.month.ago
      c1.restrict_enrollments_to_course_dates = true
      c1.save!
      get "/"

      f("#global_nav_courses_link").click
      expect(fj("[aria-label='Courses tray'] h2:contains('Courses')")).to be_displayed
      expect(f("[aria-label='Courses tray']")).not_to include_text(c1.name)
    end

    it "shows recent feedback and it should work", priority: "1" do
      assign = @course.assignments.create!(title: "hi", due_at: 1.day.ago, points_possible: 5)
      assign.grade_student(@student, grade: "4", grader: @teacher)

      get "/"
      wait_for_ajaximations

      expect(f(".recent_feedback a")).to have_attribute("href", %r{courses/#{@course.id}/assignments/#{assign.id}/submissions/#{@student.id}})
      f(".recent_feedback a").click
      wait_for_ajaximations

      # submission page should load
      expect(f("h1").text).to eq "Submission Details"
    end

    it "validates the functionality of soft concluded courses on courses page", priority: "1" do
      term = EnrollmentTerm.new(name: "Super Term", start_at: 1.month.ago, end_at: 1.week.ago)
      term.root_account_id = @course.root_account_id
      term.save!
      c1 = @course
      c1.name = "a_soft_concluded_course"
      c1.update!(enrollment_term: term)
      c1.reload
      get "/courses"
      expect(fj("#past_enrollments_table a[href='/courses/#{@course.id}']")).to include_text(c1.name)
    end

    context "course menu customization" do
      it "always has a link to the courses page (with customizations)", priority: "1" do
        course_with_teacher({ user: @user, active_course: true, active_enrollment: true })
        get "/"
        f("#global_nav_courses_link").click
        expect(fj('[aria-label="Courses tray"] a:contains("All Courses")')).to be_present
      end
    end
  end

  context "as a teacher" do
    before do
      course_with_teacher_logged_in(active_cc: true)
    end

    it_behaves_like "load events list"

    context "restricted future courses" do
      before :once do
        term = EnrollmentTerm.new(name: "Super Term", start_at: 1.week.from_now, end_at: 1.month.from_now)
        term.root_account_id = Account.default.id
        term.save!
        course_with_student(active_all: true)
        @c1 = @course
        @c1.name = "a future course"
        @c1.update!(enrollment_term: term)

        course_with_student(active_course: true, user: @student)
        @c2 = @course
        @c2.name = "a restricted future course"
        @c2.restrict_student_future_view = true
        @c2.update!(enrollment_term: term)
      end

      before do
        user_session(@student)
      end

      it "shows future courses (even if restricted) to students on courses page" do
        get "/courses"
        expect(fj("#future_enrollments_table a[href='/courses/#{@c1.id}']")).to include_text(@c1.name)

        expect(f("#content")).not_to contain_css("#future_enrollments_table a[href='/courses/#{@c2.id}']") # should not have a link
        expect(f("#future_enrollments_table")).to include_text(@c2.name) # but should still show restricted future enrollment
      end

      it "does not show restricted future courses to students on courses page if configured on account" do
        a = @c2.account
        a.settings[:restrict_student_future_listing] = { value: true }
        a.save!
        get "/courses"
        expect(fj("#future_enrollments_table a[href='/courses/#{@c1.id}']")).to include_text(@c1.name)
        expect(f("#future_enrollments_table")).not_to include_text(@c2.name) # shouldn't be included at all
      end
    end
  end

  context "start course button" do
    context "as a teacher" do
      before :once do
        course_with_teacher(active_all: true)
      end

      before do
        user_session(@teacher)
      end

      it "does not show" do
        get "/"
        expect(f("body")).not_to contain_jqcss("#start_new_course")
      end

      it "launches classic 'create course modal' if teachers can create courses" do
        Account.default.update_attribute(:settings, { teachers_can_create_courses: true })
        get "/"
        f("#start_new_course").click
        expect(fj('.ui-dialog-title:contains("Start a New Course")')).to be_displayed
      end
    end

    context "as a sub-admin" do
      before :once do
        sub_acc = Account.create!(name: "sub_account", parent_account: Account.default)
        @sub_admin = account_admin_user(account: sub_acc)
      end

      before do
        user_session(@sub_admin)
      end

      it "does not show" do
        get "/"
        expect(f("body")).not_to contain_jqcss("#start_new_course")
      end
    end

    context "as teacher who is also a sub-admin" do
      before :once do
        course_with_teacher(active_all: true)
        sub_acc = Account.create!(name: "sub_account", parent_account: Account.default)
        @teacher.account.account_users.create!(user: @teacher, account: sub_acc)
      end

      before do
        user_session(@teacher)
      end

      it "launches classic 'create course modal'" do
        get "/"
        f("#start_new_course").click
        expect(fj('.ui-dialog-title:contains("Start a New Course")')).to be_displayed
      end
    end

    context "as a student" do
      before :once do
        student_in_course(active_all: true, course: @course)
      end

      before do
        user_session(@student)
      end

      it "does not show" do
        get "/"
        expect(f("body")).not_to contain_jqcss("#start_new_course")
      end
    end

    context "with create_course_subaccount_picker enabled" do
      before :once do
        Account.default.enable_feature!(:create_course_subaccount_picker)
      end

      context "as a teacher" do
        before :once do
          course_with_teacher(active_all: true)
        end

        before do
          user_session(@teacher)
        end

        it "does not show" do
          get "/"
          expect(f("body")).not_to contain_jqcss("#start_new_course")
        end

        it "launches new 'create course modal' if teachers can create courses" do
          Account.default.update_attribute(:settings, { teachers_can_create_courses_anywhere: false, teachers_can_create_courses: true })
          get "/"
          f("#start_new_course").click
          expect(fj('h2:contains("Create Course")')).to be_displayed
          expect(f("body")).not_to contain_jqcss("span:contains('Which account will this course be associated with?')")
          expect(f("body")).not_to contain_jqcss(".flashalert-message")
        end
      end

      context "as a sub-admin" do
        before :once do
          sub_acc = Account.create!(name: "sub_account", parent_account: Account.default)
          @sub_admin = account_admin_user(account: sub_acc)
        end

        before do
          user_session(@sub_admin)
        end

        it "launches new 'create course modal' if teachers can create courses" do
          get "/"
          f("#start_new_course").click
          expect(fj('h2:contains("Create Course")')).to be_displayed
          expect(f("body")).not_to contain_jqcss(".flashalert-message")
        end
      end

      context "as teacher who is also a sub-admin" do
        before :once do
          sub_acc = Account.create!(name: "sub_account", parent_account: Account.default)
          sub_acc_admin = account_admin_user(account: sub_acc)
          course_with_teacher(user: sub_acc_admin, active_all: true)
        end

        before do
          user_session(@teacher)
        end

        it "launches new 'create course modal'" do
          get "/"
          f("#start_new_course").click
          expect(fj('h2:contains("Create Course")')).to be_displayed
          expect(f("body")).not_to contain_jqcss(".flashalert-message")
        end

        it "ignores teacher mcc restrictions" do
          Account.default.update_attribute(:settings, { teachers_can_create_courses_anywhere: false, teachers_can_create_courses: true })
          get "/"
          f("#start_new_course").click
          expect(fj('h2:contains("Create Course")')).to be_displayed
          expect(f("body")).to contain_jqcss("span:contains('Which account will this course be associated with?')")
          expect(f("body")).not_to contain_jqcss(".flashalert-message")
        end
      end

      context "as a restricted root admin who is also a sub-admin" do
        it "show the proper picker regardless of lack of root permissions" do
          Account.default.update_attribute(:settings, { no_enrollments_can_create_courses: true })
          acc_admin = account_admin_user_with_role_changes(account: Account.default, role_changes: { manage_courses_add: false })
          sub_acc = Account.create!(name: "sub_account", parent_account: Account.default)
          account_with_role_changes(account: sub_acc, role_changes: { manage_courses_add: true })
          acc_admin.account_users.create!(account: sub_acc)
          user_session(acc_admin)
          get "/"
          f("#start_new_course").click
          expect(fj('h2:contains("Create Course")')).to be_displayed
          expect(f("body")).to contain_jqcss("span:contains('Which account will this course be associated with?')")
        end
      end

      context "as a student" do
        before :once do
          student_in_course(active_all: true, course: @course)
        end

        before do
          user_session(@student)
        end

        it "does not show" do
          get "/"
          expect(f("body")).not_to contain_jqcss("#start_new_course")
        end
      end
    end
  end
end
