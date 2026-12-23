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

describe Course do
  include K5Common

  context "with basic course" do
    before :once do
      Account.default
      Account.default.default_enrollment_term
    end

    before do
      @course = Account.default.courses.build
      @course.workflow_state = "claimed"
      @course.root_account = Account.default
      @course.enrollment_term = Account.default.default_enrollment_term
    end

    describe "accessibility_course_statistic association" do
      it "has one accessibility course statistic" do
        @course.save!
        stat = AccessibilityCourseStatistic.create!(
          course: @course,
          active_issue_count: 5
        )
        expect(@course.accessibility_course_statistic).to eq(stat)
      end
    end

    it "re-runs SubmissionLifecycleManager if enrollment term changes" do
      @course.save!
      @course.enrollment_term = EnrollmentTerm.create!(root_account: Account.default, workflow_state: :active)
      expect(SubmissionLifecycleManager).to receive(:recompute_course).with(@course)
      @course.save!
    end

    it "recalculates grades if enrollment term changes" do
      @course.save!
      teacher = User.create!
      @course.enroll_teacher(teacher, enrollment_state: "active")
      student = User.create!
      student_enrollment = @course.enroll_student(student, enrollment_state: "active")
      now = Time.zone.now
      first_period_assignment = @course.assignments.create!(
        due_at: 1.day.from_now(now),
        points_possible: 10,
        submission_types: "online_text_entry"
      )
      first_period_assignment.grade_student(student, grade: 10, grader: teacher)
      second_period_assignment = @course.assignments.create!(
        due_at: 25.days.from_now(now),
        points_possible: 10,
        submission_types: "online_text_entry"
      )
      second_period_assignment.grade_student(student, grade: 8, grader: teacher)
      new_term = EnrollmentTerm.create!(root_account: @course.root_account, workflow_state: "active")
      grading_period_set = @course.root_account.grading_period_groups.create!(weighted: true)
      grading_period_set.enrollment_terms << new_term
      grading_period_set.grading_periods.create!(
        title: "A Grading Period",
        start_date: 10.days.ago(now),
        end_date: 10.days.from_now(now),
        weight: 60
      )
      grading_period_set.grading_periods.create!(
        title: "Another Grading Period",
        start_date: 20.days.from_now(now),
        end_date: 30.days.from_now(now),
        weight: 40
      )
      score = student_enrollment.scores.find_by(course_score: true)
      expect { @course.update!(enrollment_term: new_term) }.to change {
        score.reload.current_score
      }.from(90).to(92)
    end

    it "does not re-run SubmissionLifecycleManager if enrollment term does not change" do
      @course.save!
      expect(SubmissionLifecycleManager).not_to receive(:recompute_course)
      @course.save!
    end

    it "identifies a course as active correctly" do
      @course.enrollment_term = EnrollmentTerm.create!(root_account: Account.default, workflow_state: :active)
      expect(@course.inactive?).to be false
    end

    it "identifies a destroyed course as not active" do
      @course.enrollment_term = EnrollmentTerm.create!(root_account: Account.default, workflow_state: :active)
      @course.destroy!
      expect(@course.inactive?).to be true
    end

    it "identifies concluded course as not active" do
      @course.complete!
      expect(@course.inactive?).to be true
    end

    describe "#assigned_assignment_ids_by_user" do
      before do
        @course.save!
        @student = User.create!
        @course.enroll_student(@student, enrollment_state: "active")
        @another_student = User.create!
        @course.enroll_student(@another_student, enrollment_state: "active")
        @assignment = @course.assignments.create!(title: "assigned to everyone")
        @override_assignment = @course.assignments.create!(title: "assigned to one student", only_visible_to_overrides: true)
        create_adhoc_override_for_assignment(@override_assignment, @another_student)
      end

      it "returns a hash with student IDs for keys and a set of assigned assignment IDs for values" do
        expect(@course.assigned_assignment_ids_by_user).to include(
          @student.id => Set[@assignment.id],
          @another_student.id => Set[@assignment.id, @override_assignment.id]
        )
      end

      it "excludes soft-deleted assignments" do
        @assignment.destroy

        aggregate_failures do
          expect(@course.assigned_assignment_ids_by_user).to include(
            @another_student.id => Set[@override_assignment.id]
          )
          expect(@course.assigned_assignment_ids_by_user).not_to include(
            @student.id
          )
        end
      end
    end

    describe "#grading_standard_or_default" do
      it "returns the grading scheme being used by the course, if one exists" do
        @course.save!
        standard = grading_standard_for(@course)
        @course.update!(grading_standard: standard)
        expect(@course.grading_standard_or_default).to be standard
      end

      it "returns the Canvas default grading scheme if the course is not using a grading scheme" do
        expect(@course.grading_standard_or_default.data).to eq GradingStandard.default_grading_standard
      end
    end

    describe "#membership_for_user" do
      it "returns active enrollments" do
        course = Course.create!(name: "the best")
        user = User.create!(name: "the best")
        course.enroll_teacher(user, enrollment_state: :completed)
        course.enroll_student(user, enrollment_state: :active)
        expect(course.membership_for_user(user).active?).to be true
      end
    end

    describe "#allow_final_grade_override?" do
      before :once do
        @course = Account.default.courses.create!
      end

      before do
        @course.enable_feature!(:final_grades_override)
        @course.allow_final_grade_override = true
      end

      it "returns true when the feature is enabled and the setting is allowed" do
        expect(@course.allow_final_grade_override?).to be true
      end

      it "returns false when the feature is enabled and the setting is not allowed" do
        @course.allow_final_grade_override = false
        expect(@course.allow_final_grade_override?).to be false
      end

      it "returns false when the feature is disabled" do
        @course.disable_feature!(:final_grades_override)
        expect(@course.allow_final_grade_override?).to be false
      end
    end

    describe "#hide_sections_on_course_users_page?" do
      before :once do
        course_with_student
      end

      context "Setting is set to On" do
        before do
          @course.update!(hide_sections_on_course_users_page: true)
        end

        it "returns true when there is more than one section" do
          @course.course_sections.create!
          expect(@course.sections_hidden_on_roster_page?(current_user: @user)).to be true
        end

        it "returns false when there is only one section" do
          expect(@course.sections_hidden_on_roster_page?(current_user: @user)).to be false
        end

        it "returns false when the user has at least one non-student enrollment" do
          teacher = User.create!
          @course.enroll_teacher(teacher, enrollment_state: :active)
          @course.enroll_student(teacher, enrollment_state: :active)
          expect(@course.sections_hidden_on_roster_page?(current_user: teacher)).to be false
        end

        it "returns false when the user has no enrollments (like an admin)" do
          admin = account_admin_user
          expect(@course.sections_hidden_on_roster_page?(current_user: admin)).to be false
        end
      end

      context "Setting is set to Off" do
        before do
          @course.update!(hide_sections_on_course_users_page: false)
        end

        it "returns false" do
          expect(@course.sections_hidden_on_roster_page?(current_user: @user)).to be false
        end
      end
    end

    describe "#filter_speed_grader_by_student_group?" do
      before :once do
        @course = Account.default.courses.create!
        @course.root_account.enable_feature!(:filter_speed_grader_by_student_group)
        @course.filter_speed_grader_by_student_group = true
      end

      it "returns true when the setting is on" do
        expect(@course).to be_filter_speed_grader_by_student_group
      end

      it "returns false when setting is off" do
        @course.filter_speed_grader_by_student_group = false
        expect(@course).not_to be_filter_speed_grader_by_student_group
      end

      it "returns false when the 'Filter SpeedGrader by Student Group' root account setting is off" do
        @course.root_account.disable_feature!(:filter_speed_grader_by_student_group)
        expect(@course).not_to be_filter_speed_grader_by_student_group
      end
    end

    describe "#recompute_student_scores" do
      it "uses all student ids except concluded and deleted if none are passed" do
        @course.save!
        course_with_student(course: @course).update!(workflow_state: :completed)
        course_with_student(course: @course).update!(workflow_state: :inactive)
        @user1 = @user
        course_with_student(course: @course, active_all: true)
        @user2 = @user
        expect(Enrollment).to receive(:recompute_final_score) do |student_ids, course_id, opts|
          expect(student_ids.sort).to eq [@user1.id, @user2.id]
          expect(course_id).to eq @course.id
          expect(opts).to eq({ grading_period_id: nil, update_all_grading_period_scores: true })
        end.and_return(nil)
        @course.recompute_student_scores
      end

      it "recomputes nothing if no students are visible" do
        @course.save!
        enrollment = course_with_student(course: @course, active_all: true)
        enrollment.destroy
        3.times { enrollment_model(workflow_state: "registered", course: @course, user: user_model) }
        expect(Enrollment).to receive(:recompute_final_score).with([], any_args)
        @course.recompute_student_scores([enrollment.user_id])
      end

      it "does not use student ids for users enrolled in other courses, even if they are explicitly passed" do
        @course.save!
        first_course = @course
        enrollment = course_with_student(active_all: true)
        expect(Enrollment).to receive(:recompute_final_score).with([], any_args)
        first_course.recompute_student_scores([enrollment.user_id])
      end

      it "triggers a delayed job by default" do
        expect(@course).to receive(:delay_if_production).and_return(@course)
        expect(@course).to receive(:recompute_student_scores_without_send_later)

        @course.recompute_student_scores
      end

      it "does not trigger a delayed job when passed run_immediately: true" do
        expect(@course).not_to receive(:delay)

        @course.recompute_student_scores(nil, run_immediately: true)
      end

      it "calls recompute_student_scores_without_send_later when passed run_immediately: true" do
        expect(@course).to receive(:recompute_student_scores_without_send_later)
        @course.recompute_student_scores(nil, run_immediately: true)
      end
    end

    it "properly determines if group weights are active" do
      @course.update_attribute(:group_weighting_scheme, nil)
      expect(@course.apply_group_weights?).to be false
      @course.update_attribute(:group_weighting_scheme, "equal")
      expect(@course.apply_group_weights?).to be false
      @course.update_attribute(:group_weighting_scheme, "percent")
      expect(@course.apply_group_weights?).to be true
    end

    it "returns course visibility flag" do
      @course.update_attribute(:is_public, nil)
      @course.update_attribute(:is_public_to_auth_users, nil)

      expect(@course.course_visibility).to eq("course")
      @course.update_attribute(:is_public, nil)
      @course.update_attribute(:is_public_to_auth_users, nil)

      @course.update_attribute(:is_public_to_auth_users, true)
      expect(@course.course_visibility).to eq("institution")

      @course.update_attribute(:is_public, true)
      expect(@course.course_visibility).to eq("public")
    end

    it "returns syllabus visibility flag" do
      @course.update_attribute(:public_syllabus, nil)
      @course.update_attribute(:public_syllabus_to_auth, nil)
      expect(@course.syllabus_visibility_option).to eq("course")

      @course.update_attribute(:public_syllabus, nil)
      @course.update_attribute(:public_syllabus_to_auth, true)
      expect(@course.syllabus_visibility_option).to eq("institution")

      @course.update_attribute(:public_syllabus, true)
      expect(@course.syllabus_visibility_option).to eq("public")
    end

    it "defaults public_syllabus to false" do
      @course.update_attribute(:is_public, nil)
      @course.update_attribute(:settings, @course.settings.except(:public_syllabus))
      expect(@course.public_syllabus).to be false
    end

    it "versions attachment associations with the course syllabus" do
      course_model
      attachment_model(context: @course)
      @course.update(syllabus_body: "file linke: <a href='/courses/#{@course.id}/files/#{@attachment.id}/download'>file</a>", updating_user: @teacher)
      @course.reload.update(syllabus_body: "meh", updating_user: @teacher)

      expect(YAML.load(@course.reload.versions.find_by(number: 1).yaml)["attachment_associations"][0]).to include({
                                                                                                                    attachment_id: @attachment.id,
                                                                                                                    context_id: @course.id,
                                                                                                                    context_type: "Course",
                                                                                                                    root_account_id: @course.root_account_id,
                                                                                                                    user_id: @teacher.id,
                                                                                                                    context_concern: "syllabus_body"
                                                                                                                  })

      expect(YAML.load(@course.reload.versions.find_by(number: 2).yaml)["attachment_associations"]).to eq([])
    end

    it "returns offline web export flag" do
      expect(@course.enable_offline_web_export?).to be false
      account = Account.default
      account.settings[:enable_offline_web_export] = true
      account.save
      expect(@course.enable_offline_web_export?).to be true
      @course.update_attribute(:enable_offline_web_export, false)
      expect(@course.enable_offline_web_export?).to be false
    end

    describe "soft-concluded?" do
      before :once do
        @term = Account.default.enrollment_terms.create!
      end

      before do
        @course.enrollment_term = @term
      end

      context "without term end date" do
        it "knows if it has been soft-concluded" do
          @course.update({ conclude_at: nil, restrict_enrollments_to_course_dates: true })
          expect(@course).not_to be_soft_concluded

          @course.update_attribute(:conclude_at, 1.week.from_now)
          expect(@course).not_to be_soft_concluded

          @course.update_attribute(:conclude_at, 1.week.ago)
          expect(@course).to be_soft_concluded
        end
      end

      context "with term end date in the past" do
        before do
          @course.enrollment_term.update_attribute(:end_at, 1.week.ago)
        end

        it "knows if it has been soft-concluded" do
          @course.update({ conclude_at: nil, restrict_enrollments_to_course_dates: true })
          expect(@course).to be_soft_concluded

          @course.update_attribute(:conclude_at, 1.week.from_now)
          expect(@course).not_to be_soft_concluded

          @course.update_attribute(:conclude_at, 1.week.ago)
          expect(@course).to be_soft_concluded
        end
      end

      context "with term end date in the future" do
        before do
          @course.enrollment_term.update_attribute(:end_at, 1.week.from_now)
        end

        it "knows if it has been soft-concluded" do
          @course.update({ conclude_at: nil, restrict_enrollments_to_course_dates: true })
          expect(@course).not_to be_soft_concluded

          @course.update_attribute(:conclude_at, 1.week.from_now)
          expect(@course).not_to be_soft_concluded

          @course.update_attribute(:conclude_at, 1.week.ago)
          expect(@course).to be_soft_concluded
        end
      end

      context "with coures dates not overriding term dates" do
        before do
          @course.update_attribute(:conclude_at, 1.week.from_now)
        end

        it "ignores course dates if not set to override term dates when calculating soft-concluded state" do
          @course.enrollment_term.update_attribute(:end_at, nil)
          expect(@course).not_to be_soft_concluded

          @course.enrollment_term.update_attribute(:end_at, 1.week.from_now)
          expect(@course).not_to be_soft_concluded

          @course.enrollment_term.update_attribute(:end_at, 1.week.ago)
          expect(@course).to be_soft_concluded
        end
      end

      it "tests conclusion for a specific enrollment type" do
        @term.set_overrides(@course.account, "StudentEnrollment" => { end_at: 1.week.ago })
        expect(@course).not_to be_soft_concluded
        expect(@course).not_to be_concluded
        expect(@course).to be_soft_concluded("StudentEnrollment")
        expect(@course).to be_concluded("StudentEnrollment")
      end
    end

    describe "#grading_periods?" do
      it "returns true if course has grading periods" do
        @course.save!
        Factories::GradingPeriodGroupHelper.new.legacy_create_for_course(@course)
        expect(@course.grading_periods?).to be true
      end

      it "returns true if account has grading periods for course term" do
        @course.save!
        group = Factories::GradingPeriodGroupHelper.new.create_for_account(@course.root_account)
        group.enrollment_terms << @course.enrollment_term
        expect(@course.grading_periods?).to be true
      end

      it "returns false if account has grading periods without course term" do
        @course.save!
        Factories::GradingPeriodGroupHelper.new.create_for_account(@course.root_account)
        expect(@course.grading_periods?).to be false
      end

      it "returns false if neither course nor account have grading periods" do
        expect(@course.grading_periods?).to be false
      end
    end

    describe "#relevant_grading_period_group" do
      it "favors legacy over enrollment term grading_period_groups" do
        @course.save!
        account_group = Factories::GradingPeriodGroupHelper.new.create_for_account(@course.root_account)
        account_group.enrollment_terms << @course.enrollment_term
        grading_period_group = Factories::GradingPeriodGroupHelper.new.legacy_create_for_course(@course)
        expect(@course.relevant_grading_period_group).to eq(grading_period_group)
      end

      it "returns a legacy grading_period_group" do
        @course.save!
        grading_period_group = Factories::GradingPeriodGroupHelper.new.legacy_create_for_course(@course)
        expect(@course.relevant_grading_period_group).to eq(grading_period_group)
      end

      it "returns an enrollment term grading_period_group" do
        @course.save!
        grading_period_group = Factories::GradingPeriodGroupHelper.new.create_for_account(@course.root_account)
        grading_period_group.enrollment_terms << @course.enrollment_term
        expect(@course.relevant_grading_period_group).to eq(grading_period_group)
      end

      it "returns nil when there are no relevant grading_period_group" do
        @course.save!
        expect(@course.relevant_grading_period_group).to be_nil
      end
    end

    describe "#weighted_grading_periods?" do
      it "returns false if course has legacy grading periods" do
        @course.save!
        account_group = Factories::GradingPeriodGroupHelper.new.create_for_account(@course.root_account)
        account_group.enrollment_terms << @course.enrollment_term
        group = Factories::GradingPeriodGroupHelper.new.legacy_create_for_course(@course)
        group.weighted = true
        group.save!
        expect(@course.weighted_grading_periods?).to be false
      end

      it "returns false if account has unweighted grading periods for course term" do
        @course.save!
        group = Factories::GradingPeriodGroupHelper.new.create_for_account(@course.root_account)
        group.enrollment_terms << @course.enrollment_term
        expect(@course.weighted_grading_periods?).to be false
      end

      it "returns false if account has weighted grading periods without course term" do
        @course.save!
        group = Factories::GradingPeriodGroupHelper.new.create_for_account(@course.root_account)
        group.weighted = true
        group.save!
        expect(@course.weighted_grading_periods?).to be false
      end

      it "returns true if account has weighted grading periods for course term" do
        @course.save!
        legacy_group = Factories::GradingPeriodGroupHelper.new.legacy_create_for_course(@course)
        legacy_group.destroy
        group = Factories::GradingPeriodGroupHelper.new.create_for_account(@course.root_account)
        group.enrollment_terms << @course.enrollment_term
        group.weighted = true
        group.save!
        expect(@course.weighted_grading_periods?).to be true
      end
    end

    describe "#display_totals_for_all_grading_periods?" do
      before do
        @course.save!
      end

      it "returns false for a course without an associated grading period group" do
        expect(@course).not_to be_display_totals_for_all_grading_periods
      end

      it "returns false for a course with an associated grading period group that is soft-deleted" do
        group = Factories::GradingPeriodGroupHelper.new.create_for_account(@course.root_account)
        group.enrollment_terms << @course.enrollment_term
        group.update!(display_totals_for_all_grading_periods: true)
        group.destroy
        expect(@course).not_to be_display_totals_for_all_grading_periods
      end

      it "returns true if the associated grading period group has the setting enabled" do
        group = Factories::GradingPeriodGroupHelper.new.create_for_account(@course.root_account)
        group.enrollment_terms << @course.enrollment_term
        group.update!(display_totals_for_all_grading_periods: true)
        expect(@course).to be_display_totals_for_all_grading_periods
      end

      it "returns false if the associated grading period group has the setting disabled" do
        group = Factories::GradingPeriodGroupHelper.new.create_for_account(@course.root_account)
        group.enrollment_terms << @course.enrollment_term
        expect(@course).not_to be_display_totals_for_all_grading_periods
      end

      context "legacy grading periods support" do
        before do
          @group = Factories::GradingPeriodGroupHelper.new.legacy_create_for_course(@course)
        end

        it "returns true if the associated grading period group has the setting enabled" do
          @group.update!(display_totals_for_all_grading_periods: true)
          expect(@course).to be_display_totals_for_all_grading_periods
        end

        it "returns false if the associated grading period group has the setting disabled" do
          expect(@course).not_to be_display_totals_for_all_grading_periods
        end

        it "returns false for a course with an associated grading period group that is soft-deleted" do
          @group.update!(display_totals_for_all_grading_periods: true)
          @group.destroy
          expect(@course).not_to be_display_totals_for_all_grading_periods
        end
      end
    end

    describe "#time_zone" do
      it "uses provided value when set, regardless of root account setting" do
        @root_account = Account.default
        @root_account.default_time_zone = "America/Chicago"
        @course.time_zone = "America/New_York"
        expect(@course.time_zone).to eq ActiveSupport::TimeZone["Eastern Time (US & Canada)"]
      end

      it "defaults to root account value if not set" do
        @root_account = Account.default
        @root_account.default_time_zone = "America/Chicago"
        expect(@course.time_zone).to eq ActiveSupport::TimeZone["Central Time (US & Canada)"]
      end
    end

    context "validation" do
      it "creates a new instance given valid attributes" do
        expect { course_model }.not_to raise_error
      end

      it "does not allow creating on site_admin" do
        expect { course_model(account: Account.site_admin) }.to raise_error(ActiveRecord::RecordInvalid)
      end

      it "does not expect site_admin to exist" do
        allow(Account).to receive(:site_admin).and_return nil
        course = Course.new(root_account_id: Account.default.id)
        expect(course.validate_not_on_siteadmin).to be_nil
      end

      it "does not allow updating account to site_admin" do
        course = course_model
        course.root_account = Account.site_admin
        expect(course).not_to be_valid
      end

      it "does not allow updating account to a subaccount where roles for existing enrollments don't exist" do
        account1 = Account.default.sub_accounts.create!
        role = account1.roles.create! name: "Something", base_role_type: "StudentEnrollment"
        course = course_model(account: account1)
        user = user_with_pseudonym(account: Account.default)
        course.enroll_user(user, "StudentEnrollment", role:)

        account2 = Account.default.sub_accounts.create! name: "Sad Account"
        course.account = account2
        expect(course).not_to be_valid
        expect(course.errors[:account_id]).to include "course roles unavailable in Sad Account: Something"
      end

      it "maps enrollment roles to matching ones in the new account" do
        account1 = Account.default.sub_accounts.create!
        role = account1.roles.create! name: "Something", base_role_type: "StudentEnrollment"
        course = course_model(account: account1)
        user = user_with_pseudonym(account: Account.default)
        enrollment = course.enroll_user(user, "StudentEnrollment", role:)

        account2 = Account.default.sub_accounts.create!
        # ensure the most specific role is chosen (it should prefer the one in the subaccount)
        Account.default.roles.create! name: "Something", base_role_type: "StudentEnrollment"
        # ensure the active role is chosen if there are dups (a unique constraint ensures only one active one can exist)
        account2.roles.create! name: "Something", workflow_state: "inactive", base_role_type: "StudentEnrollment"
        role2 = account2.roles.create! name: "Something", workflow_state: "active", base_role_type: "StudentEnrollment"
        course.account = account2
        course.save!
        expect(enrollment.reload.role).to eq role2
      end

      it "requires unique sis_source_id" do
        other_course = course_factory
        other_course.sis_source_id = "sisid"
        other_course.save!

        new_course = course_factory
        new_course.sis_source_id = other_course.sis_source_id
        expect(new_course).not_to be_valid
        new_course.sis_source_id = nil
        expect(new_course).to be_valid
      end

      it "requires unique integration_id" do
        other_course = course_factory
        other_course.integration_id = "intid"
        other_course.save!

        new_course = course_factory
        new_course.integration_id = other_course.integration_id
        expect(new_course).not_to be_valid
        new_course.integration_id = nil
        expect(new_course).to be_valid
      end

      it "validates the license" do
        course = course_factory
        course.license = "blah"
        course.save!
        expect(course.reload.license).to eq "private"

        course.license = "cc_by_sa"
        course.save!
        expect(course.reload.license).to eq "cc_by_sa"
      end
    end

    it "creates a unique course." do
      @course = Course.create_unique
      expect(@course.name).to eql("My Course")
      @uuid = @course.uuid
      @course2 = Course.create_unique(@uuid)
      expect(@course).to eql(@course2)
    end

    it "only changes the course code using the course name if the code is nil or empty" do
      @course = Course.create_unique
      code = @course.course_code
      @course.name = "test123"
      @course.save
      expect(code).to eql(@course.course_code)
      @course.course_code = nil
      @course.save
      expect(code).not_to eql(@course.course_code)
    end

    it "removes carriage returns from the name" do
      @course = Course.create_unique
      @course.name = "Hello\r\nWorld"
      @course.save
      expect(@course.name).to eql("Hello\nWorld")
    end

    it "throws error for long sis id" do
      # should throw rails validation error instead of db invalid statement error
      @course = Course.create_unique
      @course.sis_source_id = "qwertyuiopasdfghjklzxcvbnmqwertyuiopasdfghjklzxcvbnmqwertyuiopasdfghjklzxcvbnmqwertyuiopasdfghjklzxcvbnmqwertyuiopasdfghjklzxcvbnmqwertyuiopasdfghjklzxcvbnmqwertyuiopasdfghjklzxcvbnmqwertyuiopasdfghjklzxcvbnmqwertyuiopasdfghjklzxcvbnmqwertyuiopasdfghjklzxcvbnm"
      expect { @course.save! }.to raise_error("Validation failed: Sis source is too long (maximum is 255 characters)")
    end

    it "always has a uuid, if it was created" do
      @course.save!
      expect(@course.uuid).not_to be_nil
    end

    context "permissions" do
      def clear_permissions_cache
        @course.clear_permissions_cache(@teacher)
        @course.clear_permissions_cache(@designer)
        @course.clear_permissions_cache(@ta)
        @course.clear_permissions_cache(@admin1)
        @course.clear_permissions_cache(@admin2)
      end

      it "follows account chain when looking for generic permissions from AccountUsers" do
        account = Account.create!
        sub_account = Account.create!(parent_account: account)
        sub_sub_account = Account.create!(parent_account: sub_account)
        user = account_admin_user(account: sub_account)
        course = Course.create!(account: sub_sub_account)
        expect(course.grants_right?(user, :manage)).to be_truthy
      end

      # we have to reload the users after each course change here to catch the
      # enrollment changes that are applied directly to the db with update_all
      it "grants delete to the proper individuals" do
        @role1 = custom_account_role("managecourses", account: Account.default)
        @role2 = custom_account_role("managesis", account: Account.default)
        account_admin_user_with_role_changes(role: @role1, role_changes: { manage_courses_delete: true })
        @admin1 = @admin
        account_admin_user_with_role_changes(role: @role2, role_changes: { manage_courses_delete: false })
        @admin2 = @admin
        course_with_teacher(active_all: true)
        @designer = user_factory(active_all: true)
        @course.enroll_designer(@designer).accept!
        @ta = user_factory(active_all: true)
        @course.enroll_ta(@ta).accept!

        # active, non-sis course
        expect(@course.grants_right?(@teacher, :delete)).to be_falsey
        expect(@course.grants_right?(@designer, :delete)).to be_falsey
        expect(@course.grants_right?(@ta, :delete)).to be_falsey
        expect(@course.grants_right?(@admin1, :delete)).to be_truthy
        expect(@course.grants_right?(@admin2, :delete)).to be_falsey

        ro = Account.default.role_overrides.create!(role: teacher_role, permission: :manage_courses_delete, enabled: true)
        clear_permissions_cache
        expect(@course.grants_right?(@teacher, :delete)).to be_truthy
        ro.update(enabled: false)

        # active, sis course
        @course.sis_source_id = "sis_id"
        @course.save!
        [@course, @teacher, @designer, @ta, @admin1, @admin2].each(&:reload)

        clear_permissions_cache
        expect(@course.grants_right?(@teacher, :delete)).to be_falsey
        expect(@course.grants_right?(@designer, :delete)).to be_falsey
        expect(@course.grants_right?(@ta, :delete)).to be_falsey
        expect(@course.grants_right?(@admin1, :delete)).to be_truthy
        expect(@course.grants_right?(@admin2, :delete)).to be_falsey

        # completed, non-sis course
        @course.sis_source_id = nil
        @course.complete!
        [@course, @teacher, @designer, @ta, @admin1, @admin2].each(&:reload)

        clear_permissions_cache
        expect(@course.grants_right?(@teacher, :delete)).to be_falsey
        expect(@course.grants_right?(@designer, :delete)).to be_falsey
        expect(@course.grants_right?(@ta, :delete)).to be_falsey
        expect(@course.grants_right?(@admin1, :delete)).to be_truthy
        expect(@course.grants_right?(@admin2, :delete)).to be_falsey
        @course.clear_permissions_cache(@user)

        # completed, sis course
        @course.sis_source_id = "sis_id"
        @course.save!
        [@course, @teacher, @designer, @ta, @admin1, @admin2].each(&:reload)

        clear_permissions_cache
        expect(@course.grants_right?(@teacher, :delete)).to be_falsey
        expect(@course.grants_right?(@designer, :delete)).to be_falsey
        expect(@course.grants_right?(@ta, :delete)).to be_falsey
        expect(@course.grants_right?(@admin1, :delete)).to be_truthy
        expect(@course.grants_right?(@admin2, :delete)).to be_falsey
      end

      it "grants reset_content to the proper individuals" do
        @role1 = custom_account_role("managecourses", account: Account.default)
        @role2 = custom_account_role("managesis", account: Account.default)
        account_admin_user_with_role_changes(role: @role1, role_changes: { manage_courses_reset: true })
        @admin1 = @admin
        account_admin_user_with_role_changes(role: @role2, role_changes: { manage_sis: true })
        @admin2 = @admin
        course_with_teacher(active_all: true)
        @designer = user_factory(active_all: true)
        @course.enroll_designer(@designer).accept!
        @ta = user_factory(active_all: true)
        @course.enroll_ta(@ta).accept!

        # active, non-sis course
        clear_permissions_cache
        expect(@course.grants_right?(@teacher, :reset_content)).to be_falsey
        expect(@course.grants_right?(@designer, :reset_content)).to be_falsey
        expect(@course.grants_right?(@ta, :reset_content)).to be_falsey
        expect(@course.grants_right?(@admin1, :reset_content)).to be_truthy
        expect(@course.grants_right?(@admin2, :reset_content)).to be_falsey

        # active, sis course
        @course.sis_source_id = "sis_id"
        @course.save!
        [@course, @teacher, @designer, @ta, @admin1, @admin2].each(&:reload)

        clear_permissions_cache
        expect(@course.grants_right?(@teacher, :reset_content)).to be_falsey
        expect(@course.grants_right?(@designer, :reset_content)).to be_falsey
        expect(@course.grants_right?(@ta, :reset_content)).to be_falsey
        expect(@course.grants_right?(@admin1, :reset_content)).to be_truthy
        expect(@course.grants_right?(@admin2, :reset_content)).to be_falsey

        # completed, non-sis course
        @course.sis_source_id = nil
        @course.complete!
        [@course, @teacher, @designer, @ta, @admin1, @admin2].each(&:reload)

        clear_permissions_cache
        expect(@course.grants_right?(@teacher, :reset_content)).to be_falsey
        expect(@course.grants_right?(@designer, :reset_content)).to be_falsey
        expect(@course.grants_right?(@ta, :reset_content)).to be_falsey
        expect(@course.grants_right?(@admin1, :reset_content)).to be_truthy
        expect(@course.grants_right?(@admin2, :reset_content)).to be_falsey

        # completed, sis course
        @course.sis_source_id = "sis_id"
        @course.save!
        [@course, @teacher, @designer, @ta, @admin1, @admin2].each(&:reload)

        clear_permissions_cache
        expect(@course.grants_right?(@teacher, :reset_content)).to be_falsey
        expect(@course.grants_right?(@designer, :reset_content)).to be_falsey
        expect(@course.grants_right?(@ta, :reset_content)).to be_falsey
        expect(@course.grants_right?(@admin1, :reset_content)).to be_truthy
        expect(@course.grants_right?(@admin2, :reset_content)).to be_falsey
      end

      def make_date_completed
        @enrollment.reload
        @enrollment.start_at = 4.days.ago
        @enrollment.end_at = 2.days.ago
        @enrollment.save!
        @enrollment.reload
        expect(@enrollment.state_based_on_date).to eq :completed
      end

      context "as a teacher" do
        let_once :c do
          course_with_teacher(active_all: 1)
          @course
        end

        it "grants read_as_admin to date-completed teacher" do
          make_date_completed
          expect(c.prior_enrollments).to eq []
          expect(c.grants_right?(@teacher, :read_as_admin)).to be_truthy
        end

        it "grants read_as_admin and read to date-completed teacher of unpublished course" do
          course_factory.update_attribute(:workflow_state, "claimed")
          make_date_completed
          expect(c.prior_enrollments).to eq []
          expect(c.grants_right?(@teacher, :read_as_admin)).to be_truthy
          expect(c.grants_right?(@teacher, :read)).to be_truthy
        end

        it "grants read_rubric to date-completed teacher" do
          make_date_completed
          expect(c.grants_right?(@teacher, :read_rubrics)).to be_truthy
        end

        it "grants :read_rubric to teachers in the course" do
          expect(c.grants_right?(@teacher, :read_rubrics)).to be_truthy
        end
      end

      context "as a designer" do
        let_once :c do
          course_factory(active_all: true)
          @designer = user_factory(active_all: true)
          @enrollment = @course.enroll_designer(@designer)
          @enrollment.accept!
          @course
        end

        it "grants read_as_admin, read, manage, and update to date-active designer" do
          expect(c.grants_right?(@designer, :read_as_admin)).to be_truthy
          expect(c.grants_right?(@designer, :read)).to be_truthy
          expect(c.grants_right?(@designer, :manage)).to be_truthy
          expect(c.grants_right?(@designer, :update)).to be_truthy
        end

        it "grants permissions for unpublished courses" do
          c.claim!
          expect(c.grants_right?(@designer, :read_as_admin)).to be_truthy
          expect(c.grants_right?(@designer, :read)).to be_truthy
          expect(c.grants_right?(@designer, :manage)).to be_truthy
          expect(c.grants_right?(@designer, :update)).to be_truthy
          expect(c.grants_right?(@designer, :read_roster)).to be_truthy
        end

        it "grants read_as_admin, read_roster, and read_prior_roster to date-completed designer" do
          @enrollment.start_at = 4.days.ago
          @enrollment.end_at = 2.days.ago
          @enrollment.save!
          expect(@enrollment.reload.state_based_on_date).to eq :completed
          expect(c.prior_enrollments).to eq []
          expect(c.grants_right?(@designer, :read_as_admin)).to be_truthy
          expect(c.grants_right?(@designer, :read_roster)).to be_truthy
          expect(c.grants_right?(@designer, :read_prior_roster)).to be_truthy
        end

        it "grants be able to disable read_roster to date-completed designer" do
          Account.default.role_overrides.create!(permission: :read_roster, role: designer_role, enabled: false)
          @enrollment.start_at = 4.days.ago
          @enrollment.end_at = 2.days.ago
          @enrollment.save!
          expect(@enrollment.reload.state_based_on_date).to eq :completed
          expect(c.prior_enrollments).to eq []
          expect(c.grants_right?(@designer, :read_as_admin)).to be_truthy
          expect(c.grants_right?(@designer, :read_roster)).to be_falsey
          expect(c.grants_right?(@designer, :read_prior_roster)).to be_falsey
        end

        it "grants read_as_admin and read to date-completed designer of unpublished course" do
          c.update_attribute(:workflow_state, "claimed")
          make_date_completed
          expect(c.prior_enrollments).to eq []
          expect(c.grants_right?(@designer, :read_as_admin)).to be_truthy
          expect(c.grants_right?(@designer, :read)).to be_truthy
        end

        it "does not grant view_all_grades to designer" do
          expect(c.grants_right?(@designer, :view_all_grades)).to be_falsey
        end
      end

      context "as a 'student view' student" do
        it "grants read rights for unpublished courses" do
          course_factory
          test_student = @course.student_view_student

          expect(@course.grants_right?(test_student, :read)).to be_truthy
          expect(@course.grants_right?(test_student, :read_grades)).to be_truthy
        end
      end

      context "as a student" do
        let_once :c do
          course_with_student(active_user: 1)
          @course
        end

        it "grants read_grades to date-completed student" do
          c.offer!
          make_date_completed
          expect(c.prior_enrollments).to eq []
          expect(c.grants_right?(@student, :read_grades)).to be_truthy
        end

        it "does not grant permissions to active students of an unpublished course" do
          expect(c).to be_created

          @enrollment.update_attribute(:workflow_state, "active")

          expect(c.grants_right?(@student, :read)).to be_falsey
          expect(c.grants_right?(@student, :read_grades)).to be_falsey
        end

        it "does not grant read to completed students of an unpublished course" do
          expect(c).to be_created
          @enrollment.update_attribute(:workflow_state, "completed")
          expect(@enrollment).to be_completed
          expect(c.grants_right?(@student, :read)).to be_falsey
        end

        it "does not grant read to soft-completed students of an unpublished course" do
          c.restrict_enrollments_to_course_dates = true
          c.start_at = 4.days.ago
          c.conclude_at = 2.days.ago
          c.save!
          expect(c).to be_created
          @enrollment.update_attribute(:workflow_state, "active")
          expect(@enrollment.state_based_on_date).to eq :completed
          expect(c.grants_right?(@student, :read)).to be_falsey
        end
      end

      context "as an admin" do
      end
    end

    describe "#reset_content" do
      before(:once) do
        course_with_student
      end

      it "clears content" do
        @course.quizzes.create!
        @course.assignments.create!
        @course.wiki.set_front_page_url!("front-page")
        @course.wiki.front_page.save!
        @course.sis_source_id = "sis_id"
        @course.stuck_sis_fields = [].to_set
        gs = @course.grading_standards.create!(title: "Standard eh", data: [["Eh", 0.93], ["Eff", 0]])
        @course.grading_standard = gs
        profile = @course.profile
        profile.description = "description"
        profile.save!
        @course.save!
        @course.reload

        expect(@course.course_sections).not_to be_empty
        expect(@course.students).to eq [@student]
        expect(@course.stuck_sis_fields).to eq [].to_set

        @new_course = @course.reset_content

        @course.reload
        expect(@course.stuck_sis_fields).to eq [:workflow_state].to_set
        expect(@course.course_sections).to be_empty
        expect(@course.students).to be_empty
        expect(@course.sis_source_id).to be_nil

        @new_course.reload
        expect(@new_course.grading_standard).to be_nil
        expect(@new_course).to be_created
        expect(@new_course.course_sections).not_to be_empty
        expect(@new_course.students).to eq [@student]
        expect(@new_course.quizzes).to be_empty
        expect(@new_course.assignments).to be_empty
        expect(@new_course.sis_source_id).to eq "sis_id"
        expect(@new_course.syllabus_body).to be_blank
        expect(@new_course.stuck_sis_fields).to eq [].to_set

        expect(@course.uuid).not_to eq @new_course.uuid
        expect(@course.wiki_id).not_to eq @new_course.wiki_id
        expect(@course.replacement_course_id).to eq @new_course.id
      end

      it "retains original course profile" do
        data = { something: "special here" }
        description = "simple story"
        expect(@course.profile).not_to be_nil
        @course.profile.tap do |p|
          p.description = description
          p.data = data
          p.save!
        end
        @course.reload

        @new_course = @course.reset_content

        expect(@new_course.profile.data[:something]).to eq data[:something]
        expect(@new_course.profile.description).to eq description
      end

      it "preserves sticky fields" do
        sub = @course.root_account.sub_accounts.create
        @course.sis_source_id = "sis_id"
        @course.course_code = "cid"
        @course.stuck_sis_fields = [].to_set
        @course.save!
        @course.reload
        @course.name = "course_name"
        expect(@course.stuck_sis_fields).to eq [:name].to_set
        profile = @course.profile
        profile.description = "description"
        profile.save!
        @course.account = sub
        @course.save!
        expect(@course.stuck_sis_fields).to eq [:name, :account_id].to_set

        @course.reload

        @new_course = @course.reset_content

        @course.reload
        expect(@course.stuck_sis_fields).to eq %i[workflow_state name account_id].to_set
        expect(@course.sis_source_id).to be_nil

        @new_course.reload
        expect(@new_course.sis_source_id).to eq "sis_id"
        expect(@new_course.stuck_sis_fields).to eq [:name, :account_id].to_set

        expect(@course.uuid).not_to eq @new_course.uuid
        expect(@course.replacement_course_id).to eq @new_course.id
      end

      it "transfers favorites with the enrollments" do
        student_in_course(course: @course)
        fav = @student.favorites.create!(context: @course)

        @course.reload

        @new_course = @course.reset_content
        expect(fav.reload.context).to eq @new_course
      end

      context "uuid" do
        it "does not move the uuid to the new course during reset" do
          orig_uuid = "original_uuid"
          @course.uuid = orig_uuid
          @course.save!
          @course.reload

          new_course = @course.reset_content

          @course.reload
          expect(@course.uuid).to eq orig_uuid
          expect(new_course.uuid).to match(/[0-9a-zA-Z]{40}/)
        end

        it "moves the uuid to the new course during reset if feature flag is disabled" do
          @course.root_account.disable_feature!(:reset_uuid_on_course_reset)

          orig_uuid = "original_uuid"
          @course.uuid = orig_uuid
          @course.save!
          @course.reload

          new_course = @course.reset_content
          expect(new_course.uuid).to eq orig_uuid
        end
      end
    end

    context "group_categories" do
      let_once(:course) { course_model }

      it "group_categories should not include deleted categories" do
        expect(course.group_categories.count).to eq 0
        category1 = course.group_categories.create(name: "category 1")
        category2 = course.group_categories.create(name: "category 2")
        expect(course.group_categories.count).to eq 2
        category1.destroy
        course.reload
        expect(course.group_categories.count).to eq 1
        expect(course.group_categories.to_a).to eq [category2]
      end

      it "all_group_categories should include deleted categories" do
        expect(course.all_group_categories.count).to eq 0
        category1 = course.group_categories.create(name: "category 1")
        course.group_categories.create(name: "category 2")
        expect(course.all_group_categories.count).to eq 2
        category1.destroy
        course.reload
        expect(course.all_group_categories.count).to eq 2
      end
    end

    describe "#post_manually?" do
      let_once(:course) { Course.create! }

      it "returns true if a policy with manual posting is attached to the course" do
        course.default_post_policy.update!(post_manually: true)
        expect(course).to be_post_manually
      end

      it "returns false if a policy without manual posting is attached to the course" do
        course.default_post_policy.update!(post_manually: false)
        expect(course).not_to be_post_manually
      end
    end

    describe "#apply_post_policy!" do
      let_once(:course) { Course.create! }

      it "sets the post policy for the course" do
        course.apply_post_policy!(post_manually: true)
        expect(course.reload).to be_post_manually
      end

      it "explicitly sets a post policy for assignments without one" do
        assignment = course.assignments.create!

        course.apply_post_policy!(post_manually: true)
        expect(assignment.reload.post_policy).to be_post_manually
      end

      it "updates the post policy for assignments with an existing-but-different policy" do
        assignment = course.assignments.create!
        assignment.ensure_post_policy(post_manually: false)

        course.apply_post_policy!(post_manually: true)
        expect(assignment.reload.post_policy).to be_post_manually
      end

      it "does not update assignments that have an equivalent post policy" do
        assignment = course.assignments.create!
        assignment.ensure_post_policy(post_manually: true)

        expect do
          course.apply_post_policy!(post_manually: true)
        end.not_to change {
          PostPolicy.find_by!(assignment:).updated_at
        }
      end
    end

    describe "post policy defaults" do
      it "a post policy is created when a newly-created course is saved with no policy" do
        course = Course.create!

        aggregate_failures do
          expect(course.default_post_policy).not_to be_nil
          expect(course.default_post_policy).not_to be_post_manually
        end
      end

      it "a course retains its existing post policy when saved if one is set" do
        course = Course.new
        course.build_default_post_policy(assignment_id: nil, post_manually: true)

        course.save!
        expect(course.reload.default_post_policy).to be_post_manually
      end
    end

    it "destroys associated gradebook filters when the course is soft-deleted" do
      course_with_teacher(active_all: true)
      @course.gradebook_filters.create!(user: @teacher, course: @course, name: "First filter", payload: { foo: :bar })
      @course.destroy
      expect(@course.gradebook_filters.count).to eq 0
    end
  end

  context "users_not_in_groups" do
    before :once do
      @course = course_factory(active_all: true)
      @user1 = user_model
      @user2 = user_model
      @user3 = user_model
      @enrollment1 = @course.enroll_user(@user1)
      @enrollment2 = @course.enroll_user(@user2)
      @enrollment3 = @course.enroll_user(@user3)
    end

    it "does not include users through deleted/rejected/completed enrollments" do
      @enrollment1.destroy
      expect(@course.users_not_in_groups([]).size).to eq 2
    end

    it "does not include users in one of the groups" do
      group = @course.groups.create
      group.add_user(@user1)
      users = @course.users_not_in_groups([group])
      expect(users.size).to eq 2
      expect(users).not_to include(@user1)
    end

    it "includes users otherwise" do
      group = @course.groups.create
      group.add_user(@user1)
      users = @course.users_not_in_groups([group])
      expect(users).to include(@user2)
      expect(users).to include(@user3)
    end

    it "allows ordering by user's sortable name" do
      @user1.sortable_name = "jonny"
      @user1.save
      @user2.sortable_name = "bob"
      @user2.save
      @user3.sortable_name = "richard"
      @user3.save
      users = @course.users_not_in_groups([], order: User.sortable_name_order_by_clause("users"))
      expect(users.map(&:id)).to eq [@user2.id, @user1.id, @user3.id]
    end
  end

  it "is marshal-able" do
    c = Course.new(name: "c1")
    expect { Marshal.dump(c) }.not_to raise_error
    c.save!
    expect { Marshal.dump(c) }.not_to raise_error
  end

  describe "attatchments" do
    before do
      @course_with_attachments = course_factory(course_name: "Attachments")
      @root_folder = Folder.root_folders(@course_with_attachments).first
      @deleted_attachment = attachment_with_context(
        @course_with_attachments,
        folder: @root_folder,
        filename: "replaceable.txt",
        file_state: "deleted",
        workflow_state: "processed"
      )
    end

    describe "find" do
      context "when the replacement attachment file is hidden" do
        let(:new_attachment) do
          attachment_with_context(
            @course_with_attachments,
            folder: @root_folder,
            filename: "replaceable.txt",
            file_state: "hidden",
            workflow_state: "processed"
          )
        end

        before do
          @deleted_attachment.replacement_attachment = new_attachment
          @deleted_attachment.save!
        end

        it "returns the replacement attachment" do
          expect(@course_with_attachments.attachments.find(@deleted_attachment.id).id).to eq new_attachment.id
        end
      end

      context "when the replacement attachment is deleted too" do
        let(:new_attachment) do
          attachment_with_context(
            @course_with_attachments,
            folder: @root_folder,
            filename: "replaceable.txt",
            file_state: "deleted",
            workflow_state: "processed"
          )
        end

        before do
          @deleted_attachment.replacement_attachment = new_attachment
          @deleted_attachment.save!
        end

        it "returns the original attachment" do
          expect(@course_with_attachments.attachments.find(@deleted_attachment.id).id).to eq @deleted_attachment.id
        end
      end
    end
  end

  describe "users_visible_to with section filtering" do
    before :once do
      @course = Account.default.courses.create!
      @section1 = @course.course_sections.create!(name: "Section 1")
      @section2 = @course.course_sections.create!(name: "Section 2")
      @section3 = @course.course_sections.create!(name: "Section 3")
      @student1 = user_with_pseudonym
      @student2 = user_with_pseudonym
      @student3 = user_with_pseudonym
      @course.enroll_student(@student1, section: @section1, enrollment_state: "active")
      @course.enroll_student(@student2, section: @section2, enrollment_state: "active")
      @course.enroll_student(@student3, section: @section3, enrollment_state: "active")
      @teacher = user_with_pseudonym
      @course.enroll_teacher(@teacher, enrollment_state: "active")
    end

    it "filters users by section_ids" do
      visible_users = @course.users_visible_to(@teacher, section_ids: [@section1.id, @section2.id])
      expect(visible_users.pluck(:id)).to include(@student1.id, @student2.id)
      expect(visible_users.pluck(:id)).not_to include(@student3.id)
    end

    it "returns all users when no section_ids are provided" do
      visible_users = @course.users_visible_to(@teacher)
      expect(visible_users.pluck(:id)).to include(@student1.id, @student2.id, @student3.id)
    end

    it "returns empty when filtering by non-existent section" do
      visible_users = @course.users_visible_to(@teacher, section_ids: [99_999])
      expect(visible_users.count).to eq(0)
    end

    it "handles section filtering with enrollment state filtering" do
      @course.enrollments.where(user_id: @student2.id).first.conclude
      visible_users = @course.users_visible_to(
        @teacher,
        section_ids: [@section1.id, @section2.id],
        exclude_enrollment_state: "completed"
      )
      expect(visible_users.pluck(:id)).to include(@student1.id)
      expect(visible_users.pluck(:id)).not_to include(@student2.id, @student3.id)
    end
  end

  describe "course_section_visibility" do
    before :once do
      @course = Account.default.courses.create!
      @section1 = @course.course_sections.create!(name: "Section 1")
      @section2 = @course.course_sections.create!(name: "Section 2")
    end

    it "returns all for admins" do
      admin = account_admin_user(account: @course.root_account, role: admin_role, active_user: true)
      expect(@course.course_section_visibility(admin)).to eq :all
    end

    it "returns correct sections for students" do
      student = User.create!(name: "Student")
      @course.enroll_student(student, section: @section1)
      expect(@course.course_section_visibility(student)).to eq [@section1.id]
    end

    it "correctly limits visibilities for a limited teacher" do
      limited_teacher = User.create(name: "Limited Teacher")
      @course.enroll_teacher(limited_teacher,
                             limit_privileges_to_course_section: true,
                             section: @section2)
      expect(@course.course_section_visibility(limited_teacher)).to eq [@section2.id]
    end

    it "unlimited teachers can see everything" do
      unlimited_teacher = User.create(name: "Unlimited Teacher")
      @course.enroll_teacher(unlimited_teacher, section: @section2)
      expect(@course.course_section_visibility(unlimited_teacher)).to eq :all
    end

    it "returns none for a user with no visibility" do
      user_with_no_visibility = User.create(name: "Sans Connexion")
      expect(@course.course_section_visibility(user_with_no_visibility)).to eq []
    end
  end

  context "participants" do
    before :once do
      @course = Course.create(name: "some_name")
      se = @course.enroll_student(user_with_pseudonym, enrollment_state: "active")
      tae = @course.enroll_ta(user_with_pseudonym, enrollment_state: "active")
      te = @course.enroll_teacher(user_with_pseudonym, enrollment_state: "active")
      @student, @ta, @teach = [se, tae, te].map(&:user)
    end

    context "vanilla usage" do
      it "returns participating_admins and participating_students" do
        [@student, @ta, @teach].each { |usr| expect(@course.participants).to include(usr) }
      end

      it "uses date-based logic if requested" do
        expect(@course.participating_students_by_date).to include(@student)
        expect(@course.participants(by_date: true)).to include(@student)

        @course.reload
        @course.start_at = 2.days.from_now
        @course.conclude_at = 4.days.from_now
        @course.restrict_enrollments_to_course_dates = true
        @course.save!

        participants = @course.participants
        expect(participants).to include(@student)

        expect(@course.participating_students_by_date).not_to include(@student)
        expect(@course.participating_admins_by_date).to include(@ta)

        by_date = @course.participants(by_date: true)
        expect(by_date).not_to include(@student)
        expect(by_date).to include(@ta)

        @course.enrollment_term.set_overrides(@course.root_account, "TaEnrollment" => { start_at: 3.days.ago, end_at: 2.days.ago })
        @course.reload
        expect(@course.participants(by_date: true)).not_to include(@ta)
        expect(@course.participating_admins_by_date).not_to include(@ta)
      end
    end

    it "excludes some student when passed their id" do
      partic = @course.participants(excluded_user_ids: [@student.id])
      [@ta, @teach].each { |usr| expect(partic).to include(usr) }
      expect(partic).not_to include(@student)
    end
  end

  describe "enroll" do
    before :once do
      @course = Course.create(name: "some_name")
      @user = user_with_pseudonym
    end

    context "students" do
      before :once do
        @se = @course.enroll_student(@user)
      end

      it "is able to enroll a student" do
        expect(@se.user_id).to eql(@user.id)
        expect(@se.course_id).to eql(@course.id)
      end

      it "enrolls a student as creation_pending if the course isn't published" do
        expect(@se).to be_creation_pending
      end
    end

    context "tas" do
      before :once do
        Notification.create(name: "Enrollment Registration", category: "registration")
        @tae = @course.enroll_ta(@user)
      end

      it "is able to enroll a TA" do
        expect(@tae.user_id).to eql(@user.id)
        expect(@tae.course_id).to eql(@course.id)
      end

      it "enrolls a ta as invited if the course isn't published" do
        expect(@tae).to be_invited
        expect(@tae.messages_sent).to include("Enrollment Registration")
      end
    end

    context "teachers" do
      before :once do
        Notification.create(name: "Enrollment Registration", category: "registration")
        @te = @course.enroll_teacher(@user)
      end

      it "is able to enroll a teacher" do
        expect(@te.user_id).to eql(@user.id)
        expect(@te.course_id).to eql(@course.id)
      end

      it "enrolls a teacher as invited if the course isn't published" do
        expect(@te).to be_invited
        expect(@te.messages_sent).to include("Enrollment Registration")
      end
    end

    it "is able to enroll a designer" do
      @course.enroll_designer(@user)
      @de = @course.enrollments.where(type: "DesignerEnrollment").first
      expect(@de.user_id).to eql(@user.id)
      expect(@de.course_id).to eql(@course.id)
    end

    it "scopes correctly when including teachers from course" do
      account = @course.account
      @course.enroll_student(@user)
      scope = account.associated_courses.active.select([:id, :name]).eager_load(:teachers).joins(:teachers).where(enrollments: { workflow_state: "active" })
      sql = scope.to_sql
      expect(sql).to match(/"enrollments"\."type" = 'TeacherEnrollment'/)
    end
  end

  describe "#assignment_groups" do
    it "orders groups by position" do
      course_model
      @course.assignment_groups.create!(name: "B Group", position: 3)
      @course.assignment_groups.create!(name: "A Group", position: 2)
      @course.assignment_groups.create!(name: "C Group", position: 1)

      groups = @course.assignment_groups

      expect(groups[0].name).to eq("C Group")
      expect(groups[1].name).to eq("A Group")
      expect(groups[2].name).to eq("B Group")
    end

    it "orders groups by name when positions are equal" do
      course_model

      @course.assignment_groups.create!(name: "B Group", position: 1)
      @course.assignment_groups.create!(name: "A Group", position: 2)
      @course.assignment_groups.create!(name: "D Group", position: 3)
      @course.assignment_groups.create!(name: "C Group", position: 3)

      @course.reload
      expect(AssignmentGroup).to receive(:best_unicode_collation_key).with("assignment_groups.name").at_least(1).and_call_original
      groups = @course.assignment_groups

      expect(groups[0].name).to eq("B Group")
      expect(groups[1].name).to eq("A Group")
      expect(groups[2].name).to eq("C Group")
      expect(groups[3].name).to eq("D Group")
    end
  end

  describe "#score_to_grade" do
    it "maps scores to grades correctly" do
      default = GradingStandard.default_grading_standard
      expect(default.to_json).to eq([["A", 0.94], ["A-", 0.90], ["B+", 0.87], ["B", 0.84], ["B-", 0.80], ["C+", 0.77], ["C", 0.74], ["C-", 0.70], ["D+", 0.67], ["D", 0.64], ["D-", 0.61], ["F", 0.0]].to_json)
      course_model
      expect(@course.score_to_grade(95)).to be_nil
      @course.grading_standard_id = 0
      expect(@course.score_to_grade(1005)).to eql("A")
      expect(@course.score_to_grade(105)).to eql("A")
      expect(@course.score_to_grade(100)).to eql("A")
      expect(@course.score_to_grade(99)).to eql("A")
      expect(@course.score_to_grade(94)).to eql("A")
      expect(@course.score_to_grade(93.999)).to eql("A-")
      expect(@course.score_to_grade(93.001)).to eql("A-")
      expect(@course.score_to_grade(93)).to eql("A-")
      expect(@course.score_to_grade(92.999)).to eql("A-")
      expect(@course.score_to_grade(90)).to eql("A-")
      expect(@course.score_to_grade(89)).to eql("B+")
      expect(@course.score_to_grade(87)).to eql("B+")
      expect(@course.score_to_grade(86)).to eql("B")
      expect(@course.score_to_grade(85)).to eql("B")
      expect(@course.score_to_grade(83)).to eql("B-")
      expect(@course.score_to_grade(80)).to eql("B-")
      expect(@course.score_to_grade(79)).to eql("C+")
      expect(@course.score_to_grade(76)).to eql("C")
      expect(@course.score_to_grade(73)).to eql("C-")
      expect(@course.score_to_grade(71)).to eql("C-")
      expect(@course.score_to_grade(69)).to eql("D+")
      expect(@course.score_to_grade(67)).to eql("D+")
      expect(@course.score_to_grade(66)).to eql("D")
      expect(@course.score_to_grade(65)).to eql("D")
      expect(@course.score_to_grade(62)).to eql("D-")
      expect(@course.score_to_grade(60)).to eql("F")
      expect(@course.score_to_grade(59)).to eql("F")
      expect(@course.score_to_grade(0)).to eql("F")
      expect(@course.score_to_grade(-100)).to eql("F")
    end
  end

  describe "#gradebook_to_csv" do
    before :once do
      course_with_student active_all: true
      teacher_in_course active_all: true
    end

    it "generates gradebook csv" do
      @group = @course.assignment_groups.create!(name: "Some Assignment Group", group_weight: 100)
      @assignment = @course.assignments.create!(title: "Some Assignment", points_possible: 10, assignment_group: @group)
      @assignment.grade_student(@student, grade: "10", grader: @teacher)
      @assignment2 = @course.assignments.create!(title: "Some Assignment 2", points_possible: 10, assignment_group: @group)
      @course.recompute_student_scores
      @student.reload
      @course.reload

      csv = GradebookExporter.new(@course, @teacher).to_csv
      expect(csv).not_to be_nil
      rows = CSV.parse(csv, headers: true)
      expect(rows.length).to equal(2)
      expect(rows[0]["Unposted Final Score"]).to eq "(read only)"
      expect(rows[1]["Unposted Final Score"]).to eq "50.00"
      expect(rows[0]["Final Score"]).to eq "(read only)"
      expect(rows[1]["Final Score"]).to eq "50.00"
      expect(rows[0]["Unposted Current Score"]).to eq "(read only)"
      expect(rows[1]["Unposted Current Score"]).to eq "100.00"
      expect(rows[0]["Current Score"]).to eq "(read only)"
      expect(rows[1]["Current Score"]).to eq "100.00"
    end

    it "orders assignments and groups by position" do
      @assignment_group_1, @assignment_group_2 = [@course.assignment_groups.create!(name: "Some Assignment Group 1", group_weight: 100), @course.assignment_groups.create!(name: "Some Assignment Group 2", group_weight: 100)].sort_by(&:id)

      now = Time.zone.now

      g1a1 = @course.assignments.create!(title: "Assignment 01", due_at: now + 1.day, position: 3, assignment_group: @assignment_group_1, points_possible: 10)
      @course.assignments.create!(title: "Assignment 02", due_at: now + 1.day, position: 1, assignment_group: @assignment_group_1, points_possible: 10)
      @course.assignments.create!(title: "Assignment 03", due_at: now + 1.day, position: 2, assignment_group: @assignment_group_1)
      @course.assignments.create!(title: "Assignment 05", due_at: now + 4.days, position: 4, assignment_group: @assignment_group_1)
      @course.assignments.create!(title: "Assignment 04", due_at: now + 5.days, position: 5, assignment_group: @assignment_group_1)
      @course.assignments.create!(title: "Assignment 06", due_at: now + 7.days, position: 6, assignment_group: @assignment_group_1)
      @course.assignments.create!(title: "Assignment 07", due_at: now + 6.days, position: 7, assignment_group: @assignment_group_1)
      g2a1 = @course.assignments.create!(title: "Assignment 08", due_at: now + 8.days, position: 1, assignment_group: @assignment_group_2, points_possible: 10)
      @course.assignments.create!(title: "Assignment 09", due_at: now + 8.days, position: 9, assignment_group: @assignment_group_1)
      @course.assignments.create!(title: "Assignment 10", due_at: now + 8.days, position: 10, assignment_group: @assignment_group_2, points_possible: 10)
      @course.assignments.create!(title: "Assignment 12", due_at: now + 11.days, position: 11, assignment_group: @assignment_group_1)
      @course.assignments.create!(title: "Assignment 14", due_at: nil, position: 14, assignment_group: @assignment_group_1)
      @course.assignments.create!(title: "Assignment 11", due_at: now + 11.days, position: 11, assignment_group: @assignment_group_1)
      @course.assignments.create!(title: "Assignment 13", due_at: now + 11.days, position: 11, assignment_group: @assignment_group_1)
      @course.assignments.create!(title: "Assignment 99", position: 1, assignment_group: @assignment_group_1, submission_types: "not_graded")
      @course.recompute_student_scores
      @student.reload
      @course.reload

      g1a1.grade_student(@student, grade: 10, grader: @teacher)
      g2a1.grade_student(@student, grade: 5, grader: @teacher)

      csv = GradebookExporter.new(@course, @teacher).to_csv
      expect(csv).not_to be_nil
      rows = CSV.parse(csv, headers: true)
      expect(rows.length).to equal(2)
      assignments, groups = [], []
      rows.headers.each do |column|
        assignments << column.sub(/ \([0-9]+\)/, "") if /Assignment \d+/.match?(column)
        groups << column if column.include?("Some Assignment Group")
      end
      expect(assignments).to eq ["Assignment 02", "Assignment 03", "Assignment 01", "Assignment 05", "Assignment 04", "Assignment 06", "Assignment 07", "Assignment 09", "Assignment 11", "Assignment 12", "Assignment 13", "Assignment 14", "Assignment 08", "Assignment 10"]
      expect(groups).to eq [
        "Some Assignment Group 1 Current Points",
        "Some Assignment Group 1 Final Points",
        "Some Assignment Group 1 Current Score",
        "Some Assignment Group 1 Unposted Current Score",
        "Some Assignment Group 1 Final Score",
        "Some Assignment Group 1 Unposted Final Score",
        "Some Assignment Group 2 Current Points",
        "Some Assignment Group 2 Final Points",
        "Some Assignment Group 2 Current Score",
        "Some Assignment Group 2 Unposted Current Score",
        "Some Assignment Group 2 Final Score",
        "Some Assignment Group 2 Unposted Final Score"
      ]

      expect(rows[1]["Some Assignment Group 1 Current Score"]).to eq "100.00"
      expect(rows[1]["Some Assignment Group 1 Final Score"]).to eq "50.00"
      expect(rows[1]["Some Assignment Group 2 Current Score"]).to eq "50.00"
      expect(rows[1]["Some Assignment Group 2 Final Score"]).to eq "25.00"
    end

    it "handles nil assignment due_dates if the group and position are the same" do
      course_with_student(active_all: true)

      assignment_group = @course.assignment_groups.create!(name: "Some Assignment Group 1")

      now = Time.zone.now

      @course.assignments.create!(title: "Assignment 01", due_at: now + 1.day, position: 1, assignment_group:, points_possible: 10)
      @course.assignments.create!(title: "Assignment 02", due_at: nil, position: 1, assignment_group:, points_possible: 10)

      @course.recompute_student_scores
      @student.reload
      @course.reload

      csv = GradebookExporter.new(@course, @teacher).to_csv
      rows = CSV.parse(csv)
      assignments = rows[0].each_with_object([]) do |column, collection|
        collection << column.sub(/ \([0-9]+\)/, "") if /Assignment \d+/.match?(column)
      end

      expect(csv).not_to be_nil
      # make sure they retain the correct order
      expect(assignments).to eq ["Assignment 01", "Assignment 02"]
    end

    context "sort order" do
      before :once do
        course_with_teacher active_all: true
        _, zed, _ = ["Ned Ned", "Zed Zed", "Aardvark Aardvark"].map do |name|
          student_in_course(name:)
          @student
        end
        zed.update_attribute :sortable_name, "aaaaaa zed"

        test_student_enrollment = student_in_course(name: "Test Student")
        test_student_enrollment.type = "StudentViewEnrollment"
        test_student_enrollment.save!
      end

      it "alphabetizes by sortable name with the test student at the end" do
        csv = GradebookExporter.new(@course, @teacher).to_csv
        rows = CSV.parse(csv)
        expect([rows[2][0],
                rows[3][0],
                rows[4][0],
                rows[5][0]]).to eq ["aaaaaa zed", "Aardvark, Aardvark", "Ned, Ned", "Student, Test"]
      end
    end

    it "marks excused assignments" do
      a = @course.assignments.create! name: "asdf", points_possible: 10
      a.grade_student(@student, grader: @teacher, excuse: true)
      csv = CSV.parse(GradebookExporter.new(@course, @teacher).to_csv)
      _name, _id, _section, _sis_login_id, score, _ = csv[-1]
      expect(score).to eq "EX"
    end

    it "includes all section names in alphabetical order" do
      course_with_teacher(active_all: true)
      sections = []
      students = []
      ["COMPSCI 123 LEC 001", "COMPSCI 123 DIS 101", "COMPSCI 123 DIS 102"].each do |section_name|
        add_section(section_name)
        sections << @course_section
      end
      3.times { |i| students << student_in_section(sections[0], user: user_factory(name: "Student #{i}")) }

      @course.enroll_user(students[0], "StudentEnrollment", section: sections[1], enrollment_state: "active", allow_multiple_enrollments: true)
      @course.enroll_user(students[2], "StudentEnrollment", section: sections[1], enrollment_state: "active", allow_multiple_enrollments: true)
      @course.enroll_user(students[2], "StudentEnrollment", section: sections[2], enrollment_state: "active", allow_multiple_enrollments: true)

      csv = GradebookExporter.new(@course, @teacher).to_csv
      expect(csv).not_to be_nil
      rows = CSV.parse(csv)
      expect(rows.length).to equal(5)
      expect(rows[2][3]).to eq "COMPSCI 123 DIS 101 and COMPSCI 123 LEC 001"
      expect(rows[3][3]).to eq "COMPSCI 123 LEC 001"
      expect(rows[4][3]).to eq "COMPSCI 123 DIS 101, COMPSCI 123 DIS 102, and COMPSCI 123 LEC 001"
    end

    it "generates csv with final grade if enabled" do
      course_with_student(active_all: true)
      @course.grading_standard_id = 0
      @course.save!
      @group = @course.assignment_groups.create!(name: "Some Assignment Group", group_weight: 100)
      @assignment = @course.assignments.create!(title: "Some Assignment", points_possible: 10, assignment_group: @group)
      @assignment.grade_student(@student, grade: "10", grader: @teacher)
      @assignment2 = @course.assignments.create!(title: "Some Assignment 2", points_possible: 10, assignment_group: @group)
      @assignment2.grade_student(@student, grade: "8", grader: @teacher)
      @course.recompute_student_scores
      @student.reload
      @course.reload

      csv = GradebookExporter.new(@course, @teacher).to_csv
      expect(csv).not_to be_nil
      rows = CSV.parse(csv, headers: true)
      expect(rows.length).to equal(2)
      expect(rows[0]["Unposted Final Grade"]).to eq "(read only)"
      expect(rows[1]["Unposted Final Grade"]).to eq "A-"
      expect(rows[0]["Final Grade"]).to eq "(read only)"
      expect(rows[1]["Final Grade"]).to eq "A-"
      expect(rows[0]["Unposted Current Grade"]).to eq "(read only)"
      expect(rows[1]["Unposted Current Grade"]).to eq "A-"
      expect(rows[0]["Current Grade"]).to eq "(read only)"
      expect(rows[1]["Current Grade"]).to eq "A-"
      expect(rows[0]["Unposted Final Score"]).to eq "(read only)"
      expect(rows[1]["Unposted Final Score"]).to eq "90.00"
      expect(rows[0]["Final Score"]).to eq "(read only)"
      expect(rows[1]["Final Score"]).to eq "90.00"
      expect(rows[0]["Unposted Current Score"]).to eq "(read only)"
      expect(rows[1]["Unposted Current Score"]).to eq "90.00"
      expect(rows[0]["Current Score"]).to eq "(read only)"
      expect(rows[1]["Current Score"]).to eq "90.00"
    end

    describe "sis_ids" do
      before(:once) do
        @account = Account.create!(name: "A new root")
        course_factory(active_all: true, account: @account)
        @user1 = user_with_managed_pseudonym(active_all: true,
                                             name: "Brian",
                                             username: "brianp@instructure.com",
                                             account: @account,
                                             sis_user_id: "SISUSERID",
                                             integration_id: "int1")
        student_in_course(user: @user1)
        @user2 = user_with_pseudonym(active_all: true, name: "Cody", username: "cody@instructure.com", account: @account)
        student_in_course(user: @user2)
        @user3 = user_factory(active_all: true, name: "JT")
        student_in_course(user: @user3)
        @group = @course.assignment_groups.create!(name: "Some Assignment Group", group_weight: 100)
        @assignment = @course.assignments.create!(title: "Some Assignment", points_possible: 10, assignment_group: @group)
        @assignment.grade_student(@user1, grade: "10", grader: @teacher)
        @assignment.grade_student(@user2, grade: "9", grader: @teacher)
        @assignment.grade_student(@user3, grade: "9", grader: @teacher)
        @assignment2 = @course.assignments.create!(title: "Some Assignment 2", points_possible: 10, assignment_group: @group)
        @course.recompute_student_scores
        @course.reload
      end

      it "includes sis ids if enabled" do
        csv = GradebookExporter.new(@course, @teacher, include_sis_id: true).to_csv
        expect(csv).not_to be_nil
        rows = CSV.parse(csv)
        expect(rows.length).to eq 5
        expect(rows.first.length).to eq 19
        expect(rows[0][1]).to eq "ID"
        expect(rows[0][2]).to eq "SIS User ID"
        expect(rows[0][3]).to eq "SIS Login ID"
        expect(rows[0][4]).to eq "Section"
        expect(rows[1][2]).to be_nil
        expect(rows[1][3]).to be_nil
        expect(rows[1][4]).to be_nil
        expect(rows[1][-1]).to eq "(read only)"
        expect(rows[2][1]).to eq @user1.id.to_s
        expect(rows[2][2]).to eq "SISUSERID"
        expect(rows[2][3]).to eq @user1.pseudonym.unique_id
        expect(rows[3][1]).to eq @user2.id.to_s
        expect(rows[3][2]).to be_nil
        expect(rows[3][3]).to eq @user2.pseudonym.unique_id
        expect(rows[4][1]).to eq @user3.id.to_s
        expect(rows[4][2]).to be_nil
        expect(rows[4][3]).to be_nil
      end

      it "includes integration ids if enabled" do
        @account.settings[:include_integration_ids_in_gradebook_exports] = true
        @account.save!
        csv = GradebookExporter.new(@course, @teacher, include_sis_id: true).to_csv
        rows = CSV.parse(csv)
        expect(rows.first.length).to eq 20
        expect(rows[0][1]).to eq "ID"
        expect(rows[0][2]).to eq "SIS User ID"
        expect(rows[0][3]).to eq "SIS Login ID"
        expect(rows[0][4]).to eq "Integration ID"
        expect(rows[2][1]).to eq @user1.id.to_s
        expect(rows[2][2]).to eq "SISUSERID"
        expect(rows[2][4]).to eq "int1"
      end
    end

    it "includes primary domain if a trust exists" do
      course_factory(active_all: true)
      @user1 = user_with_pseudonym(active_all: true, name: "Brian", username: "brianp@instructure.com")
      student_in_course(user: @user1)
      account2 = account_model
      @user2 = user_with_pseudonym(active_all: true, name: "Cody", username: "cody@instructure.com", account: account2)
      student_in_course(user: @user2)
      @user3 = user_factory(active_all: true, name: "JT")
      student_in_course(user: @user3)
      @user1.pseudonym.sis_user_id = "SISUSERID"
      @user1.pseudonym.save!
      @user2.pseudonym.sis_user_id = "SISUSERID"
      @user2.pseudonym.save!
      @course.reload
      allow(@course.root_account).to receive(:trust_exists?).and_return(true)
      allow_any_instantiation_of(@course.root_account).to receive(:trusted_account_ids).and_return([account2.id])
      allow_any_instantiation_of(@user2.pseudonyms.first).to receive(:works_for_account?).and_return(true)
      expect(HostUrl).to receive(:context_host).with(@course.root_account).and_return("school1")
      expect(HostUrl).to receive(:context_host).with(account2).and_return("school2")

      csv = GradebookExporter.new(@course, @teacher, include_sis_id: true).to_csv
      expect(csv).not_to be_nil
      rows = CSV.parse(csv)
      expect(rows.length).to eq 5
      expect(rows[0][1]).to eq "ID"
      expect(rows[0][2]).to eq "SIS User ID"
      expect(rows[0][3]).to eq "SIS Login ID"
      expect(rows[0][4]).to eq "Root Account"
      expect(rows[0][5]).to eq "Section"
      expect(rows[1][2]).to be_nil
      expect(rows[1][3]).to be_nil
      expect(rows[1][4]).to be_nil
      expect(rows[1][5]).to be_nil
      expect(rows[2][1]).to eq @user1.id.to_s
      expect(rows[2][2]).to eq "SISUSERID"
      expect(rows[2][3]).to eq @user1.pseudonym.unique_id
      expect(rows[2][4]).to eq "school1"
      expect(rows[3][1]).to eq @user2.id.to_s
      expect(rows[3][2]).to eq "SISUSERID"
      expect(rows[3][3]).to eq @user2.pseudonym.unique_id
      expect(rows[3][4]).to eq "school2"
      expect(rows[4][1]).to eq @user3.id.to_s
      expect(rows[4][2]).to be_nil
      expect(rows[4][3]).to be_nil
      expect(rows[4][4]).to be_nil
    end

    it "can include concluded enrollments" do
      e = course_with_student active_all: true
      e.update_attribute :workflow_state, "completed"

      expect(GradebookExporter.new(@course, @teacher).to_csv).not_to include @student.name

      @teacher.preferences[:gradebook_settings] =
        { @course.id =>
          {
            "show_inactive_enrollments" => "false",
            "show_concluded_enrollments" => "true"
          } }
      @teacher.save!
      expect(GradebookExporter.new(@course, @teacher).to_csv).to include @student.name
    end

    context "accumulated points" do
      before :once do
        a = @course.assignments.create! title: "Blah", points_possible: 10
        a.grade_student @student, grade: 8, grader: @teacher
      end

      it "includes points for unweighted courses" do
        csv = CSV.parse(GradebookExporter.new(@course, @teacher).to_csv, headers: true)
        expect(csv[0]["Assignments Current Points"]).to eq "(read only)"
        expect(csv[1]["Assignments Current Points"]).to eq "8.00"
        expect(csv[0]["Assignments Final Points"]).to eq "(read only)"
        expect(csv[1]["Assignments Final Points"]).to eq "8.00"
        expect(csv[0]["Current Points"]).to eq "(read only)"
        expect(csv[1]["Current Points"]).to eq "8.00"
        expect(csv[0]["Final Points"]).to eq "(read only)"
        expect(csv[1]["Final Points"]).to eq "8.00"
      end

      it "doesn't include points for weighted courses" do
        @course.update_attribute(:group_weighting_scheme, "percent")
        csv = CSV.parse(GradebookExporter.new(@course, @teacher).to_csv)
        expect(csv[0][-8]).not_to eq "Assignments Current Points"
        expect(csv[0][-7]).not_to eq "Assignments Final Points"
        expect(csv[0][-4]).not_to eq "Current Points"
        expect(csv[0][-3]).not_to eq "Final Points"
      end
    end

    it "only includes students once" do
      # students might have multiple enrollments in a course
      course_factory(active_all: true)
      @user1 = user_with_pseudonym(active_all: true, name: "Brian", username: "brianp@instructure.com")
      student_in_course(user: @user1)
      @user2 = user_with_pseudonym(active_all: true, name: "Cody", username: "cody@instructure.com")
      student_in_course(user: @user2)
      @s2 = @course.course_sections.create!(name: "section2")
      StudentEnrollment.create!(user: @user1, course: @course, course_section: @s2)
      @course.reload
      csv = GradebookExporter.new(@course, @teacher, include_sis_id: true).to_csv
      rows = CSV.parse(csv)
      expect(rows.length).to eq 4
    end

    it "includes manual posting if any assignments are manually-posted" do
      course_factory(active_all: true)
      @user1 = user_with_pseudonym(active_all: true, name: "Brian", username: "brianp@instructure.com")
      student_in_course(user: @user1)
      @user2 = user_with_pseudonym(active_all: true, name: "Cody", username: "cody@instructure.com")
      student_in_course(user: @user2)
      @user3 = user_factory(active_all: true, name: "JT")
      student_in_course(user: @user3)
      @user1.pseudonym.sis_user_id = "SISUSERID"
      @user1.pseudonym.save!
      @group = @course.assignment_groups.create!(name: "Some Assignment Group", group_weight: 100)
      @assignment = @course.assignments.create!(title: "Some Assignment", points_possible: 10, assignment_group: @group)
      @assignment.ensure_post_policy(post_manually: true)
      @assignment.grade_student(@user1, grade: "10", grader: @teacher)
      @assignment.grade_student(@user2, grade: "9", grader: @teacher)
      @assignment.grade_student(@user3, grade: "9", grader: @teacher)
      @assignment2 = @course.assignments.create!(title: "Some Assignment 2", points_possible: 10, assignment_group: @group)
      @assignment2.ensure_post_policy(post_manually: false)
      @course.recompute_student_scores
      @course.reload

      csv = GradebookExporter.new(@course, @teacher, include_sis_id: true).to_csv
      expect(csv).not_to be_nil
      rows = CSV.parse(csv)
      expect(rows.length).to eq 6
      expect(rows[0][1]).to eq "ID"
      expect(rows[0][2]).to eq "SIS User ID"
      expect(rows[0][3]).to eq "SIS Login ID"
      expect(rows[0][4]).to eq "Section"
      expect(rows[1][0]).to be_nil
      expect(rows[1][5]).to eq "Manual Posting"
      expect(rows[1][6]).to be_nil
      expect(rows[2][2]).to be_nil
      expect(rows[2][3]).to be_nil
      expect(rows[2][4]).to be_nil
      expect(rows[2][-1]).to eq "(read only)"
      expect(rows[3][1]).to eq @user1.id.to_s
      expect(rows[3][2]).to eq "SISUSERID"
      expect(rows[3][3]).to eq @user1.pseudonym.unique_id
      expect(rows[4][1]).to eq @user2.id.to_s
      expect(rows[4][2]).to be_nil
      expect(rows[4][3]).to eq @user2.pseudonym.unique_id
      expect(rows[5][1]).to eq @user3.id.to_s
      expect(rows[5][2]).to be_nil
      expect(rows[5][3]).to be_nil
    end

    it "only includes students from the appropriate section for a section limited teacher" do
      course_factory(active_all: true)
      teacher_in_course(active_all: true)
      @teacher.enrollments.first.update_attribute(:limit_privileges_to_course_section, true)
      @section = @course.course_sections.create!(name: "section 2")
      @user1 = user_with_pseudonym(active_all: true, name: "Brian", username: "brianp@instructure.com")
      @section.enroll_user(@user1, "StudentEnrollment", "active")
      @user2 = user_with_pseudonym(active_all: true, name: "Jeremy", username: "jeremy@instructure.com")
      @course.enroll_student(@user2)

      csv = GradebookExporter.new(@course, @teacher).to_csv
      expect(csv).not_to be_nil
      rows = CSV.parse(csv)
      # two header rows, and one student row
      expect(rows.length).to eq 3
      expect(rows[2][1]).to eq @user2.id.to_s
    end

    it "shows gpa_scale grades instead of points" do
      a = @course.assignments.create! grading_type: "gpa_scale",
                                      points_possible: 10,
                                      title: "blah"
      a.publish
      a.grade_student(@student, grade: "C", grader: @teacher)
      rows = CSV.parse(GradebookExporter.new(@course, @teacher).to_csv)
      expect(rows[2][4]).to eql "C"
    end

    context "differentiated assignments" do
      def setup_DA
        @course_section = @course.course_sections.create
        user_attrs = [{ name: "student1" }, { name: "student2" }, { name: "student3" }]
        @student1, @student2, @student3 = create_users(user_attrs, return_type: :record)
        @assignment = @course.assignments.create!(title: "a1", only_visible_to_overrides: true)
        @course.enroll_student(@student3, enrollment_state: "active")
        @section = @course.course_sections.create!(name: "section1")
        @section2 = @course.course_sections.create!(name: "section2")
        student_in_section(@section, user: @student1)
        student_in_section(@section2, user: @student2)
        create_section_override_for_assignment(@assignment, { course_section: @section })
        @assignment2 = @course.assignments.create!(title: "a2", only_visible_to_overrides: true)
        create_section_override_for_assignment(@assignment2, { course_section: @section2 })
        @course.reload
      end

      before :once do
        course_with_teacher(active_all: true)
        setup_DA
        @assignment.grade_student(@student1, grade: "3", grader: @teacher)
        @assignment2.grade_student(@student2, grade: "3", grader: @teacher)
      end

      it "inserts N/A for non-visible assignments" do
        csv = GradebookExporter.new(@course, @teacher).to_csv
        expect(csv).not_to be_nil
        rows = CSV.parse(csv)
        expect(rows[2][4]).to eq "3.00"
        expect(rows[2][5]).to eq "N/A"

        expect(rows[3][4]).to eq "N/A"
        expect(rows[3][5]).to eq "3.00"

        expect(rows[4][4]).to eq "N/A"
        expect(rows[4][5]).to eq "N/A"
      end
    end
  end

  describe "#gradebook_to_csv_in_background" do
    context "sharding" do
      specs_require_sharding

      it "works for cross-shard users for courses on birth shard" do
        s3_storage!

        @shard1.activate do
          @shard1_user = user_factory(active_all: true)
        end

        Shard.default.activate do
          student_in_course(active_all: true)
          @attachment_id = @course.gradebook_to_csv_in_background("asdf", @shard1_user)[:attachment_id]
        end

        @shard1.activate do
          expect do
            Attachment.find(@attachment_id).public_download_url
          end.not_to raise_error
        end
      end
    end

    it "create_attachment uses inst-fs if inst-fs is enabled" do
      @uuid = "1234-abcd"
      allow(InstFS).to receive_messages(direct_upload: @uuid, enabled?: true)
      @user = user_factory(active_all: true)
      student_in_course(active_all: true)

      attachment = @user.attachments.build
      attachment.content_type = "text/csv"
      attachment.file_state = "hidden"
      attachment.filename = "exported file"
      attachment.save!

      @course.create_attachment(attachment, "some, csv, data, up, in, here")
      expect(attachment.instfs_uuid).to eq(@uuid)
    end
  end

  describe "#update_account_associations" do
    it "updates account associations correctly" do
      account1 = Account.create!(name: "first")
      account2 = Account.create!(name: "second")

      @c = Course.create!(account: account1)
      expect(@c.associated_accounts.length).to be(1)
      expect(@c.associated_accounts.first).to eql(account1)

      @c.account = account2
      @c.save!
      @c.reload
      expect(@c.associated_accounts.length).to be(1)
      expect(@c.associated_accounts.first).to eql(account2)
    end

    it "acts like it's associated to its account and root account, even if associations are busted" do
      account1 = Account.default.sub_accounts.create!
      c = account1.courses.create!
      c.course_account_associations.scope.delete_all
      expect(c.associated_accounts).to eq [account1, Account.default]
    end

    it "is reentrant" do
      Course.skip_updating_account_associations do
        Course.skip_updating_account_associations { nil }
        expect(Course.skip_updating_account_associations?).to be_truthy
      end
    end
  end

  describe "#tabs_available" do
    context "teachers" do
      before :once do
        course_with_teacher(active_all: true)
      end

      let_once(:default_tab_ids) { Course.default_tabs.pluck(:id) }

      it "returns the defaults if nothing specified" do
        tab_ids = @course.tabs_available(@user).pluck(:id)
        expect(tab_ids).to eql(default_tab_ids)
      end

      it "returns K-6 tabs if feature flag is enabled for teachers" do
        @course.enable_feature!(:canvas_k6_theme)
        tabs = @course.tabs_available(@user)
        expect(tabs.count { |t| !t[:hidden] }).to eq 5
        expect(tabs.count { |t| t[:hidden] }).to eq 12
      ensure
        @course.disable_feature!(:canvas_k6_theme)
      end

      it "returns Accessibility tab if feature flag is enabled for teachers" do
        @course.root_account.enable_feature!(:a11y_checker)
        @course.enable_feature!(:a11y_checker_eap)
        tabs = @course.tabs_available(@user)

        # Checks that Accessibility tab is at the end of the tabs (except for Settings tab)
        settings_tab_index = tabs.pluck(:id).index(Course::TAB_SETTINGS)
        accessibility_tab_index = tabs.pluck(:id).index(Course::TAB_ACCESSIBILITY)
        expect(accessibility_tab_index).to eq(settings_tab_index - 1)
      ensure
        @course.disable_feature!(:a11y_checker_eap)
        @course.root_account.disable_feature!(:a11y_checker)
      end

      it "returns Accessibility tab if a11y_checker_ga1 feature flag is enabled for teachers" do
        @course.root_account.enable_feature!(:a11y_checker_ga1)
        tabs = @course.tabs_available(@user)

        # Checks that Accessibility tab is at the end of the tabs (except for Settings tab)
        settings_tab_index = tabs.pluck(:id).index(Course::TAB_SETTINGS)
        accessibility_tab_index = tabs.pluck(:id).index(Course::TAB_ACCESSIBILITY)
        expect(accessibility_tab_index).to eq(settings_tab_index - 1)
      ensure
        @course.root_account.disable_feature!(:a11y_checker_ga1)
      end

      it "defaults tab configuration to an empty array" do
        course = Course.new
        expect(course.tab_configuration).to eq []
      end

      it "overwrites the order of tabs if configured" do
        @course.tab_configuration = [{ id: Course::TAB_FILES }]
        available_tabs = @course.tabs_available(@user).pluck(:id)
        custom_tabs    = @course.tab_configuration.pluck(:id)
        expected_tabs  = (custom_tabs + default_tab_ids).uniq
        # Home tab always comes first
        home_tab = default_tab_ids[0]
        expected_tabs.insert(0, expected_tabs.delete(home_tab))

        expect(available_tabs).to eq expected_tabs
        expect(available_tabs.length).to eq default_tab_ids.length
      end

      it "does not blow up if somehow nils got in there" do
        course = Course.new
        course.tab_configuration = [{ "id" => 1 }, nil]
        expect(course.tab_configuration).to eq [{ "id" => 1 }]
      end

      it "removes ids for tabs not in the default list" do
        @course.tab_configuration = [{ "id" => 912 }]
        expect(@course.tabs_available(@user).pluck(:id)).not_to include(912)
        tab_ids = @course.tabs_available(@user).pluck(:id)
        expect(tab_ids).to eql(default_tab_ids)
        expect(tab_ids.length).to be > 0
        expect(@course.tabs_available(@user).filter_map { |t| t[:label] }.length).to eql(tab_ids.length)
      end

      describe "nav menu links" do
        before do
          @course.root_account.enable_feature!(:nav_menu_links)
          link
        end

        let(:link) do
          NavMenuLink.create!(
            context: @course,
            course_nav: true,
            label: "External Resource",
            url: "https://example.com"
          )
        end

        it "includes nav menu link tabs when feature flag is enabled" do
          tabs = @course.tabs_available(@user, include_external: true)
          nav_link_tab = tabs.find { |t| t[:id] == "nav_menu_link_#{link.id}" }

          expect(nav_link_tab[:label]).to eq("External Resource")
          expect(nav_link_tab[:href]).to eq(:nav_menu_link_url)
          expect(nav_link_tab[:args]).to eq(["https://example.com"])
          expect(nav_link_tab[:external]).to be true
          expect(nav_link_tab[:target]).to eq("_blank")
        end

        it "does not include nav menu links when feature flag is disabled" do
          @course.root_account.disable_feature!(:nav_menu_links)
          tabs = @course.tabs_available(@user)
          expect(tabs.pluck(:id)).not_to include("nav_menu_link_#{link.id}")
        end

        it "does not include nav menu links when include_external is false" do
          tabs = @course.tabs_available(@user, include_external: false)
          expect(tabs.pluck(:id)).not_to include("nav_menu_link_#{link.id}")
        end

        it "puts nav menu links in the correct place" do
          @course.tab_configuration = [
            { "id" => Course::TAB_HOME },
            { "id" => Course::TAB_ASSIGNMENTS },
            { "id" => "nav_menu_link_#{link.id}" }
          ]
          @course.save!
          tabs = @course.tabs_available(@user)
          expect(tabs.pluck(:id)[0...3]).to eq([
                                                 Course::TAB_HOME,
                                                 Course::TAB_ASSIGNMENTS,
                                                 "nav_menu_link_#{link.id}",
                                               ])
        end

        it "shows hidden nav menu link tabs to admins but not students" do
          @course.tab_configuration = [
            { "id" => Course::TAB_HOME },
            { "id" => Course::TAB_ASSIGNMENTS },
            { "id" => "nav_menu_link_#{link.id}", "hidden" => true }
          ]
          @course.save!

          # Teachers/admins can see hidden nav menu links (like regular tabs)
          tabs = @course.tabs_available(@teacher)
          nav_link_tab = tabs.find { |t| t[:id] == "nav_menu_link_#{link.id}" }
          expect(nav_link_tab).to be_present
          expect(nav_link_tab[:hidden]).to be true

          # Students cannot see hidden nav menu links
          student_in_course(active_all: true)
          tabs = @course.tabs_available(@student)
          expect(tabs.pluck(:id)).not_to include("nav_menu_link_#{link.id}")
        end

        context "for K5 subject courses" do
          before do
            toggle_k5_setting(@course.account)
            @course.tab_configuration = [
              { "id" => "nav_menu_link_#{link.id}", "hidden" => true }
            ]
            @course.save!
          end

          context "course_subject_tabs sidebar" do
            it "shows hidden tab to admins" do
              tabs = @course.tabs_available(@teacher, course_subject_tabs: true, include_external: true)
              nav_link_tab = tabs.find { |t| t[:id] == "nav_menu_link_#{link.id}" }
              expect(nav_link_tab).to be_present
              expect(nav_link_tab[:hidden]).to be true
            end

            it "hides hidden tab from students" do
              student_in_course(active_all: true)
              student_tabs = @course.tabs_available(@student, course_subject_tabs: true, include_external: true)
              expect(student_tabs.pluck(:id)).not_to include("nav_menu_link_#{link.id}")
            end

            it "shows visible tab to students" do
              @course.tab_configuration = []
              @course.save!
              student_in_course(active_all: true)
              student_tabs = @course.tabs_available(@student, course_subject_tabs: true, include_external: true)
              expect(student_tabs.pluck(:id)).to include("nav_menu_link_#{link.id}")
            end
          end

          context "regular left-nav settings page" do
            # include_external: true is required here (unlike non-K5 tests)
            # because the K5 code path starts from tabs=[] and nav_menu_link
            # tabs only reach the list via the external_tabs append.
            it "shows hidden tab to admins" do
              tabs = @course.tabs_available(@teacher, include_external: true)
              nav_link_tab = tabs.find { |t| t[:id] == "nav_menu_link_#{link.id}" }
              expect(nav_link_tab).to be_present
              expect(nav_link_tab[:hidden]).to be true
            end

            it "hides hidden tab from students" do
              student_in_course(active_all: true)
              student_tabs = @course.tabs_available(@student, include_external: true)
              expect(student_tabs.pluck(:id)).not_to include("nav_menu_link_#{link.id}")
            end

            it "shows visible tab to students" do
              @course.tab_configuration = []
              @course.save!
              student_in_course(active_all: true)
              student_tabs = @course.tabs_available(@student, include_external: true)
              expect(student_tabs.pluck(:id)).to include("nav_menu_link_#{link.id}")
            end
          end
        end

        it "includes link_context_type in tab_configuration" do
          l2 = NavMenuLink.create!(context: @course.account, course_nav: true, url: "https://example.com", label: "l2")
          @course.tab_configuration = [
            { "id" => Course::TAB_HOME },
            { "id" => "nav_menu_link_#{link.id}" },
            { "id" => "nav_menu_link_#{l2.id}" },
          ]
          @course.save!

          tabs = @course.tabs_available(@teacher)
          expect(tabs[1][:id]).to eq("nav_menu_link_#{link.id}")
          expect(tabs[1][:link_context_type]).to eq("course")

          expect(tabs[2][:id]).to eq("nav_menu_link_#{l2.id}")
          expect(tabs[2][:link_context_type]).to eq("account")
          expect(tabs[2][:label]).to eq("l2")
        end
      end

      it "does not hide tabs for completed teacher enrollments" do
        @user.enrollments.where(course_id: @course).first.complete!
        tab_ids = @course.tabs_available(@user).pluck(:id)
        expect(tab_ids).to eql(default_tab_ids)
      end

      it "shows people tab with granular permissions if hidden" do
        @course.tab_configuration = [{
          id: Course::TAB_PEOPLE,
          label: "People",
          css_class: "people",
          href: :course_users_path,
          hidden: true
        }]
        tab_ids = @course.tabs_available(@user).pluck(:id)
        expect(tab_ids).to include(Course::TAB_PEOPLE)
      end

      it "enables the home tab and puts it first if it was hidden" do
        @course.tab_configuration = [
          { id: Course::TAB_PEOPLE },
          { id: Course::TAB_ASSIGNMENTS },
          { id: Course::TAB_HOME, hidden: true }
        ]
        available_tabs = @course.tabs_available(@user)
        expect(available_tabs.pluck(:id)[0]).to eq(Course::TAB_HOME)
        expect(available_tabs.select { |t| t[:hidden] }).to be_empty
      end

      describe "with canvas_for_elementary account setting on" do
        context "homeroom course" do
          before :once do
            toggle_k5_setting(@course.account)
            @course.homeroom_course = true
            @course.save!
          end

          it "hides most tabs for homeroom courses" do
            tab_ids = @course.tabs_available(@user).pluck(:id)
            expect(tab_ids).to eq [Course::TAB_SYLLABUS, Course::TAB_PEOPLE, Course::TAB_FILES, Course::TAB_SETTINGS]
          end

          it "renames the syllabus tab to important info" do
            syllabus_tab = @course.tabs_available(@user).find { |t| t[:id] == Course::TAB_SYLLABUS }
            expect(syllabus_tab[:label]).to eq("Important Info")
          end
        end

        context "subject course" do
          before :once do
            toggle_k5_setting(@course.account)
          end

          it "returns default course tabs without home if course_subject_tabs option is not passed" do
            course_elementary_nav_tabs = default_tab_ids.reject { |id| id == Course::TAB_HOME }
            length = course_elementary_nav_tabs.length
            tab_ids = @course.tabs_available(@user).pluck(:id)
            expect(tab_ids).to eql(course_elementary_nav_tabs)
            expect(tab_ids.length).to eql(length)
          end

          it "renames the syllabus tab to important info" do
            syllabus_tab = @course.tabs_available(@user).find { |t| t[:id] == Course::TAB_SYLLABUS }
            expect(syllabus_tab[:label]).to eq("Important Info")
          end

          context "with course_subject_tabs option" do
            it "returns subject tabs only by default" do
              length = Course.course_subject_tabs.length
              tab_ids = @course.tabs_available(@user, course_subject_tabs: true).pluck(:id)
              expect(tab_ids).to eql(Course.course_subject_tabs.pluck(:id))
              expect(tab_ids.length).to eql(length)
            end

            it "respects saved tab configuration ordering" do
              @course.tab_configuration = [
                { id: Course::TAB_HOME },
                { id: Course::TAB_MODULES },
                { id: Course::TAB_GRADES },
                { id: Course::TAB_SETTINGS },
                { id: Course::TAB_GROUPS },
              ]
              available_tabs = @course.tabs_available(@user, course_subject_tabs: true).pluck(:id)
              expected_tabs = [
                Course::TAB_HOME,
                Course::TAB_SCHEDULE,
                Course::TAB_MODULES,
                Course::TAB_GRADES,
                Course::TAB_GROUPS
              ]

              expect(available_tabs).to eq expected_tabs
            end

            it "includes modules tab even if there's no modules" do
              course_with_student_logged_in(active_all: true)
              tab_ids = @course.tabs_available(@student, course_subject_tabs: true).pluck(:id)
              expect(tab_ids).to eq [Course::TAB_HOME, Course::TAB_SCHEDULE, Course::TAB_MODULES, Course::TAB_GRADES]
            end

            it "includes groups if the user is a student and there are active groups" do
              course_with_student_logged_in(active_all: true)
              @course.groups.create!
              tab_ids = @course.tabs_available(@student, course_subject_tabs: true).pluck(:id)
              expect(tab_ids).to include Course::TAB_GROUPS
            end

            it "doesn't include groups if the user is a student and there are no active groups" do
              course_with_student_logged_in(active_all: true)
              tab_ids = @course.tabs_available(@student, course_subject_tabs: true).pluck(:id)
              expect(tab_ids).not_to include Course::TAB_GROUPS
            end

            it "includes groups if the user is a teacher, even if there are no active groups" do
              tab_ids = @course.tabs_available(@teacher, course_subject_tabs: true).pluck(:id)
              expect(tab_ids).to include Course::TAB_GROUPS
            end
          end

          context "public k5 subject" do
            before :once do
              @course.update(is_public: true, indexed: true)
              @course.groups.create!
            end

            it "does not show groups tabs without a current user" do
              tab_ids = @course.tabs_available(nil, course_subject_tabs: true).pluck(:id)
              expect(tab_ids).not_to include(Course::TAB_GROUPS)
            end

            it "does not show groups tabs to a user not enrolled in the class" do
              user_factory
              tab_ids = @course.tabs_available(@user, course_subject_tabs: true).pluck(:id)
              expect(tab_ids).not_to include(Course::TAB_GROUPS)
            end

            it "shows the groups tab to an enrolled user" do
              @course.enroll_student(user_factory).accept!
              tab_ids = @course.tabs_available(@user, course_subject_tabs: true).pluck(:id)
              expect(tab_ids).to include(Course::TAB_GROUPS)
            end
          end
        end
      end

    end

    context "students" do
      before do
        course_with_student(active_all: true)
      end

      it "returns K-6 tabs if feature flag is enabled for students" do
        @course.enable_feature!(:canvas_k6_theme)
        tab_ids = @course.tabs_available(@user).pluck(:id)
        expect(tab_ids).to eq [Course::TAB_HOME, Course::TAB_GRADES]
      ensure
        @course.disable_feature!(:canvas_k6_theme)
      end

      it "hides unused tabs if not an admin" do
        tab_ids = @course.tabs_available(@user).pluck(:id)
        expect(tab_ids).not_to include(Course::TAB_SETTINGS)
        expect(tab_ids.length).to be > 0
      end

      it "hides people tab with granular permissions if hidden" do
        @course.tab_configuration = [{
          id: Course::TAB_PEOPLE,
          label: "People",
          css_class: "people",
          href: :course_users_path,
          hidden: true
        }]
        tab_ids = @course.tabs_available(@user).pluck(:id)
        expect(tab_ids).not_to include(Course::TAB_PEOPLE)
      end

      it "shows grades tab for students" do
        tab_ids = @course.tabs_available(@user).pluck(:id)
        expect(tab_ids).to include(Course::TAB_GRADES)
      end

      # no spec for student homeroom because students should never navigate to the homeroom course
    end
  end

  describe "#tab_hidden?" do
    before :once do
      course_model
    end

    it "does not have any hidden tabs by default" do
      Course.default_tabs.each do |tab|
        expect(@course.tab_hidden?(tab[:id])).to be_falsey
      end
    end

    it "hides certain tabs when canvas_k6_theme feature flag is enabled" do
      @course.enable_feature!(:canvas_k6_theme)
      Course.default_tabs.each do |tab|
        hidden = !Course::CANVAS_K6_TAB_IDS.include?(tab[:id])
        expect(@course.tab_hidden?(tab[:id])).to(hidden ? be_truthy : be_falsey)
      end
    ensure
      @course.disable_feature!(:canvas_k6_theme)
    end
  end

  describe "scoping" do
    it "searches by multiple fields" do
      c1 = Course.new
      c1.root_account = Account.create
      c1.name = "name1"
      c1.sis_source_id = "sisid1"
      c1.course_code = "code1"
      c1.save
      c2 = Course.new
      c2.root_account = Account.create
      c2.name = "name2"
      c2.course_code = "code2"
      c2.sis_source_id = "sisid2"
      c2.save
      expect(Course.name_like("name1").map(&:id)).to eq [c1.id]
      expect(Course.name_like("sisid2").map(&:id)).to eq [c2.id]
      expect(Course.name_like("code1").map(&:id)).to eq [c1.id]
    end
  end

  describe "#manageable_by_user" do
    it "includes courses associated with the user's active accounts" do
      account = Account.create!
      sub_account = Account.create!(parent_account: account)
      sub_sub_account = Account.create!(parent_account: sub_account)
      user = account_admin_user(account: sub_account)
      course = Course.create!(account: sub_sub_account)

      expect(Course.manageable_by_user(user.id).map(&:id)).to include(course.id)

      user.account_users.first.destroy!
      expect(Course.manageable_by_user(user.id)).not_to be_exists
    end

    it "includes courses the user is actively enrolled in as a teacher" do
      course = Course.create
      user = user_with_pseudonym
      course.enroll_teacher(user)
      e = course.teacher_enrollments.first
      e.accept

      expect(Course.manageable_by_user(user.id).map(&:id)).to include(course.id)
    end

    it "includes courses the user is actively enrolled in as a ta" do
      course = Course.create
      user = user_with_pseudonym
      course.enroll_ta(user)
      e = course.ta_enrollments.first
      e.accept

      expect(Course.manageable_by_user(user.id).map(&:id)).to include(course.id)
    end

    it "includes courses the user is actively enrolled in as a designer" do
      course = Course.create
      user = user_with_pseudonym
      course.enroll_designer(user).accept

      expect(Course.manageable_by_user(user.id).map(&:id)).to include(course.id)
    end

    it "does not include courses the user is enrolled in when the enrollment is non-active" do
      course = Course.create
      user = user_with_pseudonym
      course.enroll_teacher(user)
      e = course.teacher_enrollments.first

      # it's only invited at this point
      expect(Course.manageable_by_user(user.id)).to be_empty

      e.destroy
      expect(Course.manageable_by_user(user.id)).to be_empty
    end

    it "does not include deleted courses the user was enrolled in" do
      course = Course.create
      user = user_with_pseudonym
      course.enroll_teacher(user)
      e = course.teacher_enrollments.first
      e.accept

      course.destroy
      expect(Course.manageable_by_user(user.id)).to be_empty
    end
  end

  context "conclusions" do
    it "grants concluded users read but not participate" do
      enrollment = course_with_student(active_all: 1)
      @course.reload

      # active
      expect(@course.rights_status(@user, :read, :participate_as_student)).to eq({ read: true, participate_as_student: true })
      @course.clear_permissions_cache(@user)

      # soft conclusion
      enrollment.start_at = 4.days.ago
      enrollment.end_at = 2.days.ago
      enrollment.save!
      @course.reload
      @user.reload
      @user.cached_currentish_enrollments

      expect(enrollment.reload.state).to eq :active
      expect(enrollment.state_based_on_date).to eq :completed
      expect(enrollment).not_to be_participating_student

      expect(@course.rights_status(@user, :read, :participate_as_student)).to eq({ read: true, participate_as_student: false })
      @course.clear_permissions_cache(@user)

      # hard enrollment conclusion
      enrollment.start_at = enrollment.end_at = nil
      enrollment.workflow_state = "completed"
      enrollment.save!
      @course.reload
      @user.reload
      @user.cached_currentish_enrollments
      expect(enrollment.state).to eq :completed
      expect(enrollment.state_based_on_date).to eq :completed

      expect(@course.rights_status(@user, :read, :participate_as_student)).to eq({ read: true, participate_as_student: false })
      @course.clear_permissions_cache(@user)

      # course conclusion
      enrollment.workflow_state = "active"
      enrollment.save!
      @course.reload
      @course.complete!
      @user.reload
      @user.cached_currentish_enrollments
      enrollment.reload
      expect(enrollment.state).to eq :completed
      expect(enrollment.state_based_on_date).to eq :completed

      expect(@course.rights_status(@user, :read, :participate_as_student)).to eq({ read: true, participate_as_student: false })
    end
  end

  describe "#inherited_assessment_question_banks" do
    it "includes the course's banks if include_self is true" do
      @account = Account.create
      @course = Course.create(account: @account)
      expect(@course.inherited_assessment_question_banks(include_self: true)).to be_empty

      bank = @course.assessment_question_banks.create
      expect(@course.inherited_assessment_question_banks(include_self: true)).to eq [bank]
    end

    it "includes all banks in the account hierarchy" do
      @root_account = Account.create
      root_bank = @root_account.assessment_question_banks.create

      @account = Account.new
      @account.root_account = @root_account
      @account.save
      account_bank = @account.assessment_question_banks.create

      @course = Course.create(account: @account)
      expect(@course.inherited_assessment_question_banks.sort_by(&:id)).to eq [root_bank, account_bank]
    end

    it "returns a useful scope" do
      @root_account = Account.create
      root_bank = @root_account.assessment_question_banks.create

      @account = Account.new
      @account.root_account = @root_account
      @account.save
      account_bank = @account.assessment_question_banks.create

      @course = Course.create(account: @account)
      bank = @course.assessment_question_banks.create

      banks = @course.inherited_assessment_question_banks(include_self: true)
      expect(banks.order(:id)).to eq [root_bank, account_bank, bank]
      expect(banks.where(id: bank).first).to eql bank
      expect(banks.where(id: account_bank).first).to eql account_bank
      expect(banks.where(id: root_bank).first).to eql root_bank
    end
  end

  context "section_visibility" do
    before :once do
      @course = course_factory(active_course: true)
      @course.default_section
      @other_section = @course.course_sections.create

      @teacher = User.create
      @course.enroll_teacher(@teacher)

      @ta = User.create
      @course.enroll_user(@ta, "TaEnrollment", limit_privileges_to_course_section: true)

      @student1 = User.create
      @course.enroll_user(@student1, "StudentEnrollment", enrollment_state: "active")

      @student2 = User.create
      @course.enroll_user(@student2, "StudentEnrollment", section: @other_section, enrollment_state: "active")
    end

    it "returns a scope from sections_visible_to" do
      # can't use "should respond_to", because that delegates to the instantiated Array
      expect { @course.sections_visible_to(@teacher).all }.not_to raise_exception
    end

    context "full" do
      it "returns rejected enrollments if passed :priors_and_deleted" do
        @course.student_enrollments.find_by(user_id: @student1).update!(workflow_state: "rejected")
        visible_student_ids = @course.students_visible_to(@teacher, include: :priors_and_deleted).pluck(:id)
        expect(visible_student_ids).to include @student1.id
      end

      it "returns deleted enrollments if passed :priors_and_deleted" do
        @course.student_enrollments.find_by(user_id: @student1).destroy
        visible_student_ids = @course.students_visible_to(@teacher, include: :priors_and_deleted).pluck(:id)
        expect(visible_student_ids).to include @student1.id
      end

      it "returns students from all sections" do
        expect(@course.students_visible_to(@teacher).sort_by(&:id)).to eql [@student1, @student2]
        expect(@course.students_visible_to(@student1).sort_by(&:id)).to eql [@student1, @student2]
      end

      it "returns all sections if a teacher" do
        expect(@course.sections_visible_to(@teacher).sort_by(&:id)).to eql [@course.default_section, @other_section]
      end

      it "returns user's sections if a student" do
        expect(@course.sections_visible_to(@student1)).to eq [@course.default_section]
      end

      it "ignores concluded sections if option is given" do
        @student1 = student_in_section(@other_section, { active_all: true })
        @student1.enrollments.each(&:conclude)

        all_sections = @course.course_sections
        expect(@course.sections_visible_to(@student1, all_sections, excluded_workflows: ["deleted", "completed"])).to be_empty
      end

      it "includes concluded secitions if no options" do
        @student1 = student_in_section(@other_section, { active_all: true })
        @student1.enrollments.each(&:conclude)

        all_sections = @course.course_sections
        expect(@course.sections_visible_to(@student1, all_sections)).to eq [@other_section]
      end

      it "returns users from all sections" do
        expect(@course.users_visible_to(@teacher).sort_by(&:id)).to eql [@teacher, @ta, @student1, @student2]
        expect(@course.users_visible_to(@ta).sort_by(&:id)).to      eql [@teacher, @ta, @student1]
      end

      it "returns users including inactive when included from all sections" do
        enrollment = @course.enrollments.where(user: @student2).first
        enrollment.deactivate

        expect(@course.users_visible_to(@teacher, include_priors: true)).to include(@student2)
      end

      it "does not return inactive users when not included from all sections" do
        enrollment = @course.enrollments.where(user: @student2).first
        enrollment.deactivate

        expect(@course.users_visible_to(@teacher)).not_to include(@student2)
      end

      it "returns users including concluded when included from all sections" do
        enrollment = @course.enrollments.where(user: @student2).first
        enrollment.conclude

        expect(@course.users_visible_to(@teacher, include_priors: true)).to include(@student2)
      end

      it "does not return concluded users when not included from all sections" do
        enrollment = @course.enrollments.where(user: @student2).first
        enrollment.conclude

        expect(@course.users_visible_to(@teacher)).not_to include(@student2)
      end

      it "returns student view students to account admins" do
        @course.student_view_student
        @admin = account_admin_user
        visible_enrollments = @course.apply_enrollment_visibility(@course.student_enrollments, @admin)
        expect(visible_enrollments.map(&:user)).to include(@course.student_view_student)
      end

      it "is safely empty for a nil user" do
        visible_enrollments = @course.apply_enrollment_visibility(@course.student_enrollments, nil)
        expect(visible_enrollments.count).to eq(0)
      end

      it "returns student view students to student view students" do
        visible_enrollments = @course.apply_enrollment_visibility(@course.student_enrollments, @course.student_view_student)
        expect(visible_enrollments.map(&:user)).to include(@course.student_view_student)
      end
    end

    context "sections" do
      it "returns students from user's sections" do
        expect(@course.students_visible_to(@ta)).to eq [@student1]
      end

      it "returns user's sections" do
        expect(@course.sections_visible_to(@ta)).to eq [@course.default_section]
      end

      it "returns non-limited admins from other sections" do
        expect(@course.apply_enrollment_visibility(@course.teachers, @ta)).to eq [@teacher]
      end
    end

    context "restricted" do
      it "returns student's sections" do
        RoleOverride.create!(context: @course.account,
                             permission: "read_roster",
                             role: student_role,
                             enabled: false)
        expect(@course.sections_visible_to(@student1)).to eq [@course.default_section]
      end
    end

    context "section_visibilities_for" do
      it "filters out concluded enrollments when include_concluded is false" do
        section1 = @course.course_sections.create!(name: "Section 1")
        section2 = @course.course_sections.create!(name: "Section 2")
        student = user_factory(active_all: true)

        # Active enrollment in section 1
        StudentEnrollment.create!(
          user: student,
          workflow_state: "active",
          course_section: section1,
          course: @course
        )

        # Completed enrollment in section 2
        StudentEnrollment.create!(
          user: student,
          workflow_state: "completed",
          course_section: section2,
          course: @course
        )

        # With include_concluded: false, should only see section 1
        section_ids = @course.section_visibilities_for(student, include_concluded: false).pluck(:course_section_id)
        expect(section_ids).to match_array([section1.id])

        # With include_concluded: true (default), should see both sections
        section_ids = @course.section_visibilities_for(student, include_concluded: true).pluck(:course_section_id)
        expect(section_ids).to match_array([section1.id, section2.id])
      end

      it "filters out inactive enrollments when include_concluded is false" do
        section1 = @course.course_sections.create!(name: "Section 1")
        section2 = @course.course_sections.create!(name: "Section 2")
        student = user_factory(active_all: true)

        # Active enrollment in section 1
        StudentEnrollment.create!(
          user: student,
          workflow_state: "active",
          course_section: section1,
          course: @course
        )

        # Inactive enrollment in section 2
        StudentEnrollment.create!(
          user: student,
          workflow_state: "inactive",
          course_section: section2,
          course: @course
        )

        # With include_concluded: false, should only see section 1
        section_ids = @course.section_visibilities_for(student, include_concluded: false).pluck(:course_section_id)
        expect(section_ids).to match_array([section1.id])
      end

      it "filters out rejected enrollments when include_concluded is false" do
        section1 = @course.course_sections.create!(name: "Section 1")
        section2 = @course.course_sections.create!(name: "Section 2")
        student = user_factory(active_all: true)

        # Active enrollment in section 1
        StudentEnrollment.create!(
          user: student,
          workflow_state: "active",
          course_section: section1,
          course: @course
        )

        # Rejected enrollment in section 2
        StudentEnrollment.create!(
          user: student,
          workflow_state: "rejected",
          course_section: section2,
          course: @course
        )

        # With include_concluded: false, should only see section 1
        section_ids = @course.section_visibilities_for(student, include_concluded: false).pluck(:course_section_id)
        expect(section_ids).to match_array([section1.id])
      end

      it "filters out deleted enrollments when include_concluded is false" do
        section1 = @course.course_sections.create!(name: "Section 1")
        section2 = @course.course_sections.create!(name: "Section 2")
        student = user_factory(active_all: true)

        # Active enrollment in section 1
        StudentEnrollment.create!(
          user: student,
          workflow_state: "active",
          course_section: section1,
          course: @course
        )

        # Deleted enrollment in section 2
        StudentEnrollment.create!(
          user: student,
          workflow_state: "deleted",
          course_section: section2,
          course: @course
        )

        # With include_concluded: false, should only see section 1
        section_ids = @course.section_visibilities_for(student, include_concluded: false).pluck(:course_section_id)
        expect(section_ids).to match_array([section1.id])
      end
    end
  end

  context "enrollments" do
    it "updates enrollments' root_account_id when necessary" do
      a1 = Account.create!
      a2 = Account.create!

      course_with_student
      @course.root_account = a1
      @course.save!

      expect(@course.student_enrollments.map(&:root_account_id)).to eq [a1.id]
      expect(@course.course_sections.reload.map(&:root_account_id)).to eq [a1.id]

      @course.root_account = a2
      @course.save!
      expect(@course.student_enrollments.reload.map(&:root_account_id)).to eq [a2.id]
      expect(@course.course_sections.reload.map(&:root_account_id)).to eq [a2.id]
    end
  end

  describe "#sync_homeroom_enrollments" do
    before :once do
      @homeroom_course = course_factory(active_course: true)
      toggle_k5_setting(@homeroom_course.account)
      @homeroom_course.homeroom_course = true
      @homeroom_course.save!

      @teacher = user_with_pseudonym
      @homeroom_course.enroll_teacher(@teacher).accept

      @ta = user_with_pseudonym
      @homeroom_course.enroll_user(@ta, "TaEnrollment").accept

      @student = user_with_pseudonym
      @homeroom_course.enroll_user(@student, "StudentEnrollment").accept

      @course = course_factory(active_course: true, account: @homeroom_course.account)
      @course.sync_enrollments_from_homeroom = true
      @course.homeroom_course_id = @homeroom_course.id
      @course.save!
    end

    it "copies enrollments the homeroom course" do
      expect(@course.user_is_instructor?(@teacher)).to be(false)
      expect(@course.user_is_instructor?(@ta)).to be(false)
      expect(@course.user_is_student?(@student)).to be(false)
      @course.sync_homeroom_enrollments
      expect(@course.user_is_instructor?(@teacher)).to be(true)
      expect(@course.user_is_instructor?(@ta)).to be(true)
      expect(@course.user_is_student?(@student)).to be(true)
    end

    it "readds enrollments deleted on subject courses" do
      @course.sync_homeroom_enrollments
      @course.enrollments.find_by(user: @teacher).destroy
      expect(@course.user_is_instructor?(@teacher)).to be(false)
      @course.sync_homeroom_enrollments
      expect(@course.user_is_instructor?(@teacher)).to be(true)
    end

    it "removes enrollments on subject courses when removed on the homeroom" do
      @course.sync_homeroom_enrollments
      expect(@course.user_is_instructor?(@teacher)).to be(true)
      @homeroom_course.enrollments.find_by(user: @teacher).destroy
      @course.sync_homeroom_enrollments
      expect(@course.user_is_instructor?(@teacher)).to be(false)
    end

    it "copies custom roles and enrollment dates" do
      role = Account.default.roles.create!(name: "Cool Student", base_role_type: "StudentEnrollment")
      e1 = @homeroom_course.enroll_student(@student, role:, start_at: 1.day.ago.beginning_of_day, end_at: 1.day.from_now.beginning_of_day, allow_multiple_enrollments: true)
      e1.conclude
      @course.sync_homeroom_enrollments
      expect(@course.enrollments.where(user_id: @student.id).size).to eq 2
      e2 = @course.enrollments.find_by(user_id: @student.id, role_id: role.id)
      expect(e2.role_id).to eq role.id
      expect(e2.start_at).to eq e1.start_at
      expect(e2.end_at).to eq e1.end_at
      expect(e2.completed_at).to eq e1.completed_at
    end

    it "returns false unless course is an elementary subject and sync setting is on and homeroom_course_id is set" do
      @course.sync_enrollments_from_homeroom = false
      @course.save!
      expect(@course.sync_homeroom_enrollments).to be(false)
      @course.sync_enrollments_from_homeroom = true
      @course.homeroom_course_id = nil
      @course.save!
      expect(@course.sync_homeroom_enrollments).to be(false)
      @course.homeroom_course_id = @homeroom_course.id
      @course.save!
      expect(@course.sync_homeroom_enrollments).not_to be(false)
    end

    it "returns false if linked homeroom course is deleted" do
      @homeroom_course.destroy!
      expect(@course.sync_homeroom_enrollments).to be(false)
    end

    it "returns false if linked homeroom course is no longer a homeroom course" do
      @homeroom_course.homeroom_course = false
      @homeroom_course.save!
      expect(@course.sync_homeroom_enrollments).to be(false)
    end

    context "cross-shard" do
      specs_require_sharding

      before :once do
        @shard1.activate do
          account = Account.create!
          toggle_k5_setting(account, enable: true)
          @cross_shard_course = course_factory(account:, active_course: true)
          @cross_shard_course.sync_enrollments_from_homeroom = true
          @cross_shard_course.homeroom_course_id = @homeroom_course.id
          @cross_shard_course.save!
        end
      end

      it "syncs enrollments across shards" do
        expect(@cross_shard_course.user_is_instructor?(@teacher)).to be(false)
        expect(@cross_shard_course.user_is_instructor?(@ta)).to be(false)
        expect(@cross_shard_course.user_is_student?(@student)).to be(false)
        @cross_shard_course.sync_homeroom_enrollments
        expect(@cross_shard_course.user_is_instructor?(@teacher)).to be(true)
        expect(@cross_shard_course.user_is_instructor?(@ta)).to be(true)
        expect(@cross_shard_course.user_is_student?(@student)).to be(true)
      end
    end
  end

  describe "#sync_homeroom_participation" do
    before :once do
      @homeroom_course = course_factory(active_course: true)
      toggle_k5_setting(@homeroom_course.account)
      @homeroom_course.homeroom_course = true
      @homeroom_course.save!

      @course = course_factory(active_course: true, account: @homeroom_course.account)
      @course.sync_enrollments_from_homeroom = true
      @course.homeroom_course_id = @homeroom_course.id
      @course.save!
    end

    it "syncs enrollment term from homeroom" do
      homeroom_term = @homeroom_course.account.enrollment_terms.create!(end_at: 1.week.ago, name: "homeroom term")
      @homeroom_course.restrict_enrollments_to_course_dates = false
      @homeroom_course.enrollment_term = homeroom_term
      @homeroom_course.save!
      @course.sync_homeroom_participation
      expect(@course.restrict_enrollments_to_course_dates).to be_falsey
      expect(@course.enrollment_term.name).to eql @homeroom_course.enrollment_term.name
    end

    it "syncs course dates from homeroom" do
      @homeroom_course.restrict_enrollments_to_course_dates = true
      @homeroom_course.start_at = 7.days.ago
      @homeroom_course.conclude_at = 1.day.ago
      @homeroom_course.save!
      @course.sync_homeroom_participation
      expect(@course.restrict_enrollments_to_course_dates).to be_truthy
      expect(@course.start_at).to eq @homeroom_course.start_at
      expect(@course.conclude_at).to eq @homeroom_course.conclude_at
    end

    it "does not sync participation settings if linked homeroom course is deleted" do
      @homeroom_course.restrict_enrollments_to_course_dates = true
      @homeroom_course.save!
      @homeroom_course.destroy!
      @course.sync_homeroom_participation
      expect(@course.restrict_enrollments_to_course_dates).to be_falsey
    end

    it "does not sync participation settings if linked homeroom course is no longer a homeroom course" do
      @homeroom_course.restrict_enrollments_to_course_dates = true
      @homeroom_course.homeroom_course = false
      @homeroom_course.save!
      @course.sync_homeroom_participation
      expect(@course.restrict_enrollments_to_course_dates).to be_falsey
    end

    it "doesn't process courses with no linked homeroom" do
      @course.homeroom_course_id = nil
      @course.save!
      expect { Course.sync_with_homeroom }.not_to raise_error
    end
  end

  describe "#sync_with_homeroom" do
    before :once do
      @account = Account.default
      toggle_k5_setting(@account)

      @homeroom_course1 = course_factory(active_course: true, account: @account)
      @homeroom_course1.homeroom_course = true
      @homeroom_course1.save!

      @homeroom_course2 = course_factory(active_course: true, account: @account)
      @homeroom_course2.homeroom_course = true
      @homeroom_course2.save!

      @teacher = user_factory(active_all: true)
      @homeroom_course1.enroll_teacher(@teacher, enrollment_state: "active")
      @homeroom_course2.enroll_teacher(@teacher, enrollment_state: "active")

      @course_1 = course_factory(active_course: true, account: @account)
      @course_1.sync_enrollments_from_homeroom = true
      @course_1.homeroom_course_id = @homeroom_course1.id
      @course_1.save!

      @course_2 = course_factory(active_course: true, account: @account)
      @course_2.sync_enrollments_from_homeroom = true
      @course_2.homeroom_course_id = @homeroom_course2.id
      @course_2.save!

      @course_2.destroy
    end

    it "does not raise an error when processing courses with deleted linked courses" do
      expect { Course.sync_with_homeroom }.not_to raise_error
    end

    it "syncs enrollments from homeroom to the active regular course" do
      Course.sync_with_homeroom
      @course_1.reload

      homeroom_teacher_ids = @homeroom_course1.teacher_enrollments.map(&:user_id)
      regular_teacher_ids = @course_1.teacher_enrollments.map(&:user_id)

      expect(regular_teacher_ids).to match_array(homeroom_teacher_ids)
    end

    it "does not process the deleted regular course" do
      Course.sync_with_homeroom
      @course_2.reload

      expect(@course_2.teacher_enrollments).to be_empty
    end
  end

  describe ".syncing_subjects" do
    before :once do
      @account = Account.default
      toggle_k5_setting(@account)

      @homeroom_course1 = course_factory(active_course: true, account: @account)
      @homeroom_course1.homeroom_course = true
      @homeroom_course1.save!

      @homeroom_course2 = course_factory(active_course: true, account: @account)
      @homeroom_course2.homeroom_course = true
      @homeroom_course2.save!

      @course_1 = course_factory(active_course: true, account: @account)
      @course_1.sync_enrollments_from_homeroom = true
      @course_1.homeroom_course_id = @homeroom_course1.id
      @course_1.save!

      @course_2 = course_factory(active_course: true, account: @account)
      @course_2.sync_enrollments_from_homeroom = true
      @course_2.homeroom_course_id = @homeroom_course2.id
      @course_2.save!

      @course_2.destroy
    end

    it "returns only non-deleted regular courses linked to homerooms" do
      syncing_courses = Course.syncing_subjects

      expect(syncing_courses).to include(@course_1)
      expect(syncing_courses).not_to include(@course_2)
    end

    it "excludes courses with deleted homerooms" do
      @homeroom_course1.destroy

      syncing_courses = Course.syncing_subjects

      expect(syncing_courses).not_to include(@course_1)
    end

    it "excludes courses not syncing from homeroom" do
      @course_1.sync_enrollments_from_homeroom = false
      @course_1.save!

      syncing_courses = Course.syncing_subjects

      expect(syncing_courses).not_to include(@course_1)
    end
  end

  describe "#user_is_instructor?" do
    before :once do
      @course = Course.create
      user_with_pseudonym
    end

    it "is true for teachers" do
      course = @course
      teacher = @user
      course.enroll_teacher(teacher).accept
      expect(course.user_is_instructor?(teacher)).to be_truthy
    end

    it "is true for tas" do
      course = @course
      ta = @user
      course.enroll_ta(ta).accept
      expect(course.user_is_instructor?(ta)).to be_truthy
    end

    it "is false for designers" do
      course = @course
      designer = @user
      course.enroll_designer(designer).accept
      expect(course.user_is_instructor?(designer)).to be_falsey
    end
  end

  describe "#user_has_been_instructor?" do
    it "is true for teachers, past or present" do
      e = course_with_teacher(active_all: true)
      expect(@course.user_has_been_instructor?(@teacher)).to be_truthy

      e.conclude
      expect(e.reload.workflow_state).to eq "completed"
      expect(@course.user_has_been_instructor?(@teacher)).to be_truthy

      @course.complete
      expect(@course.user_has_been_instructor?(@teacher)).to be_truthy
    end

    it "is true for tas" do
      course_with_ta(active_all: true)
      expect(@course.user_has_been_instructor?(@ta)).to be_truthy
    end
  end

  describe "#user_has_been_admin?" do
    it "is true for teachers, past or present" do
      e = course_with_teacher(active_all: true)
      expect(@course.user_has_been_admin?(@teacher)).to be_truthy

      e.conclude
      expect(e.reload.workflow_state).to eq "completed"
      expect(@course.user_has_been_admin?(@teacher)).to be_truthy

      @course.complete
      expect(@course.user_has_been_admin?(@teacher)).to be_truthy
    end

    it "is true for tas" do
      course_with_ta(active_all: true)
      expect(@course.user_has_been_admin?(@ta)).to be_truthy
    end

    it "is true for designers" do
      course_with_designer(active_all: true)
      expect(@course.user_has_been_admin?(@designer)).to be_truthy
    end
  end

  describe "#user_has_been_student?" do
    it "is true for students, past or present" do
      e = course_with_student(active_all: true)
      expect(@course.user_has_been_student?(@student)).to be_truthy

      e.conclude
      expect(e.reload.workflow_state).to eq "completed"
      expect(@course.user_has_been_student?(@student)).to be_truthy

      @course.complete
      expect(@course.user_has_been_student?(@student)).to be_truthy
    end
  end

  describe Course, "#student_view_student" do
    before :once do
      course_with_teacher(active_all: true)
    end

    it "creates a default section when enrolling for student view student" do
      student_view_course = Course.create!
      expect(student_view_course.course_sections).to be_empty

      student_view_student = student_view_course.student_view_student

      expect(student_view_course.enrollments.map(&:user_id)).to include(student_view_student.id)
    end

    it "does not create a section if a section already exists" do
      student_view_course = Course.create!
      not_default_section = student_view_course.course_sections.create! name: "not default section"
      expect(not_default_section).not_to be_default_section
      student_view_student = student_view_course.student_view_student
      expect(student_view_course.reload.course_sections.active.count).to be 1
      expect(not_default_section.enrollments.map(&:user_id)).to include(student_view_student.id)
    end

    it "creates and return the student view student for a course" do
      expect { @course.student_view_student }.to change(User, :count).by(1)
    end

    it "finds and return the student view student on successive calls" do
      @course.student_view_student
      expect { @course.student_view_student }.not_to change(User, :count)
    end

    it "creates enrollments for each section" do
      @section2 = @course.course_sections.create!
      expect { @fake_student = @course.student_view_student }.to change(Enrollment, :count).by(2)
      expect(@fake_student.enrollments.all?(&:fake_student?)).to be_truthy
    end

    it "syncs enrollments after being created" do
      @course.student_view_student
      @section2 = @course.course_sections.create!
      expect { @course.student_view_student }.to change(Enrollment, :count).by(1)
    end

    it "creates a pseudonym for the fake student" do
      expect { @fake_student = @course.student_view_student }.to change(Pseudonym, :count).by(1)
      expect(@fake_student.pseudonyms).not_to be_empty
    end

    it "allows two different student view users for two different courses" do
      @course1 = @course
      @teacher1 = @teacher
      course_with_teacher(active_all: true)
      @course2 = @course
      @teacher2 = @teacher

      @fake_student1 = @course1.student_view_student
      @fake_student2 = @course2.student_view_student

      expect(@fake_student1.id).not_to eql @fake_student2.id
      expect(@fake_student1.pseudonym.id).not_to eql @fake_student2.pseudonym.id
    end

    it "gives fake student active student permissions even if enrollment wouldn't otherwise be active" do
      @course.enrollment_term.update(start_at: 2.days.from_now, end_at: 4.days.from_now)
      @fake_student = @course.student_view_student
    end

    it "does not update the fake student's enrollment state to 'invited' in a concluded course" do
      @course.student_view_student
      @course.enrollment_term.update(start_at: 4.days.ago, end_at: 2.days.ago)
      @fake_student = @course.student_view_student
      expect(@fake_student.enrollments.where(course_id: @course).map(&:workflow_state)).to eql(["active"])
    end
  end

  describe "#user_list_search_mode_for" do
    it "is open for anyone if open registration is turned on" do
      account = Account.default
      account.settings = { open_registration: true }
      account.save!
      course_factory
      expect(@course.user_list_search_mode_for(nil)).to eq :open
      expect(@course.user_list_search_mode_for(user_factory)).to eq :open
    end

    it "is preferred for account admins" do
      account = Account.default
      course_factory
      expect(@course.user_list_search_mode_for(nil)).to eq :closed
      expect(@course.user_list_search_mode_for(user_factory)).to eq :closed
      user_factory
      account.account_users.create!(user: @user)
      expect(@course.user_list_search_mode_for(@user)).to eq :preferred
    end

    it "is preferred if delegated authentication is configured" do
      account = Account.create!
      account.authentication_providers.create!(auth_type: "saml")
      account.authentication_providers.first.move_to_bottom
      account.settings[:open_registration] = true
      account.save!
      course_factory(account:)
      expect(@course.user_list_search_mode_for(nil)).to eq :preferred
      expect(@course.user_list_search_mode_for(user_factory)).to eq :preferred
    end
  end

  describe "permission policies" do
    before :once do
      @course = course_model
    end

    before do
      @course.workflow_state = "available"
      @course.is_public = true
    end

    it "can be read by a nil user if public and available" do
      expect(@course.check_policy(nil)).to eq %i[read read_syllabus read_files]
    end

    it "cannot be read by a nil user if public but not available" do
      @course.workflow_state = "created"
      expect(@course.check_policy(nil)).to eq []
    end

    describe "when course is unpublished" do
      before do
        @course.workflow_state = "claimed"
        @course.is_public = false
      end

      let_once(:user) { user_model }

      it "does not allow students to read files" do
        user.student_enrollments.create!(workflow_state: "active", course: @course)
        expect(@course.check_policy(user)).not_to include :read_files
      end

      it "allows teachers to read files" do
        user.teacher_enrollments.create!(workflow_state: "active", course: @course)
        expect(@course.check_policy(user)).to include :read_files
      end
    end

    describe "when course is not public" do
      before do
        @course.is_public = false
      end

      let_once(:user) { user_model }

      it "cannot be read by a nil user" do
        expect(@course.check_policy(nil)).to eq []
      end

      it "cannot be read by an unaffiliated user" do
        expect(@course.check_policy(user)).to eq []
      end

      it "can be read by a prior user" do
        user.student_enrollments.create!(workflow_state: "completed", course: @course)
        expect(@course.check_policy(user).sort).to eq %i[read read_as_member read_files read_grades read_syllabus]
      end

      describe "an instructor policy" do
        subject { @course.check_policy(instructor) }

        let(:instructor) do
          user.teacher_enrollments.create!(workflow_state: "completed", course: @course)
          user
        end

        it { is_expected.to include :read_prior_roster }
        it { is_expected.to include :view_all_grades }
        it { is_expected.not_to include :delete }
      end
    end

    describe "direct_share permission" do
      it "returns false for a student in an active course" do
        student_in_course(active_all: true)
        expect(@course.grants_right?(@student, :direct_share)).to be(false)
      end

      it "returns false for a student in a concluded course" do
        @course.complete!
        student_in_course(active_all: true)
        expect(@course.grants_right?(@student, :direct_share)).to be(false)
      end

      it "returns true for an account admin" do
        account_admin_user(active_all: true, account: @course.account)
        expect(@course.grants_right?(@user, :direct_share)).to be(true)
      end

      it "returns true for teacher with manage_course_content_add" do
        teacher_in_course(active_all: true)
        expect(@course.grants_right?(@teacher, :direct_share)).to be(true)
      end

      it "returns false for teacher in active course without manage_course_content_add" do
        RoleOverride.create!(context: @course.account, permission: "manage_course_content_add", role: teacher_role, enabled: false)
        teacher_in_course(active_all: true)
        expect(@course.grants_right?(@teacher, :direct_share)).to be(false)
      end

      it "returns true for teacher in concluded course without manage_course_content_add" do
        RoleOverride.create!(context: @course.account, permission: "manage_course_content_add", role: teacher_role, enabled: false)
        @course.complete!
        teacher_in_course
        expect(@course.grants_right?(@teacher, :direct_share)).to be(true)
      end
    end

    describe "update_course_details" do
      context "when course_navigation_and_feature_options_permissions is disabled" do
        it "grants :update_course_details when teacher has :manage_course_content_edit" do
          teacher_in_course(active_all: true)
          expect(@course.grants_right?(@teacher, :update_course_details)).to be(true)
        end

        it "does not grant :update_course_details when :manage_course_content_edit is revoked" do
          RoleOverride.create!(context: @course.account, permission: "manage_course_content_edit", role: teacher_role, enabled: false)
          teacher_in_course(active_all: true)
          expect(@course.grants_right?(@teacher, :update_course_details)).to be(false)
        end
      end

      context "when course_navigation_and_feature_options_permissions is enabled" do
        before do
          @course.root_account.enable_feature!(:course_navigation_and_feature_options_permissions)
        end

        it "grants :update_course_details via :manage_course_details even when :manage_course_content_edit is revoked" do
          RoleOverride.create!(context: @course.account, permission: "manage_course_content_edit", role: teacher_role, enabled: false)
          teacher_in_course(active_all: true)
          expect(@course.grants_right?(@teacher, :update_course_details)).to be(true)
        end

        it "does not grant :update_course_details when :manage_course_details is revoked" do
          RoleOverride.create!(context: @course.account, permission: "manage_course_details", role: teacher_role, enabled: false)
          teacher_in_course(active_all: true)
          expect(@course.grants_right?(@teacher, :update_course_details)).to be(false)
        end
      end
    end
  end

  context "sharding" do
    specs_require_sharding

    it "properly returns site admin permissions from another shard" do
      enable_cache do
        @shard1.activate do
          acct = Account.create!
          course_with_student(active_all: 1, account: acct)
        end
        @site_admin = user_factory
        site_admin = Account.site_admin
        site_admin.account_users.create!(user: @user)

        @shard1.activate do
          expect(@course.grants_all_rights?(@site_admin, :manage_course_content_add)).to be_truthy
          expect(@course.grants_all_rights?(@teacher, :manage_course_content_add)).to be_truthy
          expect(@course.grants_all_rights?(@student, :manage_course_content_add)).to be_falsey
        end

        expect(@course.grants_all_rights?(@site_admin, :manage_course_content_add)).to be_truthy
      end

      enable_cache do
        # do it in a different order
        @shard1.activate do
          expect(@course.grants_all_rights?(@student, :manage_course_content_add)).to be_falsey
          expect(@course.grants_all_rights?(@teacher, :manage_course_content_add)).to be_truthy
          expect(@course.grants_all_rights?(@site_admin, :manage_course_content_add)).to be_truthy
        end

        expect(@course.grants_all_rights?(@site_admin, :manage_course_content_add)).to be_truthy
      end
    end

    it "activates shard for new student view students" do
      course_model
      @shard1.activate do
        expect { @course.student_view_student }.not_to raise_error
      end
    end

    it "grants enrollment-based permissions regardless of shard" do
      @shard1.activate do
        account = Account.create!
        course_factory(active_course: true, account:)
      end

      @shard2.activate do
        user_factory(active_user: true)
      end

      student_in_course(user: @user, active_all: true)

      @shard1.activate do
        expect(@course.grants_right?(@user, :read_roster)).to be_truthy
      end

      @shard2.activate do
        expect(@course.grants_right?(@user, :read_roster)).to be_truthy
      end
    end
  end

  context "named scopes" do
    context "enrollments" do
      before :once do
        account_model
        # has enrollments
        @course1a = course_with_student(account: @account, course_name: "A").course
        @course1b = course_with_student(account: @account, course_name: "B").course

        # has no enrollments
        @course2a = Course.create!(account: @account, name: "A")
        @course2b = Course.create!(account: @account, name: "B")
      end

      describe "#with_enrollments" do
        it "includes courses with enrollments" do
          expect(@account.courses.with_enrollments.sort_by(&:id)).to eq [@course1a, @course1b]
        end

        it "plays nice with other scopes" do
          expect(@account.courses.with_enrollments.where(name: "A")).to eq [@course1a]
        end

        it "is disjoint with #without_enrollments" do
          expect(@account.courses.with_enrollments.without_enrollments).to be_empty
        end
      end

      describe "#without_enrollments" do
        it "includes courses without enrollments" do
          expect(@account.courses.without_enrollments.sort_by(&:id)).to eq [@course2a, @course2b]
        end

        it "plays nice with other scopes" do
          expect(@account.courses.without_enrollments.where(name: "A")).to eq [@course2a]
        end
      end

      describe "#with_enrollment_workflow_states_and_types" do
        before :once do
          @course1c = course_with_student(account: @account, course_name: "C", active_enrollment: true).course
          @course1d = course_with_teacher(account: @account, course_name: "D").course
          @course1d.update!(workflow_state: "completed")
        end

        it "includes courses with enrollments in the specified workflow states" do
          expect(@account.courses.with_enrollment_workflow_states_and_types(states: ["active"]).sort_by(&:id)).to eq [@course1c]
        end

        it "includes courses with enrollments in the specified types" do
          expect(@account.courses.with_enrollment_workflow_states_and_types(types: ["teacher"]).sort_by(&:id)).to eq [@course1d]
        end

        it "includes courses with enrollments in the specified workflow states and types" do
          expect(@account.courses.with_enrollment_workflow_states_and_types(types: ["teacher"], states: ["completed"]).sort_by(&:id)).to eq [@course1d]
        end
      end
    end

    context "completion" do
      before :once do
        account_model
        # non-concluded
        @c1 = Course.create!(account: @account)

        @c2 = Course.create!(account: @account, conclude_at: 1.week.from_now)
        @c2.enrollment_term = @c2.account.enrollment_terms.create! end_at: 2.weeks.ago
        @c2.save!

        # concluded in various ways
        @c3 = Course.create!(account: @account, conclude_at: 1.week.ago)

        @c4 = Course.create!(account: @account)
        term = @c4.account.enrollment_terms.create! end_at: 2.weeks.ago
        @c4.enrollment_term = term
        @c4.save!

        @c5 = Course.create!(account: @account)
        @c5.complete!

        @c6 = Course.create!(account: @account, conclude_at: 1.week.ago)
        @c6.enrollment_term = @c6.account.enrollment_terms.create! end_at: 2.weeks.from_now
        @c6.save!
      end

      describe "#completed" do
        it "includes completed courses" do
          expect(@account.courses.completed.sort_by(&:id)).to eq [@c3, @c4, @c5, @c6]
        end

        it "plays nice with other scopes" do
          expect(@account.courses.completed.where(conclude_at: nil)).to eq [@c4]
        end

        it "is disjoint with #not_completed" do
          expect(@account.courses.completed.not_completed).to be_empty
        end
      end

      describe "#not_completed" do
        it "includes non-completed courses" do
          expect(@account.courses.not_completed.sort_by(&:id)).to eq [@c1, @c2]
        end

        it "plays nice with other scopes" do
          expect(@account.courses.not_completed.where(conclude_at: nil)).to eq [@c1]
        end
      end
    end

    describe "#by_teachers" do
      before :once do
        account_model
        @course1a = course_with_teacher(account: @account, name: "teacher A's first course").course
        @teacherA = @teacher
        @course1b = course_with_teacher(account: @account, name: "teacher A's second course", user: @teacherA).course
        @course2 = course_with_teacher(account: @account, name: "teacher B's course").course
        @teacherB = @teacher
        @course3 = course_with_teacher(account: @account, name: "teacher C's course").course
        @teacherC = @teacher
      end

      it "filters courses by teacher" do
        expect(@account.courses.by_teachers([@teacherA.id]).sort_by(&:id)).to eq [@course1a, @course1b]
      end

      it "supports multiple teachers" do
        expect(@account.courses.by_teachers([@teacherB.id, @teacherC.id]).sort_by(&:id)).to eq [@course2, @course3]
      end

      it "works with an empty array" do
        expect(@account.courses.by_teachers([])).to be_empty
      end

      it "does not follow student enrollments" do
        @course3.enroll_student(user_model)
        expect(@account.courses.by_teachers([@user.id])).to be_empty
      end

      it "does not follow deleted enrollments" do
        @teacherC.enrollments.each(&:destroy)
        expect(@account.courses.by_teachers([@teacherB.id, @teacherC.id]).sort_by(&:id)).to eq [@course2]
      end

      it "returns no results when the user is not enrolled in the course" do
        user_model
        expect(@account.courses.by_teachers([@user.id])).to be_empty
      end

      it "plays nice with other scopes" do
        @course1a.complete!
        expect(@account.courses.by_teachers([@teacherA.id]).completed).to eq [@course1a]
      end
    end

    describe "#by_associated_accounts" do
      before :once do
        @root_account = account_model
        @sub = account_model(name: "sub", parent_account: @root_account, root_account: @root_account)
        @subA = account_model(name: "subA", parent_account: @sub1, root_account: @root_account)
        @courseA1 = course_model(account: @subA, name: "A1")
        @courseA2 = course_model(account: @subA, name: "A2")
        @subB = account_model(name: "subB", parent_account: @sub1, root_account: @root_account)
        @courseB = course_model(account: @subB, name: "B")
        @other_root_account = account_model(name: "other")
        @courseC = course_model(account: @other_root_account)
      end

      it "filters courses by root account" do
        expect(Course.by_associated_accounts([@root_account.id]).sort_by(&:id)).to eq [@courseA1, @courseA2, @courseB]
      end

      it "filters courses by subaccount" do
        expect(Course.by_associated_accounts([@subA.id]).sort_by(&:id)).to eq [@courseA1, @courseA2]
      end

      it "returns no results if already scoped to an unrelated account" do
        expect(@other_root_account.courses.by_associated_accounts([@root_account.id])).to be_empty
      end

      it "accepts multiple account IDs" do
        expect(Course.by_associated_accounts([@subB.id, @other_root_account.id]).sort_by(&:id)).to eq [@courseB, @courseC]
      end

      it "plays nice with other scopes" do
        @courseA1.complete!
        expect(Course.by_associated_accounts([@subA.id]).not_completed).to eq [@courseA2]
      end
    end
  end

  describe "#includes_student" do
    let_once(:course) { course_model }

    it "returns true when the provided user is a student" do
      student = user_model
      student.student_enrollments.create!(course:)
      expect(course.includes_student?(student)).to be_truthy
    end

    it "returns false when the provided user is not a student" do
      expect(course.includes_student?(User.create!)).to be_falsey
    end

    it "returns false when the user is not yet even in the database" do
      expect(course.includes_student?(User.new)).to be_falsey
    end

    it "returns false when the provided user is nil" do
      expect(course.includes_student?(nil)).to be_falsey
    end
  end

  context "re-enrollments" do
    it "updates concluded enrollment on re-enrollment" do
      @course = course_factory(active_all: true)

      @user1 = user_model
      @user1.sortable_name = "jonny"
      @user1.save
      @course.enroll_user(@user1)

      enrollment_count = @course.enrollments.count

      @course.complete
      @course.unconclude

      @course.enroll_user(@user1)

      expect(@course.enrollments.count).to eq enrollment_count
    end

    it "does not set an active enrollment back to invited on re-enrollment" do
      course_factory(active_all: true)
      user_factory
      enrollment = @course.enroll_user(@user)
      enrollment.accept!

      expect(enrollment).to be_active

      @course.enroll_user(@user)

      enrollment.reload
      expect(enrollment).to be_active
    end

    it "allows deleted enrollments to be resurrected as active" do
      course_with_student({ active_enrollment: true })
      @enrollment.destroy
      @enrollment = @course.enroll_user(@user, "StudentEnrollment", { enrollment_state: "active" })
      expect(@enrollment.workflow_state).to eql "active"
    end

    context "unique enrollments" do
      before :once do
        course_factory(active_all: true)
        user_factory
        @section2 = @course.course_sections.create!
        @course.enroll_user(@user, "StudentEnrollment", section: @course.default_section).reject!
        @course.enroll_user(@user, "StudentEnrollment", section: @section2, allow_multiple_enrollments: true).reject!
      end

      it "does not cause problems moving a user between sections (s1)" do
        expect(@user.enrollments.count).to eq 2
        # this should not cause a unique constraint violation
        @course.enroll_user(@user, "StudentEnrollment", section: @course.default_section)
      end

      it "does not cause problems moving a user between sections (s2)" do
        expect(@user.enrollments.count).to eq 2
        # this should not cause a unique constraint violation
        @course.enroll_user(@user, "StudentEnrollment", section: @section2)
      end
    end

    context "cross-course section enrollment constraint handling" do
      before :once do
        @course1 = course_factory(active_all: true)
        @course2 = course_factory(active_all: true)
        @section = @course1.course_sections.create!(name: "Cross-list Section")
        user_factory
      end

      it "reuses enrollment from original course when section is cross-listed to new course" do
        enrollment1 = @course1.enroll_user(@user, "TeacherEnrollment", section: @section)
        expect(enrollment1.course_id).to eq @course1.id
        expect(enrollment1.course_section_id).to eq @section.id

        enrollment1.destroy

        @section.crosslist_to_course(@course2)
        @section.reload
        expect(@section.course_id).to eq @course2.id

        enrollment2 = @course2.enroll_user(@user, "TeacherEnrollment", section: @section)

        # Should reuse the same enrollment record but transfer it to course2
        expect(enrollment2.id).to eq enrollment1.id
        expect(enrollment2.course_id).to eq @course2.id
        expect(enrollment2.course_section_id).to eq @section.id
        expect(enrollment2.already_enrolled).to be_truthy
      end

      it "prefers enrollments in current course over cross-course enrollments" do
        different_section = @course1.course_sections.create!(name: "Different Section")
        current_course_enrollment = @course1.enroll_user(@user, "TeacherEnrollment", section: different_section)

        target_enrollment = @course1.enroll_user(@user, "TeacherEnrollment", section: @section)
        target_enrollment.destroy
        @section.crosslist_to_course(@course2)
        @section.reload

        result_enrollment = @course1.enroll_user(@user, "TeacherEnrollment", section: @section)

        # Should reuse the current course enrollment, not the cross-course one
        expect(result_enrollment.id).to eq current_course_enrollment.id
        expect(result_enrollment.course_id).to eq @course1.id
        expect(result_enrollment.course_section_id).to eq @section.id
      end

      context "when multiple enrollments are allowed" do
        it "reuses enrollment from original course when section is cross-listed to new course" do
          enrollment = @course1.enroll_user(@user, "TeacherEnrollment", section: @section)
          enrollment.destroy
          @section.crosslist_to_course(@course2)
          @section.reload

          expect { @course2.enroll_user(@user, "TeacherEnrollment", section: @section, allow_multiple_enrollments: true) }
            .not_to raise_error
          expect(@user.enrollments.find_by(course: @course2).id).to eq enrollment.id
        end
      end
    end

    describe "already_enrolled" do
      before :once do
        course_factory
        user_factory
      end

      it "is not set for a new enrollment" do
        expect(@course.enroll_user(@user).already_enrolled).not_to be_truthy
      end

      it "is set for an updated enrollment" do
        @course.enroll_user(@user)
        expect(@course.enroll_user(@user).already_enrolled).to be_truthy
      end
    end

    context "custom roles" do
      before :once do
        @account = Account.default
        course_factory
        user_factory
        @lazy_role = custom_student_role("LazyStudent")
        @honor_role = custom_student_role("HonorStudent") # ba-dum-tssh
      end

      it "re-uses an enrollment with the same role" do
        enrollment1 = @course.enroll_user(@user, "StudentEnrollment", role: @honor_role)
        enrollment2 = @course.enroll_user(@user, "StudentEnrollment", role: @honor_role)
        expect(@user.enrollments.count).to be 1
        expect(enrollment1).to eql enrollment2
      end

      it "does not re-use an enrollment with a different role" do
        enrollment1 = @course.enroll_user(@user, "StudentEnrollment", role: @lazy_role)
        enrollment2 = @course.enroll_user(@user, "StudentEnrollment", role: @honor_role)
        expect(@user.enrollments.count).to be 2
        expect(enrollment1).not_to eql enrollment2
      end

      it "does not re-use an enrollment with no role when enrolling with a role" do
        enrollment1 = @course.enroll_user(@user, "StudentEnrollment")
        enrollment2 = @course.enroll_user(@user, "StudentEnrollment", role: @honor_role)
        expect(@user.enrollments.count).to be 2
        expect(enrollment1).not_to eql enrollment2
      end

      it "does not re-use an enrollment with a role when enrolling with no role" do
        enrollment1 = @course.enroll_user(@user, "StudentEnrollment", role: @lazy_role)
        enrollment2 = @course.enroll_user(@user, "StudentEnrollment")
        expect(@user.enrollments.count).to be 2
        expect(enrollment1).not_to eql enrollment2
      end
    end
  end

  describe "short_name_slug" do
    before :once do
      @course = course_factory(active_all: true)
    end

    it "hards truncate at 30 characters" do
      @course.short_name = "a" * 31
      expect(@course.short_name.length).to eq 31
      expect(@course.short_name_slug.length).to eq 30
      expect(@course.short_name).to match(/^#{@course.short_name_slug}/)
    end

    it "does not change the short_name" do
      short_name = "a" * 31
      @course.short_name = short_name
      expect(@course.short_name_slug).not_to eq @course.short_name
      expect(@course.short_name).to eq short_name
    end

    it "leaves short short_names alone" do
      @course.short_name = "short short_name"
      expect(@course.short_name_slug).to eq @course.short_name
    end
  end

  describe "re_send_invitations!" do
    before :once do
      @notification = Notification.create!(name: "Enrollment Invitation")
    end

    it "does not enqueue optional invitation email" do
      course_factory(active_all: true)
      @course.enroll_student(user_with_pseudonym(active_all: true))
      expect { @course.re_send_invitations!(@teacher) }.not_to change { Message.where(notification_id: @notification).count }
    end
  end

  describe "grade weight notification" do
    before :once do
      course_with_student(active_all: true)
      communication_channel(@student, { username: "test@example.com", active_cc: true })
      Notification.create!(name: "Grade Weight Changed", category: "TestImmediately")
    end

    it "sends a notification when the course scheme changes" do
      @course.update_attribute(:apply_assignment_group_weights, true)
      expect(@course.messages_sent["Grade Weight Changed"]).to be_present
    end

    it "doesn't sends a notification when the course scheme doesn't functionally change" do
      @course.update_attribute(:apply_assignment_group_weights, false) # already is functionally false but will still save a column explicitly
      expect(@course.messages_sent["Grade Weight Changed"]).to be_blank
    end
  end

  it "creates a scope that returns deleted courses" do
    @course1 = Course.create!
    @course1.workflow_state = "deleted"
    @course1.save!
    @course2 = Course.create!

    expect(Course.deleted.count).to eq 1
  end

  describe "visibility_limited_to_course_sections?" do
    before :once do
      course_factory
      @limited = { limit_privileges_to_course_section: true }
      @full = { limit_privileges_to_course_section: false }
    end

    it "is true if all visibilities are limited" do
      expect(@course.visibility_limited_to_course_sections?(nil, [@limited, @limited])).to be_truthy
    end

    it "is false if only some visibilities are limited" do
      expect(@course.visibility_limited_to_course_sections?(nil, [@limited, @full])).to be_falsey
    end

    it "is false if no visibilities are limited" do
      expect(@course.visibility_limited_to_course_sections?(nil, [@full, @full])).to be_falsey
    end

    it "is true if no visibilities are given" do
      expect(@course.visibility_limited_to_course_sections?(nil, [])).to be_truthy
    end
  end

  describe "#unpublishable?" do
    it "is not unpublishable if there are active graded submissions" do
      course_with_teacher(active_all: true)
      @student = student_in_course(active_user: true).user
      expect(@course.unpublishable?).to be_truthy
      @assignment = @course.assignments.new(title: "some assignment")
      @assignment.submission_types = "online_text_entry"
      @assignment.workflow_state = "published"
      @assignment.save
      @submission = @assignment.submit_homework(@student, body: "some message")
      expect(@course.unpublishable?).to be_truthy
      @assignment.grade_student(@student, { grader: @teacher, grade: 1 })
      expect(@course.unpublishable?).to be_falsey
      @assignment.destroy
      expect(@course.unpublishable?).to be_truthy
    end
  end

  describe "#multiple_sections?" do
    before :once do
      course_with_teacher(active_all: true)
    end

    it "returns false for a class with one section" do
      expect(@course.multiple_sections?).to be_falsey
    end

    it "returns true for a class with more than one active section" do
      @course.course_sections.create!
      expect(@course.multiple_sections?).to be_truthy
    end
  end

  describe "#default_section" do
    it "creates the default section" do
      c = Course.create!
      s = c.default_section
      expect(c.course_sections.pluck(:id)).to eql [s.id]
    end

    it "unless we ask it not to" do
      c = Course.create!
      s = c.default_section(no_create: true)
      expect(s).to be_nil
      expect(c.course_sections.pluck(:id)).to be_empty
    end
  end

  describe "#student_annotation_documents_folder" do
    before do
      @course = Course.create!
    end

    it "creates a folder if not already existent" do
      expect do
        @course.student_annotation_documents_folder
      end.to change {
        Folder.where(course: @course, name: "Student Annotation Documents").count
      }.by(1)
    end

    it "initially sets the folder workflow_state to hidden" do
      folder = @course.student_annotation_documents_folder
      expect(folder.workflow_state).to eq "hidden"
    end

    it "creates a folder with a unique type" do
      folder = @course.student_annotation_documents_folder
      expect(folder.unique_type).to eq Folder::STUDENT_ANNOTATION_DOCUMENTS_UNIQUE_TYPE
    end

    it "creates a folder with the root folder as the parent folder" do
      folder = @course.student_annotation_documents_folder
      root_folder = Folder.root_folders(@course).first
      expect(folder.parent_folder).to eq root_folder
    end

    it "returns the existing folder for student annotation documents" do
      newly_made_folder = @course.student_annotation_documents_folder
      existing_folder = @course.student_annotation_documents_folder
      expect(existing_folder).to eq newly_made_folder
    end

    it "creates a new folder if one was destroyed in the past" do
      old_folder = @course.student_annotation_documents_folder
      old_folder.destroy

      expect do
        @course.student_annotation_documents_folder
      end.to change {
        Folder.where(course: @course, name: "Student Annotation Documents").count
      }.by(1)
    end
  end

  describe "#touch_root_folder_if_necessary" do
    before(:once) do
      course_with_student(active_all: true)
      @root_folder = Folder.root_folders(@course).first
    end

    it "invalidates cached permissions on the root folder when hiding or showing the files tab" do
      enable_cache do
        Timecop.freeze(2.minutes.ago) do
          @root_folder.touch
          expect(@root_folder.grants_right?(@student, :read_contents)).to be_truthy
        end

        Timecop.freeze(1.minute.ago) do
          @course.tab_configuration = [{ "id" => Course::TAB_FILES, "hidden" => true }]
          @course.save!
          AdheresToPolicy::Cache.clear # this happens between requests; we're testing the Rails cache
          expect(@root_folder.reload.grants_right?(@student, :read_contents)).to be_falsey
        end

        @course.tab_configuration = [{ "id" => Course::TAB_FILES }]
        @course.save!
        AdheresToPolicy::Cache.clear
        expect(@root_folder.reload.grants_right?(@student, :read_contents)).to be_truthy
      end
    end

    context "inheritable settings" do
      shared_examples "inherited setting should inherit" do
        before do
          account_model
          course_factory(account: @account)
        end

        def set_value(value)
          @course.send(:"#{setting}=", value)
        end

        def calculated_value
          @course.send(:"#{setting}?")
        end

        it "inherits account values by default" do
          expect(calculated_value).to be_falsey

          @account.settings[setting] = { locked: false, value: true }
          @account.save!

          expect(calculated_value).to be_truthy

          set_value(false)
          @course.save!

          expect(calculated_value).to be_falsey
        end

        it "is overridden by locked values from the account" do
          @account.settings[setting] = { locked: true, value: true }
          @account.save!

          expect(calculated_value).to be_truthy

          # explicitly setting shouldn't change anything
          set_value(false)
          @course.save!

          expect(calculated_value).to be_truthy
        end
      end

      describe "restrict_student_future_view" do
        let(:setting) { :restrict_student_future_view }

        it_behaves_like "inherited setting should inherit"
      end

      describe "restrict_student_past_view" do
        let(:setting) { :restrict_student_past_view }

        it_behaves_like "inherited setting should inherit"
      end

      describe "usage_rights_required" do
        let(:setting) { :usage_rights_required }

        it_behaves_like "inherited setting should inherit"
      end
    end
  end

  describe "#invited_count_visible_to" do
    it "counts newly created students" do
      course_with_teacher
      student_in_course
      expect(@student.enrollments.where(course_id: @course).first).to be_creation_pending
      expect(@course.invited_count_visible_to(@teacher)).to eq(2)
    end
  end

  describe "#favorite_for_user?" do
    before :once do
      @courses = []
      @courses << course_with_student(active_all: true, course_name: "Course 0").course
      @courses << course_with_student(course_name: "Course 1", user: @user, active_all: true).course
      @user.favorites.build(context: @courses[0])
      @user.save
    end

    it "returns true if a user has a course set as a favorite" do
      expect(@courses[0].favorite_for_user?(@user)).to be(true)
    end

    it "returns false if a user has not set a course to be a favorite" do
      expect(@courses[1].favorite_for_user?(@user)).to be(false)
    end
  end

  describe "#modules_visible_to" do
    before :once do
      course_with_teacher active_all: true
      student_in_course active_enrollment: true
      @m1 = @course.context_modules.create!(name: "published 1")
      @m2 = @course.context_modules.create!(name: "published 2")
      @m3 = @course.context_modules.create!(name: "unpublished", workflow_state: "unpublished")
    end

    it "shows published modules to students" do
      expect(@course.modules_visible_to(@student).pluck(:name)).to contain_exactly("published 1", "published 2")
    end

    it "shows all modules to teachers" do
      expect(@course.modules_visible_to(@teacher).pluck(:name)).to contain_exactly("published 1", "published 2", "unpublished")
    end

    it "shows all modules to teachers even when course is concluded" do
      @course.complete!
      expect(@course.grants_right?(@teacher, :manage_course_content_edit)).to be(false)
      expect(@course.modules_visible_to(@teacher).pluck(:name)).to contain_exactly("published 1", "published 2", "unpublished")
    end

    context "differentiated modules" do
      before :once do
        @m2.assignment_overrides.create!
      end

      it "shows only modules that don't have overrides to student" do
        expect(@course.modules_visible_to(@student).pluck(:name)).to contain_exactly("published 1")
      end

      it "shows published modules with overrides as long as student has an override" do
        @m2.assignment_overrides.create!(set: @course.default_section)
        @m3.assignment_overrides.create!(set: @course.default_section)
        expect(@course.modules_visible_to(@student).pluck(:name)).to contain_exactly("published 1", "published 2")
      end

      it "shows all modules to teachers regardless of visibility status" do
        expect(@course.modules_visible_to(@teacher).pluck(:name)).to contain_exactly("published 1", "published 2", "unpublished")
      end
    end

    context "student module selection feature" do
      before :once do
        @course.account.enable_feature!(:modules_student_module_selection)
      end

      it "shows only the specified module to students when show_student_only_module_id is set" do
        @course.update!(show_student_only_module_id: @m2.id)
        expect(@course.modules_visible_to(@student).pluck(:name)).to contain_exactly("published 2")
      end

      it "shows all modules to students when show_student_only_module_id is not set" do
        expect(@course.modules_visible_to(@student).pluck(:name)).to contain_exactly("published 1", "published 2")
      end

      it "shows all modules to teachers regardless of show_student_only_module_id setting" do
        @course.update!(show_student_only_module_id: @m2.id)
        expect(@course.modules_visible_to(@teacher).pluck(:name)).to contain_exactly("published 1", "published 2", "unpublished")
      end

      it "shows all modules to students when feature is disabled" do
        @course.account.disable_feature!(:modules_student_module_selection)
        @course.update!(show_student_only_module_id: @m2.id)
        expect(@course.modules_visible_to(@student).pluck(:name)).to contain_exactly("published 1", "published 2")
      end

      it "shows all modules to teachers even when course is concluded and manage_course_content_edit is false" do
        @course.update!(show_student_only_module_id: @m2.id)
        @course.complete!
        expect(@course.grants_right?(@teacher, :manage_course_content_edit)).to be(false)
        expect(@course.user_has_been_admin?(@teacher)).to be(true)
        expect(@course.user_has_been_teacher?(@teacher)).to be(true)
        expect(@course.modules_visible_to(@teacher).pluck(:name)).to contain_exactly("published 1", "published 2", "unpublished")
      end

      it "shows all modules to site admins regardless of show_student_only_module_id setting" do
        site_admin_user = site_admin_user()
        @course.update!(show_student_only_module_id: @m2.id)
        expect(@course.modules_visible_to(site_admin_user).pluck(:name)).to contain_exactly("published 1", "published 2", "unpublished")
      end
    end
  end

  describe "#module_items_visible_to" do
    before :once do
      course_with_teacher active_all: true
      student_in_course active_enrollment: true
      @module = @course.context_modules.create!
      @module.add_item(type: "sub_header", title: "published").publish!
      @module.add_item(type: "sub_header", title: "unpublished")
    end

    it "shows published items to students" do
      expect(@course.module_items_visible_to(@student).map(&:title)).to match_array %w[published]
    end

    it "shows all items to teachers" do
      expect(@course.module_items_visible_to(@teacher).map(&:title)).to match_array %w[published unpublished]
    end

    it "shows all items to teachers even when course is concluded" do
      @course.complete!
      expect(@course.module_items_visible_to(@teacher).map(&:title)).to match_array %w[published unpublished]
    end

    context "sharding" do
      specs_require_sharding

      it "does not kersplud on a different shard" do
        @shard1.activate do
          expect(@course.module_items_visible_to(@student).first.title).to eq "published"
        end
      end
    end
  end

  describe "visible_module_items_by_module" do
    let(:prepare_modules) do
      @module1 = @course.context_modules.create!(workflow_state: "published")
      @context_module1_item1 = @module1.add_item(type: "sub_header", title: "item 1")
      @context_module1_item1.publish!
      @module2 = @course.context_modules.create!(workflow_state: "published")
      @context_module2_item1 = @module2.add_item(type: "sub_header", title: "item 2")
      @context_module2_item1.publish!
    end

    context "when user is teacher" do
      before do
        course_with_teacher(active_all: true)
        prepare_modules
      end

      context "when module exist on the course" do
        subject { @course.visible_module_items_by_module(@teacher, @module1) }

        it "should return the tags for the given module" do
          expect(subject.length).to be(1)
          expect(subject.first).to eql(@context_module1_item1)
        end
      end

      context "when module not exist on the course" do
        subject { @course.visible_module_items_by_module(@teacher, instance_double(ContextModule, id: "noop")) }

        it "should return empty list" do
          expect(subject.length).to be(0)
        end
      end
    end

    context "when user is student" do
      before do
        course_with_student(active_all: true)
        prepare_modules
      end

      context "when module exist on the course" do
        subject { @course.visible_module_items_by_module(@student, @module1) }

        it "should return the tags for the given module" do
          expect(subject.length).to be(1)
          expect(subject.first).to eql(@context_module1_item1)
        end
      end

      context "when module not exist on the course" do
        subject { @course.visible_module_items_by_module(@student, instance_double(ContextModule, id: "noop")) }

        it "should return empty list" do
          expect(subject.length).to be(0)
        end
      end
    end
  end

  describe "#update_enrolled_users" do
    it "updates user associations when deleted" do
      course_with_student(active_all: true)
      expect(@user.associated_accounts).to be_present
      @course.destroy
      @user.reload
      expect(@user.associated_accounts).to be_blank
    end
  end

  describe "archival" do
    before :once do
      course_with_student(active_all: true)
    end

    it "identifies archived courses via predicate and scope" do
      expect(@course.archived?).to be false
      expect(Course.archived).to be_empty

      @course.archive!
      expect(@course.archived?).to be true
      expect(Course.archived).to eq [@course]
    end

    it "sets the archived_at timestamp on the course and enrollments when archived individually" do
      student_in_course.destroy # test that this enrollment is not part of the archive
      @course.archive!
      expect(@course.archived_at).to be_present
      expect(@course.all_enrollments.pluck(:type, :workflow_state, :archived_at)).to match_array(
        [["TeacherEnrollment", "deleted", @course.archived_at],
         ["StudentEnrollment", "deleted", @course.archived_at],
         ["StudentEnrollment", "deleted", nil]]
      )
    end

    it "sets the archived_at timestamp on courses and enrollments when archived in bulk" do
      courses = [@course, course_with_student(active_all: true).course]
      Course.destroy_batch(courses, archive: true)
      dates = courses.flat_map { |c| [c.reload.archived_at] + c.all_enrollments.pluck(:archived_at) }
      expect(dates.uniq.size).to eq 1
      expect(dates.first).to be_present
    end
  end

  describe "#apply_nickname_for!" do
    before(:once) do
      @course = Course.create! name: "some terrible name"
      @user = User.create!
      @user.set_preference(:course_nicknames, @course.id, "nickname")
    end

    it "sets name to user's nickname (non-persistently)" do
      @course.apply_nickname_for!(@user)
      expect(@course.name).to eq "nickname"
      @course.save!
      expect(Course.find(@course.id).name).to eq "some terrible name"
    end

    it "undoes the change with nil user" do
      @course.apply_nickname_for!(@user)
      @course.apply_nickname_for!(nil)
      expect(@course.name).to eq "some terrible name"
    end

    it "prefers the subject name if present and k5 is enabled" do
      @course.friendly_name = "drama"
      @course.save!

      @course.apply_nickname_for!(@user)
      expect(@course.name).to eq "nickname"

      @course.account.enable_as_k5_account!

      @course.apply_nickname_for!(@user)
      expect(@course.name).to eq "drama"

      @course.apply_nickname_for!(nil)
      expect(@course.name).to eq "some terrible name"
    end
  end

  describe "#image" do
    before(:once) do
      course_with_teacher(active_all: true)
      attachment_with_context(@course)
    end

    it "returns the image_url when image_url is set" do
      url = "http://example.com"
      @course.image_url = url
      @course.banner_image_url = url
      @course.save!
      expect(@course.image).to eq url
      expect(@course.banner_image).to eq url
    end

    it "returns the download_url for a course file if image_id is set" do
      @course.image_id = @attachment.id
      @course.banner_image_id = @attachment.id
      @course.save!
      expect(@course.image).to eq @attachment.public_download_url
      expect(@course.banner_image).to eq @attachment.public_download_url
    end

    it "returns nil if image_id and image_url are not set" do
      expect(@course.image).to be_nil
      expect(@course.banner_image).to be_nil
    end

    it "throws an error if both image_id and image_url are set" do
      url = "http://example.com"
      @course.image_id = @attachment.id
      @course.image_url = url
      @course.banner_image_id = @attachment.id
      @course.banner_image_url = url
      @course.validate
      expect(@course.errors[:image]).to include "image_url and image_id cannot both be set."
      expect(@course.errors[:banner_image]).to include "banner_image_url and banner_image_id cannot both be set."
    end
  end

  describe "#filter_users_by_permission" do
    it "filters out course users that don't have a permission based on their enrollment roles" do
      permission = :read_email_addresses # happens to be true for ta's, but available to students
      super_student_role = custom_student_role("superstudent", account: Account.default)
      Account.default.role_overrides.create!(role: super_student_role, permission:, enabled: true)
      unsuper_ta_role = custom_ta_role("unsuperta", account: Account.default)
      Account.default.role_overrides.create!(role: unsuper_ta_role, permission:, enabled: false)

      course_factory(active_all: true)
      reg_student = student_in_course(course: @course).user
      super_student = student_in_course(course: @course, role: super_student_role).user
      reg_ta = ta_in_course(course: @course).user
      unsuper_ta = ta_in_course(course: @course, role: unsuper_ta_role).user

      users = [reg_student, super_student, reg_ta, unsuper_ta]
      expect(@course.filter_users_by_permission(users, :read_roster)).to eq users # should be on by default for all
      expect(@course.filter_users_by_permission(users, :read_email_addresses)).to eq [super_student, reg_ta]

      @course.complete!

      expect(@course.filter_users_by_permission(users, :read_roster)).to eq [reg_ta, unsuper_ta]
      expect(@course.filter_users_by_permission(users, :read_email_addresses)).to eq [reg_ta]
    end
  end

  describe "#any_assignment_in_closed_grading_period?" do
    it "delegates to EffectiveDueDates#any_in_closed_grading_period?" do
      test_course = Course.create!
      edd = EffectiveDueDates.for_course(test_course)
      expect(EffectiveDueDates).to receive(:for_course).with(test_course).and_return(edd)
      expect(edd).to receive(:any_in_closed_grading_period?).and_return(true)
      expect(test_course.any_assignment_in_closed_grading_period?).to be(true)
    end
  end

  describe "#default_home_page" do
    let(:course) { Course.create! }

    it "defaults to 'modules'" do
      expect(course.default_home_page).to eq "modules"
    end

    it "is set assigned to 'default_view' on creation'" do
      expect(course.default_view).to eq "modules"
    end
  end

  describe "#show_total_grade_as_points?" do
    before(:once) do
      @course = Course.create!
    end

    it "returns true if the course settings include show_total_grade_as_points: true" do
      @course.update!(show_total_grade_as_points: true)
      expect(@course).to be_show_total_grade_as_points
    end

    it "returns false if the course settings include show_total_grade_as_points: false" do
      @course.update!(show_total_grade_as_points: false)
      expect(@course).not_to be_show_total_grade_as_points
    end

    it "returns false if the course settings do not include show_total_grade_as_points" do
      expect(@course).not_to be_show_total_grade_as_points
    end

    context "course settings include show_total_grade_as_points: true" do
      before(:once) do
        @course.update!(show_total_grade_as_points: true)
      end

      it "returns true if assignment groups are not weighted" do
        @course.group_weighting_scheme = "equal"
        expect(@course).to be_show_total_grade_as_points
      end

      it "returns false if assignment groups are weighted" do
        @course.group_weighting_scheme = "percent"
        expect(@course).not_to be_show_total_grade_as_points
      end

      context "assignment groups are not weighted" do
        before(:once) do
          @course.update!(group_weighting_scheme: "equal")
        end

        it "returns true if the associated grading period group is not weighted" do
          group = @course.account.grading_period_groups.create!
          group.enrollment_terms << @course.enrollment_term
          expect(@course).to be_show_total_grade_as_points
        end

        it "returns false if the associated grading period group is weighted" do
          group = @course.account.grading_period_groups.create!(weighted: true)
          group.enrollment_terms << @course.enrollment_term
          expect(@course).not_to be_show_total_grade_as_points
        end
      end
    end

    describe "#gradebook_backwards_incompatible_features_enabled?" do
      let(:course) { Course.create! }

      it "returns false if there are no policies nor is final_grade_override enabled" do
        expect(course).not_to be_gradebook_backwards_incompatible_features_enabled
      end

      it "returns true if a late policy is enabled" do
        course.late_policy = LatePolicy.new(late_submission_deduction_enabled: true)

        expect(course.gradebook_backwards_incompatible_features_enabled?).to be true
      end

      it "returns true if a missing policy is enabled" do
        course.late_policy = LatePolicy.new(missing_submission_deduction_enabled: true)

        expect(course.gradebook_backwards_incompatible_features_enabled?).to be true
      end

      it "is backward incompatible if final_grades_override is enabled" do
        course.enable_feature!(:final_grades_override)
        expect(course).to be_gradebook_backwards_incompatible_features_enabled
      end

      it "returns true if both a late and missing policy are enabled" do
        course.late_policy =
          LatePolicy.new(late_submission_deduction_enabled: true, missing_submission_deduction_enabled: true)

        expect(course.gradebook_backwards_incompatible_features_enabled?).to be true
      end

      it "returns false if both policies are disabled" do
        course.late_policy =
          LatePolicy.new(late_submission_deduction_enabled: false, missing_submission_deduction_enabled: false)

        expect(course.gradebook_backwards_incompatible_features_enabled?).to be false
      end

      context "With submissions" do
        let(:student) { student_in_course(course:).user }
        let!(:assignment) { course.assignments.create!(title: "assignment", points_possible: 10) }
        let(:submission) { assignment.submissions.find_by(user: student) }

        it "returns true if they are any submissions with a late_policy_status of none" do
          submission.late_policy_status = "none"
          submission.save!

          expect(course.gradebook_backwards_incompatible_features_enabled?).to be true
        end

        it "returns true if they are any submissions with a late_policy_status of missing" do
          submission.late_policy_status = "missing"
          submission.save!

          expect(course.gradebook_backwards_incompatible_features_enabled?).to be true
        end

        it "returns true if they are any submissions with a late_policy_status of late" do
          submission.late_policy_status = "late"
          submission.save!

          expect(course.gradebook_backwards_incompatible_features_enabled?).to be true
        end

        it "returns false if there are no policies and no submissions with late_policy_status" do
          expect(course.gradebook_backwards_incompatible_features_enabled?).to be false
        end
      end
    end

    context "cached_account_users_for" do
      specs_require_cache(:redis_cache_store)

      before :once do
        @course = Course.create!
        @user = User.create!
      end

      def cached_account_users
        Course.find(@course.id).cached_account_users_for(@user)
      end

      it "caches" do
        expect_any_instantiation_of(@course).to receive(:account_users_for).once.and_return([])
        2.times { cached_account_users }
      end

      it "clears if an account user is added to the user" do
        cached_account_users
        au = AccountUser.create!(account: Account.default, user: @user)
        expect(cached_account_users).to eq [au]
      end

      it "clears if the course is moved to another account" do
        sub_account = Account.default.sub_accounts.create!
        au = AccountUser.create!(account: sub_account, user: @user)
        expect(cached_account_users).to eq []
        @course.update_attribute(:account, sub_account)
        expect(cached_account_users).to eq [au]
      end

      it "clears if the sub_account is moved" do
        sub_account1 = Account.default.sub_accounts.create!
        au = AccountUser.create!(account: sub_account1, user: @user)

        sub_account2 = Account.default.sub_accounts.create!
        @course.update_attribute(:account, sub_account2)
        expect(cached_account_users).to eq []

        sub_account2.update_attribute(:parent_account, sub_account1)
        expect(cached_account_users).to eq [au]
      end
    end

    describe "#can_become_template?" do
      it "is true for an empty course" do
        course = Course.create!
        expect(course.can_become_template?).to be true
        course.template = true
        expect(course).to be_valid
      end

      it "is false once there's an enrollment" do
        course_with_teacher
        expect(@course.can_become_template?).to be false
        @course.template = true
        expect(@course).not_to be_valid
      end
    end

    describe "#can_stop_being_template?" do
      it "is false for unattached courses" do
        course = Course.create!(template: true)
        expect(course.can_stop_being_template?).to be true
        course.template = false
        expect(course).to be_valid
      end

      it "is true for courses attached to accounts" do
        course = Course.create!(template: true)
        course.account.update!(course_template: course)
        expect(course.can_stop_being_template?).to be false
        course.template = false
        expect(course).not_to be_valid
      end
    end

    describe "#copy_from_course_template" do
      it "copies unpublished content" do
        course = Course.create!(template: true)
        course.account.update!(course_template: course)
        a = course.assignments.create!(title: "bob", workflow_state: "unpublished")
        expect(a).to be_unpublished
        q = course.quizzes.create!(title: "joe", workflow_state: "unpublished")
        expect(q).to be_unpublished
        wp = course.wiki_pages.create!(title: "george", workflow_state: "unpublished")
        expect(wp).to be_unpublished

        course2 = Course.create!
        run_jobs

        expect(course2.assignments.pluck(:title)).to eq ["bob"]
        expect(course2.quizzes.pluck(:title)).to eq ["joe"]
        expect(course2.wiki_pages.pluck(:title)).to eq ["george"]
      end
    end
  end

  describe "#has_modules?" do
    before(:once) do
      @course = Course.create!
    end

    it "returns false when the course has no modules" do
      expect(@course).not_to be_has_modules
    end

    it "returns false when all modules are soft-deleted" do
      @course.context_modules.create!(workflow_state: "deleted")
      expect(@course).not_to be_has_modules
    end

    it "returns true when at least one not-deleted module exists" do
      @course.context_modules.create!
      expect(@course).to be_has_modules
    end
  end

  describe "#instructors_in_charge_of" do
    it "excludes section-limited instructors from Section A when the student is concluded in Section B" do
      course = Course.create!
      section1 = course.course_sections.create!(name: "Section 1")
      section2 = course.course_sections.create!(name: "Section 2")
      student = User.create!
      student_enrollment = course.enroll_student(
        student,
        section: section1,
        enrollment_state: "active"
      )
      limited_teacher = User.create!
      course.enroll_teacher(
        limited_teacher,
        limit_privileges_to_course_section: true,
        section: section2,
        enrollment_state: "active"
      )
      student_enrollment.conclude
      expect(course.instructors_in_charge_of(student.id)).not_to include limited_teacher
    end
  end

  describe "#batch_update_context_modules" do
    before do
      @course = course_model
      @test_modules = (1..4).map { |x| @course.context_modules.create! name: "test module #{x}" }
      @test_modules[2..3].each { |m| m.update_attribute(:workflow_state, "unpublished") }
      @modules_to_update = [@test_modules[1], @test_modules[3]]

      @wiki_page = @course.wiki_pages.create(title: "Wiki Page Title")
      @wiki_page.unpublish!
      @wiki_page_tag = @test_modules[3].add_item(id: @wiki_page.id, type: "wiki_page")
      @wiki_page_tag.trigger_unpublish!

      @ids_to_update = @modules_to_update.map(&:id)
    end

    context "with publish event" do
      it "publishes the modules" do
        @course.batch_update_context_modules(module_ids: @ids_to_update, event: :publish)
        @modules_to_update.each do |m|
          expect(m.reload).to be_published
        end
      end

      it "publishes the items" do
        @course.batch_update_context_modules(module_ids: @ids_to_update, event: :publish)
        @modules_to_update.each do |m|
          expect(m.reload).to be_published
          m.content_tags.each do |tag|
            expect(tag.reload).to be_published
          end
        end
      end

      it "does not publish the items when skip_content_tags is true" do
        @course.batch_update_context_modules(module_ids: @ids_to_update, event: :publish, skip_content_tags: true)
        @modules_to_update.each do |m|
          expect(m.reload).to be_published
          m.content_tags.each do |tag|
            expect(tag.reload).not_to be_published
          end
        end
      end
    end

    context "with unpublish event" do
      it "unpublishes the modules" do
        @course.batch_update_context_modules(module_ids: @ids_to_update, event: :unpublish)
        @modules_to_update.each do |m|
          expect(m.reload).to be_unpublished
        end
      end

      it "unpublishes the items" do
        @course.batch_update_context_modules(module_ids: @ids_to_update, event: :unpublish)
        @modules_to_update.each do |m|
          expect(m.reload).to be_unpublished
          m.content_tags.each do |tag|
            expect(tag.reload).to be_unpublished
          end
        end
      end

      it "does not unpublish the items when skip_content_tags is true" do
        @wiki_page_tag.trigger_publish!
        @course.batch_update_context_modules(module_ids: @ids_to_update, event: :unpublish, skip_content_tags: true)
        @modules_to_update.each do |m|
          expect(m.reload).to be_unpublished
          m.content_tags.each do |tag|
            expect(tag.reload).not_to be_unpublished
          end
        end
      end
    end

    context "with delete event" do
      it "deletes the modules" do
        @course.batch_update_context_modules(module_ids: @ids_to_update, event: :delete)
        @modules_to_update.each do |m|
          expect(m.reload).to be_deleted
        end
      end

      it "deletes the items" do
        @course.batch_update_context_modules(module_ids: @ids_to_update, event: :delete)
        @modules_to_update.each do |m|
          expect(m.reload).to be_deleted
          m.content_tags.each do |tag|
            expect(tag.reload).to be_deleted
          end
        end
      end

      it "deletes the content tags even if skip_content_tags is true" do
        @wiki_page_tag.trigger_publish!
        @course.batch_update_context_modules(module_ids: @ids_to_update, event: :delete, skip_content_tags: true)
        @modules_to_update.each do |m|
          expect(m.reload).to be_deleted
          m.content_tags.each do |tag|
            expect(tag.reload).to be_deleted
          end
        end
      end
    end

    it "increments the progress" do
      progress = Progress.create!(context: @course, tag: "context_module_batch_update", user: @teacher)
      expect(progress).to receive(:increment_completion!).twice
      @course.batch_update_context_modules(progress, module_ids: @ids_to_update, event: :publish)
    end

    it "returns the completed_ids" do
      completed_ids = @course.batch_update_context_modules(module_ids: @ids_to_update, event: :publish)
      expect(completed_ids).to eq @ids_to_update
    end

    it "sets the wiki page user to the progress user when publishing" do
      user2 = user_model
      progress = Progress.create!(context: @course, tag: "context_module_batch_update", user: user2)
      @course.batch_update_context_modules(progress, module_ids: @ids_to_update, event: :publish)
      expect(@wiki_page.reload.user).to eq user2
    end

    it "sets the wiki page user to the progress user when unpublishing" do
      user2 = user_model
      @wiki_page_tag.trigger_publish!
      progress = Progress.create!(context: @course, tag: "context_module_batch_update", user: user2)
      @course.batch_update_context_modules(progress, module_ids: @ids_to_update, event: :unpublish)
      expect(@wiki_page.reload.user).to eq user2
    end
  end

  describe "restrict quantitative data" do
    before do
      @root = Account.default
      @course = Account.default.courses.build
      @course.update(root_account_id: @root.id)
      @admin = account_admin_user
      @teacher = user_model
      @course.enroll_teacher(@teacher, enrollment_state: "active")
      @student = user_model
      @course.enroll_student(@student, enrollment_state: "active")
      @ta = user_model
      @course.enroll_ta(@ta, enrollment_state: "active")
      @designer = user_model
      @course.enroll_designer(@designer, enrollment_state: "active")
    end

    describe "with no user" do
      it "calls restrict_quantitative_data with no user" do
        expect(@course.restrict_quantitative_data?).to be false
      end
    end

    describe "with feature flag on" do
      before do
        @root.enable_feature!(:restrict_quantitative_data)
      end

      describe "restrict_quantitative_data_setting_changeable?" do
        it "returns false if the feature flag is off" do
          @root.disable_feature!(:restrict_quantitative_data)
          expect(@course.restrict_quantitative_data_setting_changeable?).to be_falsey
        end

        it "returns false if the account setting is on and locked and the course setting is on" do
          @course.settings = @course.settings.merge(restrict_quantitative_data: true)
          @root.settings[:restrict_quantitative_data] = { locked: true, value: true }
          expect(@course.restrict_quantitative_data_setting_changeable?).to be_falsey
        end

        it "returns false if the account setting is off and the course setting is false" do
          @course.settings = @course.settings.merge(restrict_quantitative_data: false)
          @root.settings[:restrict_quantitative_data] = { locked: false, value: false }
          expect(@course.restrict_quantitative_data_setting_changeable?).to be_falsey
        end

        it "returns true if the account setting is on and unlocked" do
          @root.settings[:restrict_quantitative_data] = { locked: false, value: true }
          expect(@course.restrict_quantitative_data_setting_changeable?).to be_truthy
        end

        it "returns true if the account setting is on and locked and the course setting is false" do
          @course.settings = @course.settings.merge(restrict_quantitative_data: false)
          @root.settings[:restrict_quantitative_data] = { locked: true, value: true }
          expect(@course.restrict_quantitative_data_setting_changeable?).to be_truthy
        end

        it "returns true if the account setting is off and the course setting is true" do
          @course.settings = @course.settings.merge(restrict_quantitative_data: true)
          @root.settings[:restrict_quantitative_data] = { locked: false, value: false }
          expect(@course.restrict_quantitative_data_setting_changeable?).to be_truthy
        end
      end

      context "relation to account restrict_quantitative_data setting" do
        it "is unaffected by account setting for existing courses" do
          expect(@course.restrict_quantitative_data).to be false
          @course.account.settings[:restrict_quantitative_data] = { locked: true, value: true }
          @course.account.save!
          @course.reload
          expect(@course.restrict_quantitative_data).to be false
        end

        it "sets restrict_quantitative_data to true for newly created courses when account setting is true and locked" do
          Account.default.settings[:restrict_quantitative_data] = { locked: true, value: true }
          Account.default.save!
          crs = Course.create!(account: Account.default)
          expect(crs.restrict_quantitative_data).to be true
        end

        it "creates course account association for newly created courses when account setting is true and locked" do
          @sub_account = Account.create(parent_account: @root, name: "English")
          @root.settings[:restrict_quantitative_data] = { locked: true, value: true }
          @root.save!

          crs = Course.create!(account: @sub_account)
          associated = @sub_account.associated_courses.first
          expect(associated.id).to eq crs.id
        end

        it "does not set restrict_quantitative_data for newly created courses when account setting is true and not locked" do
          Account.default.settings[:restrict_quantitative_data] = { locked: false, value: true }
          Account.default.save!
          crs = Course.create!(account: Account.default)
          expect(crs.restrict_quantitative_data).to be false
        end

        it "sets restrict_quantitative_data for newly created courses in sub accounts when account setting is true and locked" do
          @sub_account = Account.create(parent_account: @root, name: "English")
          @root.settings[:restrict_quantitative_data] = { locked: true, value: true }
          @root.save!
          crs = Course.create!(account: @sub_account)
          expect(crs.restrict_quantitative_data).to be true
        end
      end

      describe "updates metric if setting is enabled/disabled" do
        before do
          allow(InstStatsd::Statsd).to receive(:distributed_increment)
        end

        it "increments enabled log when setting is turned on" do
          expect(@course.restrict_quantitative_data).to be false
          @course.settings = @course.settings.merge(restrict_quantitative_data: true)
          @course.save!
          expect(@course.restrict_quantitative_data).to be true

          expect(InstStatsd::Statsd).to have_received(:distributed_increment).with("course.settings.restrict_quantitative_data.enabled").once
        end

        it "increments disabled log when setting is turned off" do
          expect(@course.restrict_quantitative_data).to be false
          @course.settings = @course.settings.merge(restrict_quantitative_data: true)
          @course.save!
          expect(@course.restrict_quantitative_data).to be true
          @course.settings = @course.settings.merge(restrict_quantitative_data: false)
          @course.save!
          expect(@course.restrict_quantitative_data).to be false

          expect(InstStatsd::Statsd).to have_received(:distributed_increment).with("course.settings.restrict_quantitative_data.enabled").once.ordered
          expect(InstStatsd::Statsd).to have_received(:distributed_increment).with("course.settings.restrict_quantitative_data.disabled").once.ordered
        end

        it "doesn't increment either log when settings update but RQD setting is unchanged" do
          expect(@course.hide_final_grade).to be false
          @course.settings = @course.settings.merge(hide_final_grade: true)
          @course.save!
          expect(@course.hide_final_grade).to be true

          expect(InstStatsd::Statsd).not_to have_received(:distributed_increment).with("course.settings.restrict_quantitative_data.enabled")
          expect(InstStatsd::Statsd).not_to have_received(:distributed_increment).with("course.settings.restrict_quantitative_data.disabled")
        end
      end

      describe "with setting turned on" do
        before do
          @course.restrict_quantitative_data = true
          @course.save!
        end

        # Admins are the only role to return false when the setting is on
        it "does not restrict quantitative data for admin" do
          expect(@course.restrict_quantitative_data?(@admin)).to be false
        end

        it "restricts quantitative data for students" do
          expect(@course.restrict_quantitative_data?(@student)).to be true
        end

        it "restricts quantitative data for teacher" do
          expect(@course.restrict_quantitative_data?(@teacher)).to be true
        end

        it "restricts quantitative data for designer" do
          expect(@course.restrict_quantitative_data?(@designer)).to be true
        end

        it "restricts quantitative data for ta" do
          expect(@course.restrict_quantitative_data?(@ta)).to be true
        end

        # By default, only students should be restricted when extra permissions are checked
        context "with check_extra_permissions" do
          it "restricts quantitative data for students" do
            expect(@course.restrict_quantitative_data?(@student, check_extra_permissions: true)).to be true
          end

          it "does not restrict quantitative data for admin" do
            expect(@course.restrict_quantitative_data?(@admin, check_extra_permissions: true)).to be false
          end

          it "does not restrict quantitative data for teacher" do
            expect(@course.restrict_quantitative_data?(@teacher, check_extra_permissions: true)).to be false
          end

          it "does not restrict quantitative data for ta" do
            expect(@course.restrict_quantitative_data?(@ta, check_extra_permissions: true)).to be false
          end

          it "does not restrict quantitative data for designer" do
            expect(@course.restrict_quantitative_data?(@designer, check_extra_permissions: true)).to be false
          end
        end
      end

      describe "with setting turned off" do
        it "restricts quantitative data for students" do
          expect(@course.restrict_quantitative_data?(@student)).to be false
        end

        it "restricts quantitative data for teacher" do
          expect(@course.restrict_quantitative_data?(@teacher)).to be false
        end

        it "restricts quantitative data for admin" do
          expect(@course.restrict_quantitative_data?(@admin)).to be false
        end
      end
    end

    describe "with feature flag off" do
      it "sets restrict_quantitative_data setting to false by default" do
        expect(@course.restrict_quantitative_data).to be false
      end

      describe "with setting turned on" do
        before do
          @course.settings = @course.settings.merge(restrict_quantitative_data: true)
          @course.save!
        end

        it "restricts quantitative data for students" do
          expect(@course.restrict_quantitative_data?(@student)).to be false
        end

        it "restricts quantitative data for teacher" do
          expect(@course.restrict_quantitative_data?(@teacher)).to be false
        end

        it "restricts quantitative data for admin" do
          expect(@course.restrict_quantitative_data?(@admin)).to be false
        end
      end

      describe "with setting turned off" do
        it "restricts quantitative data for students" do
          expect(@course.restrict_quantitative_data?(@student)).to be false
        end

        it "restricts quantitative data for teacher" do
          expect(@course.restrict_quantitative_data?(@teacher)).to be false
        end

        it "restricts quantitative data for admin" do
          expect(@course.restrict_quantitative_data?(@admin)).to be false
        end
      end
    end
  end

  describe "#default_grading_standard" do
    before do
      @root = Account.default
      @course = Account.default.courses.build
      @course.update(root_account_id: @root.id)
    end

    def default_scheme(context)
      gs = GradingStandard.new(context:, title: "My Grading Standard", data: { "A" => 0.94, "B" => 0, })
      gs.save!
      gs
    end

    it "returns nil if no grading standards exist" do
      expect(@course.default_grading_standard).to be_nil
    end

    it "returns the default grading standard if one exists" do
      grading_standard = default_scheme(@course)
      @course.grading_standard = grading_standard
      @course.save!
      expect(@course.default_grading_standard).to eq grading_standard
    end

    it "returns the account default grading standard if no course default exists" do
      grading_standard = default_scheme(@course.account)
      @course.account.grading_standard = grading_standard
      @course.account.save!
      expect(@course.default_grading_standard).to eq grading_standard
    end
  end

  describe "#grading_standard_enabled" do
    before do
      @root = Account.default
      @course = Account.default.courses.build
      @course.update(root_account_id: @root.id)
    end

    def default_scheme(context)
      gs = GradingStandard.new(context:, title: "My Grading Standard", data: { "A" => 0.94, "B" => 0, })
      gs.save!
      gs
    end

    it "returns false if no grading standards exist" do
      expect(@course.grading_standard_enabled).to be_falsey
    end

    it "returns true if a grading standard exists" do
      @course.grading_standard = default_scheme(@course)
      @course.save!
      expect(@course.grading_standard_enabled).to be_truthy
    end

    it "returns true if the account has a grading standard" do
      @course.account.grading_standard = default_scheme(@course.account)
      @course.account.save!
      expect(@course.grading_standard_enabled).to be_truthy
    end
  end

  describe "#course_grading_standard_enabled" do
    before do
      @root = Account.default
      @course = Account.default.courses.build
      @course.update(root_account_id: @root.id)
    end

    def default_scheme(context)
      gs = GradingStandard.new(context:, title: "My Grading Standard", data: { "A" => 0.94, "B" => 0, })
      gs.save!
      gs
    end

    it "returns false if no course grading standard" do
      expect(@course.course_grading_standard_enabled).to be_falsey
    end

    it "returns true if a course grading standard exists" do
      @course.grading_standard = default_scheme(@course)
      @course.save!

      expect(@course.course_grading_standard_enabled).to be_truthy
    end

    it "returns false even if the account has a grading standard" do
      @course.account.grading_standard = default_scheme(@course.account)
      @course.account.save!

      expect(@course.course_grading_standard_enabled).to be_falsey
    end
  end

  describe "#destroy" do
    it "records deleted_at" do
      course_model
      expect { @course.destroy }.to change { @course.reload.deleted_at }.from(nil).to be_truthy
    end
  end

  describe "#all_dates" do
    let(:assignment_due_at_date) { 3.days.from_now }
    let(:context_module_unlock_at_date) { 4.days.from_now }

    before do
      @course = Account.default.courses.build
      @course.save!
      @course.assignments.create!(due_at: assignment_due_at_date)
      cm = @course.context_modules.build(name: "some module", unlock_at: context_module_unlock_at_date)
      cm.save!
    end

    it "should return all dates" do
      dates = @course.all_dates

      expect(dates).to include(assignment_due_at_date.to_date)
      expect(dates).to include(context_module_unlock_at_date.to_date)
    end
  end

  describe "#get_assignment_ids_from_module_items" do
    let(:course) { Course.create }
    let(:context_module) { ContextModule.create(course:) }
    let(:assignment) { assignment_model(course:) }
    let(:module_item) { context_module.add_item(assignment) }

    it "returns the assignment from the module item" do
      expect(course.get_assignment_ids_from_module_items([module_item.id])).to eq([assignment.id])
    end

    it "returns nil if module_items is nil" do
      expect(course.get_assignment_ids_from_module_items(nil)).to be_nil
    end
  end

  describe "#get_assignment_ids_from_modules" do
    let(:course) { Course.create }
    let(:context_module) { ContextModule.create(course:) }
    let(:assignment) { assignment_model(course:) }
    let(:export) { ContentExport.create(course:) }

    before do
      context_module.add_item(assignment)
    end

    it "returns the assignment from the module" do
      expect(course.get_assignment_ids_from_modules([context_module.id])).to eq([assignment.id])
    end

    it "returns nil if modules is nil" do
      expect(course.get_assignment_ids_from_modules(nil)).to be_nil
    end
  end

  describe "group and differentiation tag associations" do
    before(:once) do
      @course = Course.create!
      @collaborative_category = GroupCategory.create!(context: @course, name: "Collab Category", non_collaborative: false)
      @non_collab_category = GroupCategory.create!(context: @course, name: "Tag Category", non_collaborative: true)

      @collaborative_group = Group.create!(context: @course, group_category: @collaborative_category, name: "Collab Group")
      @differentiation_tag = Group.create!(context: @course, group_category: @non_collab_category, name: "Tag")

      @deleted_collab_group = Group.create!(context: @course, group_category: @collaborative_category, name: "Deleted Collab")
      @deleted_collab_group.destroy

      @deleted_tag = Group.create!(context: @course, group_category: @non_collab_category, name: "Deleted Tag")
      @deleted_tag.destroy
    end

    it "filters group categories by collaborative flag" do
      expect(@course.group_categories).to contain_exactly(@collaborative_category)
      expect(@course.differentiation_tag_categories).to contain_exactly(@non_collab_category)
    end

    it "includes all categories regardless of deleted status" do
      expect(@course.all_group_categories).to contain_exactly(@collaborative_category)
      expect(@course.all_differentiation_tag_categories).to contain_exactly(@non_collab_category)
    end

    it "filters groups by collaborative flag" do
      expect(@course.groups).to match_array([@collaborative_group, @deleted_collab_group])
      expect(@course.differentiation_tags).to match_array([@differentiation_tag, @deleted_tag])
    end

    it "only includes active groups in active associations" do
      expect(@course.active_groups).to contain_exactly(@collaborative_group)
      expect(@course.active_differentiation_tags).to contain_exactly(@differentiation_tag)
    end
  end

  describe "accessibility scanning" do
    let(:course) { course_model }

    describe "#exceeds_accessibility_scan_limit?" do
      before do
        allow(course.wiki_pages).to receive(:not_deleted).and_return(instance_double(ActiveRecord::Relation, count: wiki_count))
        not_excluded = instance_double(ActiveRecord::Relation, count: assignment_count)
        active_assignments = class_double(Assignment, not_excluded_from_accessibility_scan: not_excluded)
        allow(course.assignments).to receive(:active).and_return(active_assignments)
      end

      context "when total resources exceed limit" do
        let(:wiki_count) { 500 }
        let(:assignment_count) { 800 }

        it "returns true" do
          expect(course.exceeds_accessibility_scan_limit?).to be true
        end
      end

      context "when total resources are within limit" do
        let(:wiki_count) { 500 }
        let(:assignment_count) { 200 }

        it "returns false" do
          expect(course.exceeds_accessibility_scan_limit?).to be false
        end
      end

      context "when total resources equal limit" do
        let(:wiki_count) { 500 }
        let(:assignment_count) { 500 }

        it "returns false" do
          expect(course.exceeds_accessibility_scan_limit?).to be false
        end
      end
    end
  end

  describe "#active_now?" do
    let(:now) { Time.zone.now }

    def expect_active_now(expected, start_at: nil, end_at: nil, restrict: true)
      course = Course.new
      if restrict
        course.start_at = start_at
        course.conclude_at = end_at
        course.restrict_enrollments_to_course_dates = true
      else
        course.restrict_enrollments_to_course_dates = false
        enrollment_term = instance_double(EnrollmentTerm, start_at:, end_at:)
        allow(course).to receive(:enrollment_term).and_return(enrollment_term)
      end
      expect(course.active_now?).to eq(expected)
    end

    context "when restrict_enrollments_to_course_dates is true" do
      it { expect_active_now(true, start_at: nil, end_at: nil, restrict: true) }
      it { expect_active_now(true, start_at: now - 1.day, end_at: nil, restrict: true) }
      it { expect_active_now(true, start_at: nil, end_at: now + 1.day, restrict: true) }
      it { expect_active_now(true, start_at: now - 1.day, end_at: now + 1.day, restrict: true) }
      it { expect_active_now(false, start_at: now + 1.day, end_at: nil, restrict: true) }
      it { expect_active_now(false, start_at: nil, end_at: now - 1.day, restrict: true) }
      it { expect_active_now(false, start_at: now + 1.day, end_at: now + 2.days, restrict: true) }
      it { expect_active_now(false, start_at: now - 2.days, end_at: now - 1.day, restrict: true) }
    end

    context "when restrict_enrollments_to_course_dates is false" do
      it { expect_active_now(true, start_at: nil, end_at: nil, restrict: false) }
      it { expect_active_now(true, start_at: now - 1.day, end_at: nil, restrict: false) }
      it { expect_active_now(true, start_at: nil, end_at: now + 1.day, restrict: false) }
      it { expect_active_now(true, start_at: now - 1.day, end_at: now + 1.day, restrict: false) }
      it { expect_active_now(false, start_at: now + 1.day, end_at: nil, restrict: false) }
      it { expect_active_now(false, start_at: nil, end_at: now - 1.day, restrict: false) }
      it { expect_active_now(false, start_at: now + 1.day, end_at: now + 2.days, restrict: false) }
      it { expect_active_now(false, start_at: now - 2.days, end_at: now - 1.day, restrict: false) }
    end
  end

  describe "#block_content_editor_enabled?" do
    let(:course) { Course.new(account: Account.default) }

    context "when both features are enabled" do
      before do
        allow(course.account).to receive(:feature_enabled?).with(:block_content_editor).and_return(true)
        allow(course).to receive(:feature_enabled?).with(:block_content_editor_eap).and_return(true)
      end

      it "returns true" do
        expect(course.block_content_editor_enabled?).to be true
      end
    end

    context "when account feature is enabled but course feature is disabled" do
      before do
        allow(course.account).to receive(:feature_enabled?).with(:block_content_editor).and_return(true)
        allow(course).to receive(:feature_enabled?).with(:block_content_editor_eap).and_return(false)
      end

      it "returns false" do
        expect(course.block_content_editor_enabled?).to be false
      end
    end

    context "when account feature is disabled" do
      before do
        allow(course.account).to receive(:feature_enabled?).with(:block_content_editor).and_return(false)
        allow(course).to receive(:feature_enabled?).with(:block_content_editor_eap).and_return(true)
      end

      it "returns false" do
        expect(course.block_content_editor_enabled?).to be false
      end
    end

    context "when both features are disabled" do
      before do
        allow(course.account).to receive(:feature_enabled?).with(:block_content_editor).and_return(false)
        allow(course).to receive(:feature_enabled?).with(:block_content_editor_eap).and_return(false)
      end

      it "returns false" do
        expect(course.block_content_editor_enabled?).to be false
      end
    end
  end

  describe "#a11y_checker_enabled?" do
    let(:course) { Course.new(account: Account.default) }

    context "when both a11y_checker and a11y_checker_eap features are enabled" do
      before do
        allow(course.account).to receive(:feature_enabled?).with(:a11y_checker).and_return(true)
        allow(course).to receive(:feature_flag).with(:a11y_checker_eap).and_return(true)
        allow(course).to receive(:feature_enabled?).with(:a11y_checker_eap).and_return(true)
        allow(course.account).to receive(:feature_enabled?).with(:a11y_checker_ga1).and_return(false)
      end

      it "returns true" do
        expect(course.a11y_checker_enabled?).to be true
      end
    end

    context "when only a11y_checker_ga1 is enabled" do
      before do
        allow(course.account).to receive(:feature_enabled?).with(:a11y_checker).and_return(false)
        allow(course).to receive(:feature_enabled?).with(:a11y_checker_eap).and_return(false)
        allow(course.account).to receive(:feature_enabled?).with(:a11y_checker_ga1).and_return(true)
      end

      it "returns true" do
        expect(course.a11y_checker_enabled?).to be true
      end
    end

    context "when both EAP path and GA1 are enabled" do
      before do
        allow(course.account).to receive(:feature_enabled?).with(:a11y_checker).and_return(true)
        allow(course).to receive(:feature_flag).with(:a11y_checker_eap).and_return(true)
        allow(course).to receive(:feature_enabled?).with(:a11y_checker_eap).and_return(true)
        allow(course.account).to receive(:feature_enabled?).with(:a11y_checker_ga1).and_return(true)
      end

      it "returns true" do
        expect(course.a11y_checker_enabled?).to be true
      end
    end

    context "when account a11y_checker is enabled but course a11y_checker_eap is disabled and ga1 is disabled" do
      before do
        allow(course.account).to receive(:feature_enabled?).with(:a11y_checker).and_return(true)
        allow(course).to receive(:feature_flag).with(:a11y_checker_eap).and_return(true)
        allow(course).to receive(:feature_enabled?).with(:a11y_checker_eap).and_return(false)
        allow(course.account).to receive(:feature_enabled?).with(:a11y_checker_ga1).and_return(false)
      end

      it "returns false" do
        expect(course.a11y_checker_enabled?).to be false
      end
    end

    context "when account a11y_checker is disabled but course a11y_checker_eap is enabled and ga1 is disabled" do
      before do
        allow(course.account).to receive(:feature_enabled?).with(:a11y_checker).and_return(false)
        allow(course).to receive(:feature_enabled?).with(:a11y_checker_eap).and_return(true)
        allow(course.account).to receive(:feature_enabled?).with(:a11y_checker_ga1).and_return(false)
      end

      it "returns false" do
        expect(course.a11y_checker_enabled?).to be false
      end
    end

    context "when all features are disabled" do
      before do
        allow(course.account).to receive(:feature_enabled?).with(:a11y_checker).and_return(false)
        allow(course).to receive(:feature_enabled?).with(:a11y_checker_eap).and_return(false)
        allow(course.account).to receive(:feature_enabled?).with(:a11y_checker_ga1).and_return(false)
      end

      it "returns false" do
        expect(course.a11y_checker_enabled?).to be false
      end
    end
  end

  describe "syllabus versioning" do
    let(:course) { Course.create!(name: "Test Course") }

    context "when syllabus_versioning feature flag is enabled" do
      before { course.account.enable_feature!(:syllabus_versioning) }

      it "creates version when syllabus_body changes and excludes specified fields" do
        expect do
          course.update!(syllabus_body: "Initial syllabus content", name: "Updated Course Name")
        end.to change { course.versions.count }.by(1)

        version = course.versions.last
        versioned_data = YAML.safe_load(version.yaml, permitted_classes: [Time, Date, Symbol, ActiveSupport::TimeWithZone, ActiveSupport::TimeZone])
        expect(versioned_data["syllabus_body"]).to eq("Initial syllabus content")
        expect(versioned_data).to have_key("syllabus_body")
        expect(versioned_data).to have_key("name")
        Course::SIMPLY_VERSIONED_EXCLUDE_FIELDS.each do |excluded_field|
          expect(versioned_data).not_to have_key(excluded_field)
        end
      end

      it "saves original version when editing existing syllabus for the first time" do
        course.account.disable_feature!(:syllabus_versioning)
        course.update!(syllabus_body: "Original syllabus content")
        course.reload
        expect(course.versions.count).to eq(0)

        course.account.enable_feature!(:syllabus_versioning)
        expect do
          course.update!(syllabus_body: "Updated syllabus content")
        end.to change { course.versions.count }.by(2)

        first_version = course.versions.where(number: 1).first
        first_version_data = YAML.safe_load(first_version.yaml, permitted_classes: [Time, Date, Symbol, ActiveSupport::TimeWithZone, ActiveSupport::TimeZone])
        expect(first_version_data["syllabus_body"]).to eq("Original syllabus content")

        second_version = course.versions.where(number: 2).first
        second_version_data = YAML.safe_load(second_version.yaml, permitted_classes: [Time, Date, Symbol, ActiveSupport::TimeWithZone, ActiveSupport::TimeZone])
        expect(second_version_data["syllabus_body"]).to eq("Updated syllabus content")
      end

      it "does not save original version if syllabus was blank" do
        course.account.disable_feature!(:syllabus_versioning)
        course.update!(syllabus_body: nil)
        expect(course.versions.count).to eq(0)

        course.account.enable_feature!(:syllabus_versioning)
        expect do
          course.update!(syllabus_body: "New syllabus content")
        end.to change { course.versions.count }.by(1)

        version = course.versions.last
        versioned_data = YAML.safe_load(version.yaml, permitted_classes: [Time, Date, Symbol, ActiveSupport::TimeWithZone, ActiveSupport::TimeZone])
        expect(versioned_data["syllabus_body"]).to eq("New syllabus content")
      end

      it "does not save duplicate original version on subsequent edits" do
        course.account.disable_feature!(:syllabus_versioning)
        course.update!(syllabus_body: "Original syllabus content")
        course.reload
        expect(course.versions.count).to eq(0)

        course.account.enable_feature!(:syllabus_versioning)
        course.update!(syllabus_body: "First edit")
        expect(course.versions.count).to eq(2)

        expect do
          course.update!(syllabus_body: "Second edit")
        end.to change { course.versions.count }.by(1)

        expect(course.versions.count).to eq(3)
      end
    end

    context "when syllabus_versioning feature flag is disabled" do
      before { course.account.disable_feature!(:syllabus_versioning) }

      it "does not create versions when syllabus_body changes" do
        expect do
          course.update!(syllabus_body: "Initial syllabus content", name: "Updated Course Name")
        end.not_to change { course.versions.count }
      end
    end
  end

  describe "syllabus accessibility scan" do
    let(:course) { course_model }

    context "when a11y_checker_additional_resources is disabled" do
      before do
        Account.site_admin.disable_feature!(:a11y_checker_additional_resources)
        course.root_account.enable_feature!(:a11y_checker)
        course.enable_feature!(:a11y_checker_eap)
        Progress.create!(tag: Accessibility::CourseScanService::SCAN_TAG, context: course, workflow_state: "completed")
      end

      it "does not trigger accessibility scan for syllabus on update" do
        expect(Accessibility::ResourceScannerService).not_to receive(:call)

        course.update!(syllabus_body: "<h1>Test Syllabus</h1>")
      end
    end

    context "when a11y_checker_additional_resources is enabled" do
      before do
        Account.site_admin.enable_feature!(:a11y_checker_additional_resources)
        course.root_account.enable_feature!(:accessibility_automatic_scanning)
        course.root_account.enable_feature!(:a11y_checker)
        course.enable_feature!(:a11y_checker_eap)
        Progress.create!(tag: Accessibility::CourseScanService::SCAN_TAG, context: course, workflow_state: "completed")
      end

      it "triggers accessibility scan when syllabus_body changes" do
        expect(Accessibility::ResourceScannerService).to receive(:call).with(resource: course)

        course.update!(syllabus_body: "<h1>Updated Syllabus</h1>")
      end

      it "does not trigger scan when syllabus_body doesn't change" do
        course.update!(syllabus_body: "<p>Initial content</p>")

        expect(Accessibility::ResourceScannerService).not_to receive(:call)

        course.update!(name: "New Course Name")
      end

      it "does not trigger scan when syllabus_body remains blank" do
        course.update!(syllabus_body: "")

        expect(Accessibility::ResourceScannerService).not_to receive(:call)

        course.update!(syllabus_body: "")
      end

      it "triggers scan when syllabus_body changes to blank" do
        course.update!(syllabus_body: "<p>Some content</p>")

        expect(Accessibility::ResourceScannerService).to receive(:call).with(resource: course)

        course.update!(syllabus_body: "")
      end

      it "creates scan with is_syllabus flag" do
        course.update!(syllabus_body: "<h1>Test Syllabus</h1>")

        # Process the delayed job
        run_jobs

        scan = AccessibilityResourceScan.where(course_id: course.id, is_syllabus: true).last
        expect(scan).not_to be_nil
        expect(scan.is_syllabus).to be true
        expect(scan.context_id).to be_nil
        expect(scan.context_type).to be_nil
      end

      it "updates existing scan when syllabus changes again" do
        # Create initial scan
        AccessibilityResourceScan.create!(
          course:,
          is_syllabus: true,
          workflow_state: "completed",
          issue_count: 0,
          resource_name: "Course Syllabus",
          resource_workflow_state: "published"
        )

        expect(Accessibility::ResourceScannerService).to receive(:call).with(resource: course)

        course.update!(syllabus_body: "<h1>Updated Again</h1>")
      end
    end

    context "when course has no initial scan" do
      before do
        Account.site_admin.enable_feature!(:a11y_checker_additional_resources)
        course.root_account.enable_feature!(:a11y_checker)
        course.enable_feature!(:a11y_checker_eap)
        # No initial course scan exists
      end

      it "does not trigger accessibility scan for syllabus" do
        expect(Accessibility::ResourceScannerService).not_to receive(:call)

        course.update!(syllabus_body: "<h1>Test Syllabus</h1>")
      end
    end

    context "when a11y_checker is disabled" do
      before do
        Account.site_admin.enable_feature!(:a11y_checker_additional_resources)
        course.root_account.disable_feature!(:a11y_checker)
      end

      it "does not trigger accessibility scan for syllabus" do
        expect(Accessibility::ResourceScannerService).not_to receive(:call)

        course.update!(syllabus_body: "<h1>Test Syllabus</h1>")
      end
    end

    context "when additional_resources FF is on with EAP enabled (uses delegated method)" do
      before do
        Account.site_admin.enable_feature!(:a11y_checker_additional_resources)
        course.root_account.enable_feature!(:a11y_checker)
        course.root_account.enable_feature!(:accessibility_automatic_scanning)
        course.enable_feature!(:a11y_checker_eap)
        Progress.create!(tag: Accessibility::CourseScanService::SCAN_TAG, context: course, workflow_state: "completed")
      end

      it "triggers accessibility scan for syllabus on update" do
        expect(Accessibility::ResourceScannerService).to receive(:call).with(resource: course)

        course.update!(syllabus_body: "<h1>Test Syllabus with EAP</h1>")
      end
    end

    context "when additional_resources FF is on but neither EAP nor a11y_checker is enabled" do
      before do
        Account.site_admin.enable_feature!(:a11y_checker_additional_resources)
        Account.site_admin.disable_feature!(:a11y_checker_ga2_features)
        course.root_account.disable_feature!(:a11y_checker)
        # Don't set a11y_checker_eap since it requires a11y_checker to be enabled
        Progress.create!(tag: Accessibility::CourseScanService::SCAN_TAG, context: course, workflow_state: "completed")
      end

      it "does not trigger accessibility scan for syllabus on update" do
        expect(Accessibility::ResourceScannerService).not_to receive(:call)

        course.update!(syllabus_body: "<h1>Test Syllabus without proper flags</h1>")
      end
    end

    context "when additional_resources FF is on with GA2 features enabled (alternative path)" do
      before do
        Account.site_admin.enable_feature!(:a11y_checker_additional_resources)
        Account.site_admin.enable_feature!(:a11y_checker_ga2_features)
        # Don't disable a11y_checker at root account level since GA2 works at site admin level
        # But enable a11y_checker_eap requires a11y_checker to be enabled, so enable it
        course.root_account.enable_feature!(:a11y_checker)
        course.root_account.enable_feature!(:accessibility_automatic_scanning)
        course.enable_feature!(:a11y_checker_eap)
        Progress.create!(tag: Accessibility::CourseScanService::SCAN_TAG, context: course, workflow_state: "completed")
      end

      it "triggers accessibility scan for syllabus on update" do
        expect(Accessibility::ResourceScannerService).to receive(:call).with(resource: course)

        course.update!(syllabus_body: "<h1>Test Syllabus with GA2</h1>")
      end
    end

    context "when automatic scanning feature flag is disabled" do
      before do
        Account.site_admin.enable_feature!(:a11y_checker_additional_resources)
        course.root_account.enable_feature!(:a11y_checker)
        course.root_account.disable_feature!(:accessibility_automatic_scanning)
        course.enable_feature!(:a11y_checker_eap)
        Progress.create!(tag: Accessibility::CourseScanService::SCAN_TAG, context: course, workflow_state: "completed")
      end

      it "does not trigger accessibility scan for syllabus on update" do
        expect(Accessibility::ResourceScannerService).not_to receive(:call)

        course.update!(syllabus_body: "<h1>Test Syllabus</h1>")
      end
    end
  end

  describe ".preload_active_enrollments_for_permissions" do
    let(:user) { user_model }
    let(:courses) do
      Array.new(3) do
        c = course_factory(active_all: true)
        c.enroll_teacher(user, enrollment_state: "active")
        c
      end
    end

    def count_enrollment_selects(&)
      count = 0
      counter = lambda do |_name, _start, _finish, _id, payload|
        sql = payload[:sql].to_s
        count += 1 if sql.match?(/FROM (?:"\w+"\.)?"enrollments"/) && sql.include?("enrollment_states")
      end
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
      count
    end

    before do
      courses # force creation before measuring
      Rails.cache.clear
    end

    it "collapses per-course permission checks to a single query" do
      RequestCache.enable do
        count = count_enrollment_selects do
          Course.preload_active_enrollments_for_permissions(user, courses)
          courses.each { |c| c.active_enrollment_allows(user, :manage_course_content_edit) }
        end
        expect(count).to eq(1)
      end
    end

    it "issues a query per course without the preload (baseline)" do
      RequestCache.enable do
        count = count_enrollment_selects do
          courses.each { |c| c.active_enrollment_allows(user, :manage_course_content_edit) }
        end
        expect(count).to eq(courses.size)
      end
    end

    it "returns the same permission result as direct checks" do
      expected = courses.map { |c| c.active_enrollment_allows(user, :manage_course_content_edit) }
      Rails.cache.clear
      RequestCache.enable do
        Course.preload_active_enrollments_for_permissions(user, courses)
        actual = courses.map { |c| c.active_enrollment_allows(user, :manage_course_content_edit) }
        expect(actual).to eq(expected)
      end
    end

    it "filters out non-admin enrollments for unpublished courses" do
      unpublished = course_factory(account: Account.default)
      unpublished.enroll_student(user, enrollment_state: "active")
      unpublished.enroll_teacher(user, enrollment_state: "active")
      expect(unpublished).to be_created.or be_claimed
      RequestCache.enable do
        Course.preload_active_enrollments_for_permissions(user, [unpublished])
        cached = RequestCache.cache("active_enrollments_for_permissions2", user, unpublished, true) { :missing }
        expect(cached).not_to eq(:missing)
        expect(cached.map(&:type)).to contain_exactly("TeacherEnrollment")
      end
    end

    it "no-ops with nil user" do
      expect { Course.preload_active_enrollments_for_permissions(nil, courses) }.not_to raise_error
    end

    it "no-ops with empty courses" do
      expect { Course.preload_active_enrollments_for_permissions(user, []) }.not_to raise_error
    end

    context "with courses on multiple shards" do
      specs_require_sharding

      it "groups by shard and returns correct permission results across shards" do
        cross_shard_user = user_factory(active_all: true)
        shard1_course = nil
        shard2_course = nil

        @shard1.activate do
          shard1_course = course_factory(active_all: true, account: Account.create!)
          shard1_course.enroll_teacher(cross_shard_user, enrollment_state: "active")
        end

        @shard2.activate do
          shard2_course = course_factory(active_all: true, account: Account.create!)
          shard2_course.enroll_teacher(cross_shard_user, enrollment_state: "active")
        end

        Rails.cache.clear

        RequestCache.enable do
          Course.preload_active_enrollments_for_permissions(cross_shard_user, [shard1_course, shard2_course])
          expect(shard1_course.active_enrollment_allows(cross_shard_user, :manage_course_content_edit)).to be true
          expect(shard2_course.active_enrollment_allows(cross_shard_user, :manage_course_content_edit)).to be true
        end
      end
    end
  end
end
