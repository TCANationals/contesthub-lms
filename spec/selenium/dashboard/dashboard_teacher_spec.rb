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

require_relative "../common"
require_relative "../helpers/notifications_common"
require_relative "../assignments/page_objects/assignment_create_edit_page"
require_relative "../helpers/items_assign_to_tray"

describe "dashboard" do
  include NotificationsCommon
  include ItemsAssignToTray

  include_context "in-process server selenium tests"

  context "as a teacher" do
    before do
      course_with_teacher_logged_in(active_cc: true)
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

    context "stream items" do
      before :once do
        setup_notification(@teacher, name: "Assignment Created")
      end

      it "shows an assignment stream item under Recent Activity in dashboard", priority: "1" do
        assignment_model({ submission_types: ["online_text_entry"], course: @course })
        get "/"
        f("#DashboardOptionsMenu_Container button").click
        fj('span[role="menuitemradio"]:contains("Recent Activity")').click
        find(".toggle-details").click
        expect(fj('.fake-link:contains("Unnamed")')).to be_present
      end

      # EVAL-3711 Remove this test when instui_nav feature flag is removed
      it "does not show an unpublished assignment under recent activity under dashboard", :ignore_js_errors do
        # manually creating assignment as assignment created through backend are published by default
        get "/courses/#{@course.id}/assignments"
        wait_for_ajaximations

        # create assignment
        f(".new_assignment").click
        wait_for_ajaximations
        f("#assignment_name").send_keys("unpublished assignment")
        f("input[type=checkbox][id=assignment_text_entry]").click

        formatted_date = format_date_for_view(1.day.from_now(Time.zone.now), "%m/%d/%Y")
        update_due_date(0, formatted_date)

        expect_new_page_load { f(".btn-primary[type=submit]").click }
        wait_for_ajaximations

        get "/"
        f("#DashboardOptionsMenu_Container button").click
        fj('span[role="menuitemradio"]:contains("Recent Activity")').click
        expect(f(".no_recent_messages")).to be_truthy
      end

      it "does not show an unpublished assignment under recent activity under dashboard with the instui nav feature flag on", :ignore_js_errors do
        @course.root_account.enable_feature!(:instui_nav)
        # manually creating assignment as assignment created through backend are published by default
        get "/courses/#{@course.id}/assignments"
        wait_for_ajaximations

        # create assignment
        f("[data-testid='new_assignment_button']").click
        wait_for_ajaximations
        f("#assignment_name").send_keys("unpublished assignment")
        f("input[type=checkbox][id=assignment_text_entry]").click

        formatted_date = format_date_for_view(1.day.from_now(Time.zone.now), "%m/%d/%Y")
        update_due_date(0, formatted_date)

        expect_new_page_load { f(".btn-primary[type=submit]").click }
        wait_for_ajaximations

        get "/"
        f("#DashboardOptionsMenu_Container button").click
        fj('span[role="menuitemradio"]:contains("Recent Activity")').click
        expect(f(".no_recent_messages")).to be_truthy
      end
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

  context "as a teacher in an unpublished course" do
    before do
      course_with_teacher_logged_in(active_course: false)
    end

    it "does not show an unpublished assignment for an unpublished course", priority: "2" do
      name = "venkman"
      due_date = Time.zone.now.utc + 2.days
      assignment = @course.assignments.create(name:,
                                              submission_types: "online",
                                              due_at: due_date,
                                              lock_at: 1.week.from_now,
                                              unlock_at: due_date)

      get "/"
      expect(f(".coming_up")).to include_text(name)

      assignment.unpublish
      get "/"
      expect(f(".coming_up")).not_to include_text(name)
    end
  end
end
