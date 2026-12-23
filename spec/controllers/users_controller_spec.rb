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

require_relative "../helpers/k5_common"

describe UsersController do
  include K5Common

  let(:group_helper) { Factories::GradingPeriodGroupHelper.new }

  describe "activity_stream" do
    before do
      course_with_teacher(active_all: true)
      course_with_student(active_all: true, course: @course)
      user_session(@student)
    end

    context "with a suppressed assignment" do
      it "skips submission stream items for that assignment" do
        assignment = @course.assignments.create!(title: "some assignment", submission_types: ["online_text_entry"], suppress_assignment: true)
        sub = assignment.submit_homework @student, body: "submission"
        sub.add_comment author: @teacher, comment: "lol"
        get :activity_stream, params: { user_id: @student.id, only_active_courses: true }
        json = response.parsed_body
        expect(json.length).to eq 0
      end
    end

    context "with a non-suppressed assignment" do
      it "includes submission stream items for that assignment" do
        assignment = @course.assignments.create!(title: "some assignment", submission_types: ["online_text_entry"], suppress_assignment: false)
        sub = assignment.submit_homework @student, body: "submission"
        sub.add_comment author: @teacher, comment: "lol"
        get :activity_stream, params: { user_id: @student.id, only_active_courses: true }
        json = response.parsed_body
        expect(json.length).to eq 1
      end
    end
  end

  context "manageable_courses" do
    it "does not include deleted courses in manageable courses" do
      course_with_teacher_logged_in(course_name: "MyCourse1", active_all: 1)
      course1 = @course
      course1.destroy
      course_with_teacher(course_name: "MyCourse2", user: @teacher, active_all: 1)
      course2 = @course

      get "manageable_courses", params: { user_id: @teacher.id, term: "MyCourse" }
      expect(response).to be_successful

      courses = json_parse
      expect(courses.pluck("id")).to eq [course2.id]
    end

    it "does not include future teacher term courses in manageable courses" do
      course_with_teacher_logged_in(course_name: "MyCourse1", active_all: 1)
      term = @course.enrollment_term
      term.enrollment_dates_overrides.create!(
        enrollment_type: "TeacherEnrollment", start_at: 1.week.from_now, end_at: 2.weeks.from_now, context: term.root_account
      )

      get "manageable_courses", params: { user_id: @teacher.id, term: "MyCourse" }
      expect(response).to be_successful

      courses = json_parse
      expect(courses).to be_empty
    end

    it "sorts the results of manageable_courses by name" do
      course_with_teacher_logged_in(course_name: "B", active_all: 1)
      %w[c d a].each do |name|
        course_with_teacher(course_name: name, user: @teacher, active_all: 1)
      end

      get "manageable_courses", params: { user_id: @teacher.id }
      expect(response).to be_successful

      courses = json_parse
      expect(courses.pluck("label")).to eq %w[a B c d]
    end

    it "sorts the results of manageable_courses by term with default term first then alphabetically" do
      # Default term
      course_with_teacher_logged_in(course_name: "E", active_all: 1)
      future_term = EnrollmentTerm.create(start_at: 1.day.from_now, root_account: @teacher.account)
      past_term = EnrollmentTerm.create(start_at: 1.day.ago, root_account: @teacher.account)
      # Future terms
      %w[b a].each do |name|
        course_with_teacher(course_name: name, user: @teacher, active_all: 1, enrollment_term_id: future_term.id)
      end
      # Past terms
      %w[d c].each do |name|
        course_with_teacher(course_name: name, user: @teacher, active_all: 1, enrollment_term_id: past_term.id)
      end

      get "manageable_courses", params: { user_id: @teacher.id }
      expect(response).to be_successful

      courses = json_parse
      expect(courses.pluck("label")).to eq %w[E c d a b]
    end

    it "does not include courses for which the user doesnt have the appropriate rights" do
      @role1 = custom_account_role("subadmin", account: Account.default)
      account_admin_user_with_role_changes(role: @role1, role_changes: { read_course_content: false })
      course_with_user("TeacherEnrollment", course_name: "A", active_all: true, user: @admin)
      course_with_user("StudentEnrollment", course_name: "B", active_all: true, user: @admin)

      user_session(@admin)

      get "manageable_courses", params: { user_id: @admin.id }
      expect(response).to be_successful
      expect(json_parse.pluck("label")).to eq %w[A B]

      get "manageable_courses", params: { user_id: @admin.id, enforce_manage_grant_requirement: true }
      expect(response).to be_successful
      expect(json_parse.pluck("label")).to eq %w[A]
    end


    context "query matching" do
      before do
        course_with_teacher_logged_in(course_name: "Extra course", active_all: 1)
      end

      it "matches query to course id" do
        course_with_teacher(course_name: "Biology", user: @teacher, active_all: 1)
        get "manageable_courses", params: { user_id: @teacher.id, term: @course.id }
        expect(response).to be_successful
        courses = json_parse
        expect(courses.pluck("id")).to eq [@course.id]
      end

      it "matches query to course code" do
        course_code = "BIO 12239"
        course_with_teacher(course_name: "Biology", user: @teacher, active_all: 1)
        @course.course_code = course_code
        @course.save
        get "manageable_courses", params: { user_id: @teacher.id, term: course_code }
        expect(response).to be_successful
        courses = json_parse
        expect(courses.pluck("course_code")).to eq [course_code]
      end
    end

    context "concluded courses" do
      before do
        course_with_teacher_logged_in(course_name: "MyCourse1", active_all: 1)
        course1 = @course
        course1.workflow_state = "completed"
        course1.save!

        past_term = EnrollmentTerm.create(start_at: 14.days.ago, end_at: 7.days.ago, root_account: @teacher.account)
        course_with_teacher(course_name: "MyCourse2", user: @teacher, active_all: 1, enrollment_term_id: past_term.id)

        course_with_teacher(course_name: "MyOldCourse", user: @teacher, active_all: 1, enrollment_term_id: past_term.id)

        course_with_teacher(course_name: "MyCourse3", user: @teacher, active_all: 1)
      end

      it "does not include soft or hard concluded courses for teachers" do
        get "manageable_courses", params: { user_id: @teacher.id, term: "MyCourse" }
        expect(response).to be_successful
        courses = json_parse
        expect(courses.pluck("id")).to eq [@course.id]
      end

      it "does not include soft or hard concluded courses for admins" do
        account_admin_user
        user_session(@admin)

        get "manageable_courses", params: { user_id: @admin.id, term: "MyCourse" }
        expect(response).to be_successful
        courses = json_parse
        expect(courses.pluck("id")).to eq [@course.id]
      end

      it "includes concluded courses for teachers when passing include = 'concluded'" do
        get "manageable_courses", params: { user_id: @teacher.id, include: "concluded" }
        expect(response).to be_successful
        courses = json_parse

        expect(courses.pluck("course_code").sort).to eq %w[MyCourse1 MyCourse2 MyCourse3 MyOldCourse].sort
      end

      it "includes concluded courses for admins when passing include = 'concluded'" do
        account_admin_user
        user_session(@admin)

        get "manageable_courses", params: { user_id: @admin.id, include: "concluded" }
        expect(response).to be_successful
        courses = json_parse

        expect(courses.pluck("course_code").sort).to eq %w[MyCourse1 MyCourse2 MyCourse3 MyOldCourse].sort
      end

      it "includes courses with overridden dates as not concluded for teachers if the course period is active" do
        my_old_course = Course.find_by(course_code: "MyOldCourse")
        my_old_course.restrict_enrollments_to_course_dates = true
        my_old_course.start_at = 2.weeks.ago
        my_old_course.conclude_at = 2.weeks.from_now
        my_old_course.save!

        get "manageable_courses", params: { user_id: @teacher.id }
        expect(response).to be_successful
        courses = json_parse
        expect(courses.pluck("course_code")).to include("MyOldCourse")
      end

      it "includes courses with overridden dates as not concluded for admins if the course period is active" do
        my_old_course = Course.find_by(course_code: "MyOldCourse")
        my_old_course.restrict_enrollments_to_course_dates = true
        my_old_course.start_at = 2.weeks.ago
        my_old_course.conclude_at = 2.weeks.from_now
        my_old_course.save!

        account_admin_user
        user_session(@admin)

        get "manageable_courses", params: { user_id: @admin.id }
        expect(response).to be_successful
        courses = json_parse
        expect(courses.pluck("course_code")).to include("MyOldCourse")
      end
    end

    context "sharding" do
      specs_require_sharding

      it "is able to find courses on other shards" do
        course_with_teacher_logged_in(course_name: "Blah", active_all: 1)
        @shard1.activate do
          @other_account = Account.create
          @cs_course = @other_account.courses.create!(name: "A cross shard course", workflow_state: "available")
          @cs_course.enroll_user(@teacher, "TeacherEnrollment", enrollment_state: "active")
        end

        get "manageable_courses", params: { user_id: @teacher.id }
        # should sort the cross-shard course before the current shard one
        expect(json_parse.pluck("label")).to eq [@cs_course.name, @course.name]
      end
    end
  end

  context "when current_course_id is present" do
    before do
      course_with_teacher_logged_in(course_name: "LocaleTestCourse", active_all: true)

      # Simulate a course in Spanish
      @spanish_course = @course
      @spanish_course.locale = "es"
      @spanish_course.start_at = Time.zone.local(2025, 2, 1, 0, 0, 0)
      @spanish_course.conclude_at = Time.zone.local(2025, 5, 20, 0, 0, 0)
      @spanish_course.save!

      course_with_teacher(course_name: "CurrentCourse", user: @teacher, active_all: true)
      @current_course_catalan = @course
      @current_course_catalan.locale = "ca"
      @current_course_catalan.save!

      user_session(@teacher)
    end

    it "includes start_at_locale and end_at_locale using the current_course locale" do
      # Simulate importing a course set in Spanish to a course set to Catalan
      get "manageable_courses", params: {
        user_id: @teacher.id,
        current_course_id: @current_course_catalan.id,
        term: "LocaleTestCourse"
      }

      expect(response).to be_successful
      courses = json_parse
      returned_course = courses.find { |c| c["course_code"] == "LocaleTestCourse" }
      expect(returned_course).not_to be_nil

      expect(returned_course["start_at_locale"]).to be_present
      expect(returned_course["end_at_locale"]).to be_present

      expect(returned_course["start_at_locale"]).to eq("Febr 1, 2025 a les 0:00")
      expect(returned_course["end_at_locale"]).to eq("Maig 20, 2025 a les 0:00")
    end
  end

  context "when current_course_id is not present" do
    before do
      course_with_teacher_logged_in(course_name: "NoLocale", active_all: true)

      @course.start_at = 2.weeks.ago
      @course.conclude_at = 1.day.from_now
      @course.save!
    end

    it "returns nil for start_at_locale and end_at_locale" do
      get "manageable_courses", params: {
        user_id: @teacher.id,
        term: "NoLocale"
      }

      expect(response).to be_successful
      courses = json_parse

      returned_course = courses.find { |c| c["course_code"] == "NoLocale" }
      expect(returned_course).not_to be_nil

      expect(returned_course["start_at_locale"]).to be_nil
      expect(returned_course["end_at_locale"]).to be_nil
    end
  end

  describe "POST 'create'" do
    context "account admin creating users" do
      describe "successfully" do
        let!(:account) { Account.create! }

        before do
          user_with_pseudonym(account:)
          account.account_users.create!(user: @user)
          user_session(@user, @pseudonym)
        end

        it "creates a pre_registered user (in the correct account)" do
          post "create", params: { account_id: account.id, pseudonym: { unique_id: "jacob@instructure.com", sis_user_id: "testsisid" }, user: { name: "Jacob Fugal" } }, format: "json"
          expect(response).to be_successful
          p = Pseudonym.where(unique_id: "jacob@instructure.com").first
          expect(p.account_id).to eq account.id
          expect(p).to be_active
          expect(p.sis_user_id).to eq "testsisid"
          expect(p.user).to be_pre_registered
        end

        it "creates users with non-email pseudonyms" do
          post "create", params: { account_id: account.id, pseudonym: { unique_id: "jacob", sis_user_id: "testsisid", integration_id: "abc", path: "" }, user: { name: "Jacob Fugal" } }, format: "json"
          expect(response).to be_successful
          p = Pseudonym.where(unique_id: "jacob").first
          expect(p.account_id).to eq account.id
          expect(p).to be_active
          expect(p.sis_user_id).to eq "testsisid"
          expect(p.integration_id).to eq "abc"
          expect(p.user).to be_pre_registered
        end

        it "reassigns null values when passing empty strings for pseudonym[integration_id]" do
          post "create",
               params: { account_id: account.id,
                         pseudonym: { unique_id: "jacob", sis_user_id: "testsisid", integration_id: "", path: "" },
                         user: { name: "Jacob Fugal" } },
               format: "json"
          expect(response).to be_successful
          p = Pseudonym.where(unique_id: "jacob").first
          expect(p.account_id).to eq account.id
          expect(p).to be_active
          expect(p.sis_user_id).to eq "testsisid"
          expect(p.integration_id).to be_nil
          expect(p.user).to be_pre_registered
        end

        it "creates users with non-email pseudonyms and an email" do
          post "create", params: { account_id: account.id, pseudonym: { unique_id: "testid", path: "testemail@example.com" }, user: { name: "test" } }, format: "json"
          expect(response).to be_successful
          p = Pseudonym.where(unique_id: "testid").first
          expect(p.user.email).to eq "testemail@example.com"
        end

        it "does not require acceptance of the terms" do
          post "create", params: { account_id: account.id, pseudonym: { unique_id: "jacob@instructure.com" }, user: { name: "Jacob Fugal" } }
          expect(response).to be_successful
        end

        it "allows setting a password" do
          post "create", params: { account_id: account.id, pseudonym: { unique_id: "jacob@instructure.com", password: "asdfasdf", password_confirmation: "asdfasdf" }, user: { name: "Jacob Fugal" } }
          u = User.where(name: "Jacob Fugal").first
          expect(u).to be_present
          expect(u.pseudonym).not_to be_password_auto_generated
        end

        it "does not throw a 500 error without user params'" do
          post "create", params: { pseudonym: { unique_id: "jacob@instructure.com" }, account_id: account.id }
          expect(response).to be_successful
        end

        it "does not throw a 500 error without pseudonym params'" do
          post "create", params: { user: { name: "Jacob Fugal" }, account_id: account.id }
          assert_status(400)
          expect(response).not_to be_successful
        end

        it "strips whitespace from the unique_id" do
          post "create", params: { account_id: account.id, pseudonym: { unique_id: "spaceman@example.com " }, user: { name: "Spaceman" } }, format: "json"
          expect(response).to be_successful
          json = response.parsed_body
          p = Pseudonym.find(json["pseudonym"]["pseudonym"]["id"])
          expect(p.unique_id).to eq "spaceman@example.com"
          expect(p.user.email).to eq "spaceman@example.com"
        end

        it "does not raises RecordNotUnique when reactivating a user with a retired CC and capitalized Email type" do
          # First, create a user
          post "create",
               params: {
                 account_id: account.id,
                 pseudonym: {
                   unique_id: "tim.mariner@example.com",
                   sis_user_id: "041349",
                   integration_id: "StaffID: 041349",
                   send_confirmation: "False"
                 },
                 communication_channel: {
                   type: "Email",
                   skip_confirmation: "False"
                 },
                 user: {
                   name: "Tim Mariner",
                   sortable_name: "Mariner, Tim"
                 }
               },
               format: "json"
          expect(response).to be_successful

          # Get the created user and pseudonym
          pseudonym = Pseudonym.where(unique_id: "tim.mariner@example.com").first
          user = pseudonym.user

          # Verify we have a communication channel
          cc = user.communication_channels.where(path_type: "email").by_path("tim.mariner@example.com").first
          expect(cc).to be_present
          expect(cc.path_type).to eq "email"

          # Retire the communication channel and delete the user/pseudonym
          user.destroy!

          expect(user.reload.workflow_state).to eq "deleted"
          expect(cc.reload.workflow_state).to eq "retired"

          # Verify there's only ONE retired communication channel
          expect(CommunicationChannel.where(
            user_id: user.id,
            path_type: "email"
          ).count).to eq 1

          # Try to reactivate with capitalized "Email" type (this reproduces the bug)
          # The bug causes a database constraint violation
          post "create",
               params: {
                 account_id: account.id,
                 force_validations: "False",
                 enable_sis_reactivation: "True",
                 pseudonym: {
                   unique_id: "tim.mariner@example.com",
                   sis_user_id: "041349",
                   integration_id: "StaffID: 041349",
                   send_confirmation: "False"
                 },
                 communication_channel: {
                   type: "Email",
                   skip_confirmation: "True"
                 },
                 user: {
                   name: "Tim Mariner",
                   sortable_name: "Mariner, Tim"
                 }
               },
               format: "json"
          expect(response).to be_successful

          # User is reactivated.
          expect(user.reload.workflow_state).to eq "registered"
          expect(cc.reload.workflow_state).to eq "active"
        end
      end

      it "does not allow an admin to set the sis id when creating a user if they don't have privileges to manage sis" do
        account = Account.create!
        admin = account_admin_user_with_role_changes(account:, role_changes: { "manage_sis" => false })
        user_session(admin)
        post "create", params: { account_id: account.id, pseudonym: { unique_id: "jacob@instructure.com", sis_user_id: "testsisid" }, user: { name: "Jacob Fugal" } }, format: "json"
        expect(response).to be_successful
        p = Pseudonym.where(unique_id: "jacob@instructure.com").first
        expect(p.account_id).to eq account.id
        expect(p).to be_active
        expect(p.sis_user_id).to be_nil
        expect(p.user).to be_pre_registered
      end

      context "merge opportunity notifications" do
        before do
          @notification = Notification.create(name: "Merge Email Communication Channel", category: "Registration")
          @account = Account.create!
          user_with_pseudonym(account: @account)
          @account.account_users.create!(user: @user)
          user_session(@user, @pseudonym)
          @admin = @user

          @u = User.create! { |user| user.workflow_state = "registered" }
          communication_channel(@u, { username: "jacob@instructure.com", active_cc: true })
        end

        it "does not email a merge opportunity during provisioning" do
          @u.pseudonyms.create!(unique_id: "jon@instructure.com")

          post "create",
               params: {
                 account_id: @account.id,
                 pseudonym: {
                   unique_id: "jacob@instructure.com",
                   send_confirmation: "0"
                 },
                 user: {
                   name: "Jacob Fugal"
                 }
               },
               format: "json"
          expect(response).to be_successful
          p = Pseudonym.where(unique_id: "jacob@instructure.com").first
          expect(Message.where(communication_channel_id: p.user.email_channel, notification_id: @notification)).not_to exist
        end

        it "does not notify the user if the merge opportunity can't log in'" do
          post "create",
               params: {
                 account_id: @account.id,
                 pseudonym: {
                   unique_id: "jacob@instructure.com",
                   send_confirmation: "0"
                 },
                 user: {
                   name: "Jacob Fugal"
                 }
               },
               format: "json"
          expect(response).to be_successful
          p = Pseudonym.where(unique_id: "jacob@instructure.com").first
          expect(Message.where(communication_channel_id: p.user.email_channel, notification_id: @notification).first).to be_nil
        end
      end
    end
  end

  describe "GET 'grades_for_student'" do
    let_once(:all_grading_periods_id) { 0 }
    let_once(:course) { course_factory(active_all: true) }
    let_once(:student) { user_factory(active_all: true) }
    let_once(:student_enrollment) do
      course_with_user("StudentEnrollment", course:, user: student, active_all: true)
    end
    let_once(:grading_period_group) { group_helper.legacy_create_for_course(course) }
    let_once(:grading_period) do
      grading_period_group.grading_periods.create!(
        end_date: 2.months.from_now,
        start_date: 3.months.ago,
        title: "Some Semester"
      )
    end
    let(:json) { json_parse(response.body) }
    let(:grade) { json.fetch("grade") }
    let(:restrict_quantitative_data) { json.fetch("restrict_quantitative_data") }
    let(:grading_scheme) { json.fetch("grading_scheme") }

    before(:once) do
      assignment_1 = assignment_model(course:, due_at: Time.zone.now, points_possible: 10)
      assignment_1.grade_student(student, grade: "40%", grader: @teacher)
      assignment_2 = assignment_model(course:, due_at: 3.months.from_now, points_possible: 100)
      assignment_2.grade_student(student, grade: "100%", grader: @teacher)
    end

    def get_grades!(grading_period_id)
      get("grades_for_student", params: { grading_period_id:, enrollment_id: student_enrollment.id })
    end

    context "as a student" do
      before do
        user_session(student)
      end

      context "when requesting the course grade" do
        before(:once) do
          student_enrollment.scores.find_by!(course_score: true).update!(override_score: 89.2)
        end

        it "returns okay" do
          get_grades!(all_grading_periods_id)
          expect(response).to be_ok
          expect(restrict_quantitative_data).to be false
          expect(grading_scheme).to eq course.grading_standard_or_default.data
        end

        it "returns restrict_quantitative_data as true when student is restricted for the course context" do
          # truthy feature flag
          Account.default.enable_feature! :restrict_quantitative_data

          # truthy setting
          Account.default.settings[:restrict_quantitative_data] = { value: true, locked: true }
          Account.default.save!
          @course.restrict_quantitative_data = true
          @course.save!

          get_grades!(all_grading_periods_id)
          expect(restrict_quantitative_data).to be true
          expect(grading_scheme).to eq course.grading_standard_or_default.data
        end

        context "when Final Grade Override is enabled and allowed" do
          before(:once) do
            course.enable_feature!(:final_grades_override)
            course.update!(allow_final_grade_override: true)
          end

          it "sets the grade to the course override score when one exists" do
            get_grades!(all_grading_periods_id)
            expect(grade).to be 89.2
          end

          it "sets the grade to the computed course score when no course override score exists" do
            student_enrollment.scores.find_by!(course_score: true).update!(override_score: nil)
            get_grades!(all_grading_periods_id)
            expect(grade).to be 94.55
          end
        end

        it "sets the grade to the computed course score when Final Grade Override is not allowed" do
          course.enable_feature!(:final_grades_override)
          course.update!(allow_final_grade_override: false)
          get_grades!(all_grading_periods_id)
          expect(grade).to be 94.55
        end

        it "sets the grade to the computed course score when Final Grade Override is not enabled" do
          get_grades!(all_grading_periods_id)
          expect(grade).to be 94.55
        end
      end

      context "when requesting a specific grading period grade" do
        before(:once) do
          student_enrollment.scores.find_by!(grading_period:).update!(override_score: 89.2)
        end

        it "returns okay" do
          get_grades!(grading_period.id)
          expect(response).to be_ok
        end

        context "when Final Grade Override is enabled and allowed" do
          before(:once) do
            course.enable_feature!(:final_grades_override)
            course.update!(allow_final_grade_override: true)
          end

          it "sets the grade to the grading period override score when one exists" do
            get_grades!(grading_period.id)
            expect(grade).to be 89.2
          end

          it "sets the grade to the computed grading period score when no grading period override score exists" do
            student_enrollment.scores.find_by!(grading_period:).update!(override_score: nil)
            get_grades!(grading_period.id)
            expect(grade).to be 40.0
          end
        end

        it "sets the grade to the computed grading period score when Final Grade Override is not allowed" do
          course.enable_feature!(:final_grades_override)
          course.update!(allow_final_grade_override: false)
          get_grades!(grading_period.id)
          expect(grade).to be 40.0
        end

        it "sets the grade to the computed grading period score when Final Grade Override is not enabled" do
          course.disable_feature!(:final_grades_override)
          get_grades!(grading_period.id)
          expect(grade).to be 40.0
        end
      end
    end

    context "as a teacher" do
      let(:teacher) { course_with_user("TeacherEnrollment", course:, active_all: true).user }

      it "shows the computed score, even if override scores exist and feature is enabled" do
        course.enable_feature!(:final_grades_override)
        course.update!(allow_final_grade_override: true)
        user_session(teacher)
        student_enrollment.scores.find_by!(course_score: true).update!(override_score: 89.2)
        get_grades!(grading_period.id)
        expect(grade).to eq 40.0
      end

      it "shows restrict_quantitative_data as falsey by default" do
        user_session(teacher)
        get_grades!(grading_period.id)
        expect(restrict_quantitative_data).to be false
        expect(grading_scheme).to eq course.grading_standard_or_default.data
      end

      it "shows restrict_quantitative_data as true when teacher is restricted" do
        # truthy feature flag
        Account.default.enable_feature! :restrict_quantitative_data

        # truthy setting
        Account.default.settings[:restrict_quantitative_data] = { value: true, locked: true }
        Account.default.save!
        @course.restrict_quantitative_data = true
        @course.save!

        user_session(teacher)
        get_grades!(grading_period.id)
        expect(restrict_quantitative_data).to be true
        expect(grading_scheme).to eq course.grading_standard_or_default.data
      end
    end

    context "with unposted assignments" do
      before do
        unposted_assignment = assignment_model(
          course:,
          due_at: Time.zone.now,
          points_possible: 90
        )
        unposted_assignment.ensure_post_policy(post_manually: true)
        unposted_assignment.grade_student(student, grade: "100%", grader: @teacher)

        user_session(@teacher)
      end

      let(:response) do
        get("grades_for_student", params: { enrollment_id: student_enrollment.id })
      end

      context "when the requester can manage grades" do
        before do
          course.root_account.role_overrides.create!(
            permission: "view_all_grades", role: teacher_role, enabled: false
          )
        end

        it "allows access" do
          expect(response).to be_ok
        end

        it "returns the grade" do
          expect(json["grade"]).to eq 94.55
        end

        it "returns the unposted_grade" do
          expect(json["unposted_grade"]).to eq 97
        end
      end

      context "when the requester can view all grades" do
        before do
          course.root_account.role_overrides.create!(
            permission: "view_all_grades", role: teacher_role, enabled: true
          )
          course.root_account.role_overrides.create!(
            permission: "manage_grades", role: teacher_role, enabled: false
          )
        end

        it "allows access" do
          expect(response).to be_ok
        end

        it "returns the grade" do
          expect(json["grade"]).to eq 94.55
        end

        it "returns the unposted_grade" do
          expect(json["unposted_grade"]).to eq 97
        end
      end

      context "when the requester does not have permissions to see unposted grades" do
        before do
          course.root_account.role_overrides.create!(
            permission: "view_all_grades", role: teacher_role, enabled: false
          )
          course.root_account.role_overrides.create!(
            permission: "manage_grades", role: teacher_role, enabled: false
          )
        end

        it "returns unauthorized" do
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end

  end

  describe "GET 'grades'" do
    let_once(:all_grading_periods_id) { 0 }
    let_once(:course_1) { course_factory(active_all: true) }
    let_once(:teacher) { course_with_teacher(course: course_1, active_all: true).user }
    let_once(:student) { user_factory(active_all: true) }
    let_once(:student_enrollment) do
      course_with_user("StudentEnrollment", course: course_1, user: student, active_all: true)
    end
    let_once(:grading_period_group) { group_helper.legacy_create_for_course(course_1) }
    let_once(:grading_period) do
      grading_period_group.grading_periods.create!(
        end_date: 2.months.from_now,
        start_date: 3.months.ago,
        title: "Some Semester"
      )
    end
    let(:selected_period_id) { assigns[:grading_periods][course_1.id][:selected_period_id] }

    before(:once) do
      # Student must be enrolled in multiple courses for access to this page.
      course_2 = course_factory(active_all: true)
      course_with_user("StudentEnrollment", course: course_2, user: student, active_all: true)

      assignment_1 = assignment_model(course: course_1, due_at: Time.zone.now, points_possible: 10)
      assignment_1.grade_student(student, grade: "40%", grader: teacher)
      assignment_2 = assignment_model(course: course_1, due_at: 3.months.from_now, points_possible: 100)
      assignment_2.grade_student(student, grade: "100%", grader: teacher)
    end

    def get_grades!(grading_period_id: nil)
      params = {}
      params[:course_id] = course_1.id if grading_period_id.present?
      params[:grading_period_id] = grading_period_id if grading_period_id.present?
      get("grades", params:)
    end

    context "as a student" do
      let(:grade) { assigns[:grades][:student_enrollments][course_1.id] }

      before do
        user_session(student)
      end

      it "includes the grading periods when the course is using grading periods" do
        get_grades!
        response_periods = assigns[:grading_periods][course_1.id][:periods]
        expect(response_periods).to include grading_period
      end

      context "when requesting a specific grading period grade" do
        before(:once) do
          student_enrollment.scores.find_by!(grading_period:).update!(override_score: 89.2)
        end

        it "returns okay" do
          get_grades!(grading_period_id: grading_period.id)
          expect(response).to be_ok
        end

        context "when Final Grade Override is enabled and allowed" do
          before(:once) do
            course_1.enable_feature!(:final_grades_override)
            course_1.update!(allow_final_grade_override: true)
          end

          it "sets the grade to the grading period override score when one exists" do
            get_grades!(grading_period_id: grading_period.id)
            expect(grade).to be 89.2
          end

          it "sets the grade to the computed grading period score when no grading period override score exists" do
            student_enrollment.scores.find_by!(grading_period:).update!(override_score: nil)
            get_grades!(grading_period_id: grading_period.id)
            expect(grade).to be 40.0
          end
        end

        it "sets the grade to the computed grading period score when Final Grade Override is not allowed" do
          course_1.enable_feature!(:final_grades_override)
          course_1.update!(allow_final_grade_override: false)
          get_grades!(grading_period_id: grading_period.id)
          expect(grade).to be 40.0
        end

        it "sets the grade to the computed grading period score when Final Grade Override is not enabled" do
          course_1.disable_feature!(:final_grades_override)
          get_grades!(grading_period_id: grading_period.id)
          expect(grade).to be 40.0
        end

        it "sets the selected period id to the id of the requested grading period" do
          get_grades!(grading_period_id: grading_period.id)
          expect(selected_period_id).to be grading_period.id
        end
      end

      context "when not requesting a specific grading period and a grading period is current" do
        before(:once) do
          student_enrollment.scores.find_by!(grading_period:).update!(override_score: 89.2)
        end

        it "returns okay" do
          get_grades!
          expect(response).to be_ok
        end

        context "when Final Grade Override is enabled and allowed" do
          before(:once) do
            course_1.enable_feature!(:final_grades_override)
            course_1.update!(allow_final_grade_override: true)
          end

          it "sets the grade to the grading period override score when one exists" do
            get_grades!
            expect(grade).to be 89.2
          end

          it "sets the grade to the computed grading period score when no grading period override score exists" do
            student_enrollment.scores.find_by!(grading_period:).update!(override_score: nil)
            get_grades!
            expect(grade).to be 40.0
          end
        end

        it "sets the grade to the computed grading period score when Final Grade Override is not allowed" do
          course_1.enable_feature!(:final_grades_override)
          course_1.update!(allow_final_grade_override: false)
          get_grades!
          expect(grade).to be 40.0
        end

        it "sets the grade to the computed grading period score when Final Grade Override is not enabled" do
          course_1.disable_feature!(:final_grades_override)
          get_grades!
          expect(grade).to be 40.0
        end

        it "sets the selected period id to the id of the current grading period" do
          get_grades!(grading_period_id: grading_period.id)
          expect(selected_period_id).to be grading_period.id
        end
      end

      context "when not requesting a specific grading period and no grading period is current" do
        before(:once) do
          student_enrollment.scores.find_by!(course_score: true).update!(override_score: 89.2)
          grading_period.update!(start_date: 1.month.from_now)
        end

        it "returns okay" do
          get_grades!
          expect(response).to be_ok
        end

        context "when Final Grade Override is enabled and allowed" do
          before(:once) do
            course_1.enable_feature!(:final_grades_override)
            course_1.update!(allow_final_grade_override: true)
          end

          it "sets the grade to the course override score when one exists" do
            get_grades!
            expect(grade).to be 89.2
          end

          it "sets the grade to the computed course score when no course override score exists" do
            student_enrollment.scores.find_by!(course_score: true).update!(override_score: nil)
            get_grades!
            expect(grade).to be 94.55
          end
        end

        it "sets the grade to the computed course score when Final Grade Override is not allowed" do
          course_1.enable_feature!(:final_grades_override)
          course_1.update!(allow_final_grade_override: false)
          get_grades!
          expect(grade).to be 94.55
        end

        it "sets the grade to the computed course score when Final Grade Override is not enabled" do
          get_grades!
          expect(grade).to be 94.55
        end

        it "sets the selected grading period to '0' (All Grading Periods)" do
          get_grades!
          expect(selected_period_id).to be 0
        end
      end
    end

    context "with cross-shard grading periods" do
      specs_require_sharding

      let(:test_course) { course_factory(active_all: true) }
      let(:student1) { user_factory(active_all: true) }
      let(:student2) { user_factory(active_all: true) }
      let(:grading_period_group) { group_helper.legacy_create_for_course(test_course) }
      let!(:grading_period) do
        grading_period_group.grading_periods.create!(
          title: "Some Semester",
          start_date: 3.months.ago,
          end_date: 2.months.from_now
        )
      end
      let(:assignment_due_in_grading_period) do
        test_course.assignments.create!(
          due_at: 10.days.from_now(grading_period.start_date),
          points_possible: 10
        )
      end
      let(:another_test_course) { course_factory(active_all: true) }
      let(:test_student) do
        student = user_factory(active_all: true)
        course_with_user("StudentEnrollment", course: test_course, user: student, active_all: true)
        course_with_user("StudentEnrollment", course: another_test_course, user: student, active_all: true)
        student
      end

      it "uses global ids for grading periods" do
        course_with_user("StudentEnrollment", course: test_course, user: student1, active_all: true)
        @shard1.activate do
          account = Account.create!
          @course2 = course_factory(active_all: true, account:)
          course_with_user("StudentEnrollment", course: @course2, user: student1, active_all: true)
          grading_period_group2 = group_helper.legacy_create_for_course(@course2)
          @grading_period2 = grading_period_group2.grading_periods.create!(
            title: "Some Semester",
            start_date: 3.months.ago,
            end_date: 2.months.from_now
          )
        end

        user_session(student1)

        get "grades"
        expect(response).to be_successful
        selected_period_id = assigns[:grading_periods][@course2.id][:selected_period_id]
        expect(selected_period_id).to eq @grading_period2.id
      end
    end

    it "does not include designers in the teacher enrollments" do
      # teacher needs to be in two courses to get to the point where teacher
      # enrollments are queried
      @course1 = course_factory(active_all: true)
      @course2 = course_factory(active_all: true)
      @teacher = user_factory(active_all: true)
      @designer = user_factory(active_all: true)
      @course1.enroll_teacher(@teacher).accept!
      @course2.enroll_teacher(@teacher).accept!
      @course2.enroll_designer(@designer).accept!

      user_session(@teacher)
      get "grades", params: { course_id: @course.id }
      expect(response).to be_successful

      teacher_enrollments = assigns[:presenter].teacher_enrollments
      expect(teacher_enrollments).not_to be_nil
      teachers = teacher_enrollments.map(&:user)
      expect(teachers).to include(@teacher)
      expect(teachers).not_to include(@designer)
    end

    it "does not include student view students in the grade average calculation" do
      course_with_teacher_logged_in(active_all: true)
      course_with_teacher(active_all: true, user: @teacher)
      @s1 = student_in_course(active_user: true).user
      @s2 = student_in_course(active_user: true).user
      @test_student = @course.student_view_student
      @assignment = assignment_model(course: @course, points_possible: 5)
      @assignment.grade_student(@s1, grade: 3, grader: @teacher)
      @assignment.grade_student(@s2, grade: 4, grader: @teacher)
      @assignment.grade_student(@test_student, grade: 5, grader: @teacher)

      get "grades"
      expect(assigns[:presenter].course_grade_summaries[@course.id]).to eq({ score: 70, students: 2 })
    end

    context "across shards" do
      specs_require_sharding

      it "loads courses from all shards" do
        course_with_teacher_logged_in active_all: true
        @shard1.activate do
          account = Account.create!
          course = account.courses.create!
          @e2 = course.enroll_teacher(@teacher)
          @e2.update_attribute(:workflow_state, "active")
        end

        get "grades"
        expect(response).to be_successful
        enrollments = assigns[:presenter].teacher_enrollments
        expect(enrollments).to include(@e2)
      end
    end
  end

  describe "POST 'report_avatar_image'" do
    it "requires authentication" do
      post :report_avatar_image, params: { user_id: user_factory.id }, format: :json
      assert_status(401)
    end

    it "denies reporting an unrelated user's avatar" do
      other = user_factory
      course_with_student_logged_in(active_all: true)
      post :report_avatar_image, params: { user_id: other.id }, format: :json
      assert_forbidden
    end
  end

  describe "GET 'avatar_image'" do
    it "redirects to no-pic if avatars are disabled" do
      course_with_student_logged_in(active_all: true)
      get "avatar_image", params: { user_id: @user.id }
      expect(response).to redirect_to User.default_avatar_fallback
    end

    it "redirects to avatar silhouette if no avatar is set and avatars are enabled" do
      course_with_student_logged_in(active_all: true)
      @account = Account.default
      @account.enable_service(:avatars)
      @account.settings[:avatars] = "enabled_pending"
      @account.save!
      expect(@account.service_enabled?(:avatars)).to be_truthy
      get "avatar_image", params: { user_id: @user.id }
      expect(response).to redirect_to User.default_avatar_fallback
    end

    it "passes along the default fallback to placeholder image" do
      course_with_student_logged_in(active_all: true)
      @account = Account.default
      @account.enable_service(:avatars)
      @account.save!
      expect(@account.service_enabled?(:avatars)).to be_truthy
      get "avatar_image", params: { user_id: @user.id }
      expect(response).to redirect_to "http://test.host/images/messages/avatar-50.png"
    end

    it "takes an invalid id and return silhouette" do
      @account = Account.default
      @account.enable_service(:avatars)
      @account.save!
      expect(@account.service_enabled?(:avatars)).to be_truthy
      get "avatar_image", params: { user_id: "a" }
      expect(response).to redirect_to "http://test.host/images/messages/avatar-50.png"
    end

    it "takes an invalid id with a hyphen and return silhouette" do
      @account = Account.default
      @account.enable_service(:avatars)
      @account.save!
      expect(@account.service_enabled?(:avatars)).to be_truthy
      get "avatar_image", params: { user_id: "a-1" }
      expect(response).to redirect_to "http://test.host/images/messages/avatar-50.png"
    end
  end

  describe "GET 'admin_merge'" do
    it "sets the env" do
      allow_any_instance_of(Account).to receive(:grants_any_right?).and_return(true)
      account_admin_user
      @admin.associated_accounts.create!({ name: "A account" })
      @admin.associated_accounts.create!({ name: "B account" })
      user_session(@admin)
      user = user_with_pseudonym
      get "admin_merge", params: { user_id: user.id }
      expect(assigns[:js_env][:ADMIN_MERGE_ACCOUNT_OPTIONS]).to match_array(@admin.associated_accounts.map { |a| { id: a.id, name: a.name } })
    end
  end

  describe "GET 'user_for_merge'" do
    it "return user with enrollments, pseudonyms and CCs display values" do
      account_admin_user
      user_session(@admin)
      user = user_with_pseudonym
      user.pseudonym.update_attribute(:sis_user_id, "sis_user_id")
      user.pseudonym.update_attribute(:integration_id, "integration_id")
      user.pseudonym.update_attribute(:unique_id, "login_id")
      course_with_student(active_all: true, user:)
      user.communication_channels.create(path: "user_cc@instructure.com").confirm!

      get "user_for_merge", params: { user_id: user.id }

      parsed_response = response.parsed_body
      expect(parsed_response["name"]).to eq user.name
      expect(parsed_response["short_name"]).to eq user.short_name
      expect(parsed_response["sis_user_id"]).to eq user.pseudonym.sis_user_id
      expect(parsed_response["login_id"]).to eq user.pseudonym.unique_id
      expect(parsed_response["integration_id"]).to eq user.pseudonym.integration_id
      expect(parsed_response["enrollments"]).to match_array(user.enrollments.current.map { |e| "#{e.course.name} (#{e.readable_type})" })
      expect(parsed_response["pseudonyms"]).to match_array(user.pseudonyms.active.map { |p| "#{p.unique_id} (#{p.account.name})" })
      expect(parsed_response["communication_channels"]).to match_array(user.communication_channels.unretired.email.map(&:path).uniq)
    end
  end

  describe "GET 'admin_split'" do
    before :once do
      account_admin_user
    end

    it "sets the env" do
      user1 = user_with_pseudonym
      user2 = user_with_pseudonym
      UserMerge.from(user2).into user1
      user_session(@admin)
      get "admin_split", params: { user_id: user1.id }
      expect(assigns[:js_env][:ADMIN_SPLIT_URL]).to include "/api/v1/users/#{user1.id}/split"
      expect(assigns[:js_env][:ADMIN_SPLIT_USER][:id]).to eq user1.id
      expect(assigns[:js_env][:ADMIN_SPLIT_USERS].pluck(:id)).to eq([user2.id])
    end
  end

  describe "GET 'show'" do
    context "sharding" do
      specs_require_sharding

      it "includes enrollments from all shards for the actual user" do
        course_with_teacher(active_all: 1)
        @shard1.activate do
          account = Account.create!
          course = account.courses.create!
          @e2 = course.enroll_teacher(@teacher)
        end
        account_admin_user(user: @teacher)
        user_session(@teacher)

        get "show", params: { id: @teacher.id }
        expect(response).to be_successful
        expect(assigns[:enrollments].sort_by(&:id)).to eq [@enrollment, @e2]
      end
    end

    context "rendering page views" do
      before do
        allow(controller).to receive(:page_view_path).and_return("users/page_views/page_views")
        allow(PageView).to receive(:page_views_enabled?).and_return(true)
        course_with_teacher(active_all: 1)
      end

      context "when view_statistics right is granted" do
        before do
          account_admin_user_with_role_changes(
            role_changes: { view_statistics: true }
          )
          user_session(@user)
        end

        it "is viewable" do
          get "show", params: { id: @teacher.id }
          expect(assigns[:show_page_views]).to be true
        end
      end

      context "when view_statistics right is not granted" do
        before do
          account_admin_user_with_role_changes(
            role_changes: { view_statistics: false }
          )
          user_session(@user)
        end

        it "is not viewable" do
          get "show", params: { id: @teacher.id }
          expect(assigns[:show_page_views]).to be false
        end
      end
    end

    it "does not let admins see enrollments from other accounts" do
      @enrollment1 = course_with_teacher(active_all: 1)
      @enrollment2 = course_with_teacher(active_all: 1, user: @user)

      other_root_account = Account.create!(name: "other")
      @enrollment3 = course_with_teacher(active_all: 1, user: @user, account: other_root_account)

      account_admin_user
      user_session(@admin)

      get "show", params: { id: @teacher.id }
      expect(response).to be_successful
      expect(assigns[:enrollments].sort_by(&:id)).to eq [@enrollment1, @enrollment2]
    end

    it "401s on a deleted user" do
      course_with_teacher(active_all: 1)

      account_admin_user
      user_session(@admin)
      @teacher.destroy

      get "show", params: { id: @teacher.id }
      expect(response).to have_http_status :unauthorized
      expect(response).not_to render_template("users/show")
    end

    it "404s, but still shows, on a deleted user for site admins" do
      course_with_teacher(active_all: 1, user: user_with_pseudonym)

      account_admin_user(account: Account.site_admin)
      user_session(@admin)
      @teacher.destroy

      get "show", params: { id: @teacher.id }
      expect(response).to have_http_status :not_found
      expect(response).to render_template("users/show")
    end

    it "404s, but still shows, on a deleted user for admins" do
      course_with_teacher(active_all: 1, user: user_with_pseudonym)

      account_admin_user
      user_session(@admin)
      @teacher.destroy

      get "show", params: { id: @teacher.id }
      expect(response).to have_http_status :not_found
      expect(response).to render_template("users/show")
    end

    it "404s, but still shows, on a deleted user in circular merge for admins" do
      @user1 = user_with_pseudonym(active_all: true, account: @account)
      @user2 = user_factory(active_all: true, account: @account)

      UserMerge.from(@user1).into(@user2)
      UserMerge.from(@user2).into(@user1)

      account_admin_user
      user_session(@admin)

      get "show", params: { id: @user1.id }
      expect(response).to have_http_status :not_found
      expect(response).to render_template("users/show")
    end

    it "responds to JSON request" do
      account = Account.create!
      course_with_student(active_all: true, account:)
      account_admin_user(account:)
      user_with_pseudonym(user: @admin, account:)
      user_session(@admin)
      get "show", params: { id: @student.id }, format: "json"
      expect(response).to be_successful
      user = json_parse
      expect(user["name"]).to eq @student.name
    end

    it "redirects to login when not logged in, even if the user doesn't exist" do
      get "show", params: { id: 50 }
      expect(response).to redirect_to("/login")
    end

    it "401s if the user doesn't exist when you are logged in" do
      defunct_user = User.create!.destroy_permanently!
      user_factory(active_all: true)
      user_session(@user)
      get "show", params: { id: defunct_user.id }
      expect(response).to have_http_status :unauthorized
    end

    it "401s if the user exists but you don't have permission" do
      user2 = user_factory(active_all: true)
      user_factory(active_all: true)
      user_session(@user)
      get "show", params: { id: user2.id }
      expect(response).to have_http_status :unauthorized
    end

    it "renders for an admin" do
      account_admin_user(active_all: true)
      user_session(@user)
      get "show", params: { id: @user.id }
      expect(response).to have_http_status :ok
    end

    it "does not show a deleted user from the account context if they have a deleted pseudonym for that account" do
      course_with_teacher(active_all: 1, user: user_with_pseudonym)
      account_admin_user(active_all: true)
      user_session(@admin)
      @teacher.remove_from_root_account(Account.default)

      get "show", params: { account_id: Account.default.id, id: @teacher.id }
      expect(response).to have_http_status :unauthorized
    end

    it "shows a deleted user from the account context if they have a deleted pseudonym for that account and the include_deleted_users flag is set" do
      course_with_teacher(active_all: 1, user: user_with_pseudonym)
      account_admin_user(active_all: true)
      user_session(@admin)
      @teacher.remove_from_root_account(Account.default)

      get "show", params: { account_id: Account.default.id, id: @teacher.id, include_deleted_users: true }
      expect(response).to have_http_status :ok
    end

    context "cross-shard deleted users" do
      specs_require_sharding

      before do
        @shard1.activate do
          course_with_teacher(active_all: 1, user: user_with_pseudonym)
        end
        Account.default.pseudonyms.create!(user: @teacher, unique_id: "teacher-shard1")
        user_with_pseudonym
        account_admin_user(user: @user, active_all: true)
        user_session(@admin)
        @teacher.remove_from_root_account(Account.default)
      end

      it "does not show a deleted user from the account context if they have a deleted pseudonym for that account" do
        get "show", params: { account_id: Account.default.id, id: @teacher.id }

        expect(response).to have_http_status :unauthorized
      end

      it "shows a deleted user from the account context if they have a deleted pseudonym for that account and the include_deleted_users flag is set" do
        get "show", params: { account_id: Account.default.id, id: @teacher.id, include_deleted_users: true }

        expect(response).to have_http_status :ok
      end

      it "does not give login ID for another account in json format" do
        get "show", params: { account_id: Account.default.id, id: @teacher.id, include_deleted_users: true, format: :json }

        expect(response).to have_http_status :ok
        expect(response.parsed_body["login_id"]).to be_nil
      end
    end

    it "does not show a deleted user from an account the user doesn't have access to" do
      course_with_teacher(active_all: 1, user: user_with_pseudonym)
      account_admin_user(active_all: true, account: account_model)
      user_session(@admin)
      @teacher.remove_from_root_account(@course.root_account)

      get "show", params: { account_id: @course.root_account.id, id: @teacher.id }
      expect(response).to have_http_status :unauthorized
    end
  end

  describe "PUT 'update'" do
    it "does not leak information about arbitrary users" do
      other_user = User.create! name: "secret"
      user_with_pseudonym
      user_session(@user)
      put "update", params: { id: other_user.id }, format: "json"
      expect(response.body).not_to include "secret"
      expect(response).to have_http_status :forbidden
    end

    it "overwrites stuck sis fields" do
      user_with_pseudonym
      user_session(@user)
      put "update", params: { id: @user.id, "user[sortable_name]": "overwritten@example.com" }, format: "json"
      expect(response.body).to include "overwritten@example.com"
      expect(response).to have_http_status :ok
    end

    it "doesn't overwrite stuck sis fields" do
      user_with_pseudonym
      user_session(@user)
      put "update", params: { id: @user.id, "user[sortable_name]": "overwritten@example.com", override_sis_stickiness: false }, format: "json"
      expect(response.body).not_to include "overwritten@example.com"
      expect(response).to have_http_status :ok
    end

    it "does update timezone for user without admin privileges" do
      user_with_pseudonym
      user_session(@user)
      put "update", params: { id: @user.id, "user[time_zone]": "Arizona" }, format: "json"
      expect(response.body).to include "Arizona"
      expect(response).to have_http_status :ok
    end
  end

  describe "POST 'masquerade'" do
    specs_require_sharding

    it "associates the user with target user's shard" do
      allow(PageView).to receive(:page_view_method).and_return(:db)
      user_with_pseudonym
      admin = @user
      Account.site_admin.account_users.create!(user: admin)
      user_session(admin)
      @shard1.activate do
        account = Account.create!
        user2 = user_with_pseudonym(account:)
        allow(LoadAccount).to receive(:default_domain_root_account).and_return(account)
        post "masquerade", params: { user_id: user2.id }
        expect(response).to be_redirect

        expect(admin.associated_shards(:shadow)).to include(@shard1)
      end
    end

    it "does not associate the user with target user's shard if masquerading failed" do
      allow(PageView).to receive(:page_view_method).and_return(:db)
      user_with_pseudonym
      admin = @user
      user_session(admin)
      @shard1.activate do
        account = Account.create!
        user2 = user_with_pseudonym(account:)
        allow(LoadAccount).to receive(:default_domain_root_account).and_return(account)
        post "masquerade", params: { user_id: user2.id }
        expect(response).not_to be_redirect

        expect(admin.associated_shards(:shadow)).not_to include(@shard1)
      end
    end

    it "does not associate the user with target user's shard for non-db page views" do
      user_with_pseudonym
      admin = @user
      Account.site_admin.account_users.create!(user: admin)
      user_session(admin)
      @shard1.activate do
        account = Account.create!
        user2 = user_with_pseudonym(account:)
        allow(LoadAccount).to receive(:default_domain_root_account).and_return(account)
        post "masquerade", params: { user_id: user2.id }
        expect(response).to be_redirect

        expect(admin.associated_shards(:shadow)).not_to include(@shard1)
      end
    end
  end

  describe "GET masquerade" do
    let(:user2) do
      user2 = user_with_pseudonym(name: "user2", short_name: "u2")
      user2.pseudonym.sis_user_id = "user2_sisid1"
      user2.pseudonym.integration_id = "user2_intid1"
      user2.pseudonym.unique_id = "user2_login1@foo.com"
      user2.pseudonym.save!
      user2
    end

    before do
      user_session(site_admin_user)
    end

    it "sets the js_env properly with act as user data" do
      get "masquerade", params: { user_id: user2.id }
      expect(response).to have_http_status(:success)
      act_as_user_data = controller.js_env[:act_as_user_data][:user]
      expect(act_as_user_data).to include({
                                            name: user2.name,
                                            short_name: user2.short_name,
                                            id: user2.id,
                                            avatar_image_url: user2.avatar_image_url,
                                            sortable_name: user2.sortable_name,
                                            email: user2.email,
                                            pseudonyms: [
                                              { login_id: user2.pseudonym.unique_id,
                                                sis_id: user2.pseudonym.sis_user_id,
                                                integration_id: user2.pseudonym.integration_id }
                                            ]
                                          })
    end
  end

  describe "teacher_activity" do
    it "finds submission comment interaction" do
      course_with_student_submissions
      sub = @course.assignments.first.submissions
                   .where(user_id: @student).first
      sub.add_comment(comment: "hi", author: @teacher)

      get "teacher_activity", params: { user_id: @teacher.id, course_id: @course.id }

      expect(assigns[:courses][@course][0][:last_interaction]).not_to be_nil
    end

    it "finds ungraded submissions but not if the assignment is deleted" do
      course_with_teacher_logged_in(active_all: true)
      student_in_course(active_all: true)

      a1 = @course.assignments.create!(title: "a1", submission_types: "online_text_entry")
      s1 = a1.submit_homework(@student, body: "blah1")
      a2 = @course.assignments.create!(title: "a2", submission_types: "online_text_entry")
      a2.submit_homework(@student, body: "blah2")
      a2.destroy!

      get "teacher_activity", params: { user_id: @teacher.id, course_id: @course.id }

      expect(assigns[:courses][@course][0][:ungraded]).to eq [s1]
    end
  end

  describe "#toggle_hide_dashcard_color_overlays" do
    it "updates user preference based on value provided" do
      course_factory
      user_factory(active_all: true)
      user_session(@user)

      expect(@user.preferences[:hide_dashcard_color_overlays]).to be_falsy

      post :toggle_hide_dashcard_color_overlays

      expect(@user.reload.preferences[:hide_dashcard_color_overlays]).to be_truthy
      expect(response).to be_successful
      expect(response.parsed_body).to be_empty
    end
  end

  describe "#dashboard_view" do
    before do
      course_factory
      user_factory(active_all: true)
      user_session(@user)
    end

    it "sets the proper user preference on PUT requests" do
      put :dashboard_view, params: { dashboard_view: "cards" }
      expect(@user.dashboard_view).to eql("cards")
    end

    it "does not allow arbitrary values to be set" do
      put :dashboard_view, params: { dashboard_view: "a non-whitelisted value" }
      assert_status(400)
    end
  end

  describe "#invite_users" do
    it "does not work without ability to manage students or admins on course" do
      Account.default.tap do |a|
        a.settings[:open_registration] = true
        a.save!
      end
      course_with_student_logged_in(active_all: true)

      post "invite_users", params: { course_id: @course.id }

      assert_unauthorized
    end

    it "does not work without open registration or manage_user_logins rights" do
      course_with_teacher_logged_in(active_all: true)

      post "invite_users", params: { course_id: @course.id }

      assert_unauthorized
    end

    it "works with an admin with manage_login_rights" do
      course_factory
      account_admin_user(active_all: true)
      user_session(@user)

      post "invite_users", params: { course_id: @course.id }
      expect(response).to be_successful # yes, even though we didn't do anything
    end

    it "works with a teacher with open_registration" do
      allow_any_instantiation_of(Account.default).to receive(:open_registration?).and_return(true)
      course_with_teacher_logged_in(active_all: true)

      post "invite_users", params: { course_id: @course.id }
      expect(response).to be_successful
    end

    it "invites a bunch of users" do
      allow_any_instantiation_of(Account.default).to receive(:open_registration?).and_return(true)
      course_with_teacher_logged_in(active_all: true)

      user_list = [{ "email" => "example1@example.com" }, { "email" => "example2@example.com", "name" => "Hurp Durp" }]

      post "invite_users", params: { course_id: @course.id, users: user_list }
      expect(response).to be_successful
      json = response.parsed_body
      expect(json["invited_users"].count).to eq 2

      new_user1 = User.where(name: "example1@example.com").first
      new_user2 = User.where(name: "Hurp Durp").first
      expect([new_user1, new_user2].map(&:root_account_ids)).to match_array([[@course.root_account_id], [@course.root_account_id]])
      expect(json["invited_users"].pluck("id")).to match_array([new_user1.id, new_user2.id])
      expect(json["invited_users"].pluck("user_token")).to match_array([new_user1.token, new_user2.token])
    end

    it "checks for pre-existing users" do
      existing_user = user_with_pseudonym(active_all: true, username: "example1@example.com")

      allow_any_instantiation_of(Account.default).to receive(:open_registration?).and_return(true)
      course_with_teacher_logged_in(active_all: true)

      user_list = [{ "email" => "example1@example.com" }]

      post "invite_users", params: { course_id: @course.id, users: user_list }
      expect(response).to be_successful

      json = response.parsed_body
      expect(json["invited_users"]).to be_empty
      expect(json["errored_users"].count).to eq 1
      expect(json["errored_users"].first["existing_users"].first["user_id"]).to eq existing_user.id
      expect(json["errored_users"].first["existing_users"].first["user_token"]).to eq existing_user.token
    end

    it "checks for pre-existing users with unconfirmed communication channels" do
      user = user_with_pseudonym(active_all: true, username: "example1@example.com")
      user.communication_channels.first.update!(workflow_state: "unconfirmed")
      unconfirmed_email_message =
        "The email address provided conflicts with an existing user's email that is awaiting verification."

      allow_any_instantiation_of(Account.default).to receive(:open_registration?).and_return(true)
      course_with_teacher_logged_in(active_all: true)

      user_list = [{ "email" => "example1@example.com" }]

      post "invite_users", params: { course_id: @course.id, users: user_list }
      expect(response).to be_successful

      json = response.parsed_body
      expect(json["invited_users"]).to be_empty
      expect(json["errored_users"].count).to eq 1
      expect(json["errored_users"].first["errors"].first["message"]).to include(unconfirmed_email_message)
    end
  end

  describe "#user_dashboard" do
    context "data preloading" do
      before do
        course_with_student_logged_in(active_all: true)
        @course1 = @course
        @course2 = course_with_student(active_all: true, user: @user).course
        @current_user = @user
      end

      it "loads favorites" do
        @user.favorites.where(context_type: "Course", context_id: @course1).first_or_create!
        get "user_dashboard"
        course_data = assigns[:js_env][:STUDENT_PLANNER_COURSES]
        expect(course_data.detect { |h| h[:id] == @course1.id }[:isFavorited]).to be true
        expect(course_data.detect { |h| h[:id] == @course2.id }[:isFavorited]).to be false
      end

      it "loads nicknames" do
        @user.set_preference(:course_nicknames, @course1.id, "some nickname or whatever")
        expect_any_instance_of(User).not_to receive(:course_nickname)
        get "user_dashboard"
        course_data = assigns[:js_env][:STUDENT_PLANNER_COURSES]
        expect(course_data.detect { |h| h[:id] == @course1.id }[:shortName]).to eq "some nickname or whatever"
        expect(course_data.detect { |h| h[:id] == @course2.id }[:shortName]).to eq @course2.name
      end

      context "sharding" do
        specs_require_sharding

        it "loads nicknames for a cross-shard user" do
          @shard1.activate do
            xs_user = user_factory(active_all: true)
            @course1.enroll_student(xs_user, enrollment_state: "active")
            xs_user.set_preference(:course_nicknames, @course1.id, "worst class")
            user_session(xs_user)
          end
          get "user_dashboard"
          course_data = assigns[:js_env][:STUDENT_PLANNER_COURSES]
          expect(course_data.detect { |h| h[:id] == @course1.id }[:shortName]).to eq "worst class"
        end
      end
    end

    context "with canvas for elementary account setting" do
      before(:once) do
        @account = Account.default
      end

      before do
        course_with_student_logged_in(active_all: true)
      end

      context "disabled" do
        before(:once) do
          toggle_k5_setting(@account, enable: false)
        end

        it "only returns classic dashboard bundles" do
          get "user_dashboard"
          expect(assigns[:js_bundles].flatten).to include :dashboard
          expect(assigns[:js_bundles].flatten).not_to include :k5_dashboard
          expect(assigns[:css_bundles].flatten).to include :dashboard
          expect(assigns[:css_bundles].flatten).not_to include :k5_common
          expect(assigns[:css_bundles].flatten).not_to include :k5_dashboard
          expect(assigns[:css_bundles].flatten).not_to include :k5_font
          expect(assigns[:js_env][:K5_USER]).to be_falsy
        end
      end

      context "enabled" do
        before(:once) do
          toggle_k5_setting(@account)
        end

        it "returns K-5 dashboard bundles" do
          @current_user = @user
          get "user_dashboard"
          expect(assigns[:js_bundles].flatten).to include :k5_dashboard
          expect(assigns[:js_bundles].flatten).not_to include :dashboard
          expect(assigns[:css_bundles].flatten).to include :k5_common
          expect(assigns[:css_bundles].flatten).to include :k5_dashboard
          expect(assigns[:css_bundles].flatten).to include :k5_font
          expect(assigns[:css_bundles].flatten).not_to include :dashboard
          expect(assigns[:js_env][:K5_USER]).to be_truthy
        end

        it "does not include k5_font css bundle if use_classic_font? is true" do
          allow(controller).to receive(:use_classic_font?).and_return(true)
          @current_user = @user
          get "user_dashboard"
          expect(assigns[:css_bundles].flatten).to include :k5_dashboard
          expect(assigns[:css_bundles].flatten).not_to include :k5_font
        end

        context "when the user prefers the dyslexia friendly font" do
          before do
            course_with_student_logged_in
            toggle_k5_setting(@course.account)
            @student.enable_feature!(:use_dyslexic_font)
          end

          it "does not include k5_font css bundle" do
            get "user_dashboard"
            expect(assigns[:css_bundles].flatten).to include :k5_dashboard
            expect(assigns[:css_bundles].flatten).not_to include :k5_font
          end
        end

        context "ENV.INITIAL_NUM_K5_CARDS" do
          before :once do
            course_with_student
          end

          before do
            user_session @student
          end

          it "is set to cached count" do
            enable_cache do
              Rails.cache.write(["last_known_k5_cards_count", @student.global_id].cache_key, 3)
              get "user_dashboard"
              expect(assigns[:js_env][:INITIAL_NUM_K5_CARDS]).to eq 3
              Rails.cache.delete(["last_known_k5_cards_count", @student.global_id].cache_key)
            end
          end

          it "is set to 5 if not cached" do
            enable_cache do
              get "user_dashboard"
              expect(assigns[:js_env][:INITIAL_NUM_K5_CARDS]).to eq 5
            end
          end
        end

      end
    end

    context "ENV.CREATE_COURSES_PERMISSIONS" do
      before do
        Account.default.enable_feature!(:create_course_subaccount_picker)
        Account.default.settings[:teachers_can_create_courses] = true
        Account.default.settings[:students_can_create_courses] = true
        Account.default.save!
      end

      it "sets correct for a teacher with enrollments" do
        course_with_teacher_logged_in(active_all: true)

        get "user_dashboard"
        expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:PERMISSION]).to be(:teacher)
        expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:RESTRICT_TO_MCC_ACCOUNT]).to be_falsey
        expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:VIEWABLE_ACCOUNT_IDS]).to be_nil
      end

      it "sets correctly for a user with no enrollments" do
        user_session(user_factory(active_all: true))

        get "user_dashboard"
        expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:PERMISSION]).to be_nil
        expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:RESTRICT_TO_MCC_ACCOUNT]).to be_truthy
        expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:VIEWABLE_ACCOUNT_IDS]).to be_nil
      end

      it "sets correctly for a student with enrollments in a sub-account" do
        @subaccount = Account.default.sub_accounts.create!(name: "SA")
        course_with_student_logged_in(active_all: true, account: @subaccount)

        get "user_dashboard"
        expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:PERMISSION]).to be(:student)
        expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:RESTRICT_TO_MCC_ACCOUNT]).to be_falsey
        expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:VIEWABLE_ACCOUNT_IDS]).to be_nil
      end

      it "sets correctly for an admin user" do
        admin_user = account_admin_user(active_all: true)
        user_session(admin_user)

        get "user_dashboard"
        expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:PERMISSION]).to be(:admin)
        expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:RESTRICT_TO_MCC_ACCOUNT]).to be_falsey
        expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:VIEWABLE_ACCOUNT_IDS]).to include(Account.default.id.to_s)
      end
    end
  end

  describe "#dashboard_stream_items" do
    before :once do
      @course1 = course_factory(active_all: true)
      @user1 = user_factory(active_all: true)
    end

    before do
      user_session(@user1)
    end

    it "does not pass contexts to cached_recent_stream_items for students" do
      @course1.enroll_student(@user1)
      expect(@user1).to receive(:cached_recent_stream_items).with(no_args)

      get "dashboard_stream_items"
      expect(assigns[:user].id).to be(@user1.id)
    end
  end

  describe "#dashboard_sidebar" do
    before :once do
      @course1 = course_factory(active_all: true)
      @user1 = user_factory(active_all: true)
    end

    before do
      user_session(@user1)
      allow(controller).to receive(:prepare_current_user_dashboard_items)
    end

    it "sets appropriate variables for students" do
      @course1.enroll_student(@user1)

      get "dashboard_sidebar"
      expect(assigns[:user].id).to be(@user1.id)
      expect(assigns[:show_recent_feedback]).to be(true)
      expect(controller).not_to have_received(:prepare_current_user_dashboard_items)
    end

    it "sets appropriate variables for teachers" do
      @course1.enroll_teacher(@user1)

      get "dashboard_sidebar"
      expect(assigns[:user].id).to be(@user1.id)
      expect(assigns[:show_recent_feedback]).to be(false)
      expect(controller).to have_received(:prepare_current_user_dashboard_items)
    end

    it "sets appropriate variables for users with teacher and student enrollments" do
      @course1.enroll_teacher(@user1)
      @course1.enroll_student(@user1)

      get "dashboard_sidebar"
      expect(assigns[:user].id).to be(@user1.id)
      expect(assigns[:show_recent_feedback]).to be(true)
      expect(controller).to have_received(:prepare_current_user_dashboard_items)
    end
  end

  describe "DELETE 'users'" do
    let(:user) { user_with_pseudonym(active_all: true)  }
    let(:admin) { account_admin_user(active_all: true)  }
    let(:siteadmin) { site_admin_user(active_all: true) }

    it "rejects unauthenticated users" do
      delete "destroy", params: { id: user.id }, format: :json
      expect(response).to have_http_status :unauthorized
    end

    it "rejects non siteadmin users" do
      user_session(admin)

      delete "destroy", params: { id: user.id }, format: :json
      expect(response).to have_http_status :forbidden
    end

    it "allows siteadmin users" do
      user_session(siteadmin)

      delete "destroy", params: { id: user.id }, format: :json
      expect(response).to have_http_status :ok

      expect(user.reload.workflow_state).to eq "deleted"
    end
  end

  describe "DELETE 'sessions'" do
    let(:user) { user_with_pseudonym(active_all: true)  }
    let(:user2) { user_with_pseudonym(active_all: true) }
    let(:admin) { account_admin_user(active_all: true)  }

    before do
      user.access_tokens.create!(purpose: "active service token")
    end

    it "rejects unauthenticated users" do
      delete "terminate_sessions", params: { id: user.id }, format: :json
      expect(response).to have_http_status :unauthorized
    end

    it "rejects one person from terminating someone else" do
      user_session(user2)

      delete "terminate_sessions", params: { id: user.id }, format: :json
      expect(response).to have_http_status :forbidden
    end

    it "allows admin to terminate sessions" do
      user_session(admin)

      delete "terminate_sessions", params: { id: user.id }, format: :json
      expect(response).to have_http_status :ok

      expect(user.reload.last_logged_out).not_to be_nil
      expect(user.access_tokens.take.permanent_expires_at).to be <= Time.zone.now
    end
  end

  describe "PUT 'settings'" do
    before :once do
      user_factory(active_all: true)
    end

    before do
      user_session(@user)
    end

    it "does not allow another user to update their preferences" do
      @user1 = @user
      @user2 = user_factory(active_all: true)
      put "settings", params: { id: @user2.id, collapse_course_nav: true }, format: "json"
      assert_forbidden
    end

    it "updates collapse_course_nav preference to true" do
      put "settings", params: { id: @user.id, collapse_course_nav: true }, format: "json"
      @user.reload
      expect(@user.collapse_course_nav?).to be_truthy
    end

    it "updates collapse_course_nav preference to false" do
      @user.preferences[:collapse_course_nav] = true
      @user.save!
      put "settings", params: { id: @user.id, collapse_course_nav: false }, format: "json"
      @user.reload
      expect(@user.collapse_course_nav?).to be_falsey
    end

    it "does not update preferences not included in the params" do
      @user.preferences[:collapse_global_nav] = true
      @user.preferences[:collapse_course_nav] = true
      @user.preferences[:elementary_dashboard_disabled] = true
      @user.save!
      put "settings", params: { id: @user.id, collapse_course_nav: false }, format: "json"
      @user.reload
      expect(@user.preferences[:collapse_global_nav]).to be_truthy
      expect(@user.preferences[:collapse_course_nav]).to be_falsey
      expect(@user.preferences[:elementary_dashboard_disabled]).to be_truthy
    end
  end

  describe "#show_k5_dashboard" do
    before :once do
      user_factory
    end

    it "returns unauthorized if unauthenticated" do
      get "show_k5_dashboard", format: "json"
      assert_unauthorized
    end

    it "returns value of k5_user?" do
      user_session(@user)
      allow(controller).to receive(:k5_user?).and_return(true)
      get "show_k5_dashboard", format: "json"
      expect(json_parse["show_k5_dashboard"]).to be_truthy
    end

    it "returns value of use_classic_font?" do
      user_session(@user)
      allow(controller).to receive(:use_classic_font?).and_return(false)
      get "show_k5_dashboard", format: "json"
      expect(json_parse["use_classic_font"]).to be_falsey
    end
  end

  describe "#clear_cache" do
    it "does not allow non-site-admins" do
      user = user_with_pseudonym(active_all: true)
      user_session(user)
      post :clear_cache, params: { id: user.id }
      expect(response).to be_unauthorized
    end

    it "allows site-admins" do
      user = user_with_pseudonym(active_all: true)
      Account.site_admin.account_users.create!(user:)
      user_session(user)
      target_user = user_with_pseudonym(active_all: true)
      post :clear_cache, params: { id: target_user.id }
      expect(response).to be_successful
      expect(json_parse["status"]).to eq("ok")
    end
  end

  describe "#destroy" do
    it "does not allow non-site-admins" do
      user = user_with_pseudonym(active_all: true)
      user_session(user)
      delete :destroy, params: { id: user.id }
      expect(response).to be_unauthorized
    end

    it "allows site-admins" do
      user = user_with_pseudonym(active_all: true)
      Account.site_admin.account_users.create!(user:)
      user_session(user)
      target_user = user_with_pseudonym(active_all: true)
      delete :destroy, params: { id: target_user.id }
      expect(response).to be_successful
      expect(json_parse["deleted"]).to be true
      expect(json_parse["status"]).to eq("ok")
    end
  end
end
