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

require_relative "../selenium/helpers/groups_common"

# Please add all new instance method tests in spec/models/assignment_instance_methods_spec.rb
describe Assignment do
  before :once do
    course_with_teacher(active_all: true)
    @initial_student = student_in_course(active_all: true, user_name: "a student").user
  end

  it "creates a new instance given valid attributes" do
    assignment = @course.assignments.create!(assignment_valid_attributes)
    expect(assignment).to be_valid
  end

  it "has a useful state machine" do
    assignment_model(course: @course)
    expect(@a.state).to be(:published)
    @a.unpublish
    expect(@a.state).to be(:unpublished)
  end

  it "is always associated with a group" do
    assignment_model(course: @course)
    @assignment.save!
    expect(@assignment.assignment_group).not_to be_nil
  end

  it "is associated with a group when the course has no active groups" do
    @course.require_assignment_group
    @course.assignment_groups.first.destroy
    expect(@course.assignment_groups.size).to eq 1
    expect(@course.assignment_groups.active.size).to eq 0
    @assignment = assignment_model(course: @course)
    expect(@assignment.assignment_group).not_to be_nil
  end

  it "touches assignment group on create/save" do
    group = @course.assignment_groups.create!(name: "Assignments")
    AssignmentGroup.where(id: group).update_all(updated_at: 1.hour.ago)
    orig_time = group.reload.updated_at.to_i
    a = @course.assignments.build("title" => "test")
    a.assignment_group = group
    a.save!
    expect(@course.assignments.count).to eq 1
    group.reload
    expect(group.updated_at.to_i).not_to eq orig_time
  end

  it "is able to submit homework" do
    setup_assignment_with_homework
    expect(@assignment.submissions.size).to be(1)
    @submission = @assignment.submissions.first
    expect(@submission.user_id).to eql(@user.id)
    expect(@submission.versions.length).to be(1)
  end

  it "validates grading_type inclusion" do
    @invalid_grading_type = "invalid"
    @assignment = Assignment.new(assignment_valid_attributes.merge({
                                                                     course: @course,
                                                                     grading_type: @invalid_grading_type
                                                                   }))

    expect(@assignment).not_to be_valid
    expect(@assignment.errors[:grading_type]).not_to be_nil
  end

  it "versions attachment associations with the assignment" do
    attachment_model(context: @course)
    assignment = @course.assignments.create!(description: "file linke: <a href='/courses/#{@course.id}/files/#{@attachment.id}/download'>file</a>", updating_user: @teacher)
    assignment.update(description: "meh")

    expect(YAML.load(assignment.versions.find_by(number: 1).yaml)["attachment_associations"][0]).to include({
                                                                                                              attachment_id: @attachment.id,
                                                                                                              context_id: assignment.id,
                                                                                                              context_type: "Assignment",
                                                                                                              root_account_id: @course.root_account_id,
                                                                                                              user_id: @teacher.id,
                                                                                                              context_concern: nil
                                                                                                            })
  end

  describe "default values" do
  end

  describe "callbacks" do
    describe "apply_late_policy" do
      it "calls apply_late_policy for the assignment if points_possible changes" do
        assignment = @course.assignments.new(assignment_valid_attributes)
        expect(LatePolicyApplicator).to receive(:for_assignment).with(assignment)

        assignment.update!(points_possible: 3.14)
      end

      it "invokes the LatePolicyApplicator for this assignment if grading type changes but due dates do not" do
        assignment = @course.assignments.new(assignment_valid_attributes)

        allow(assignment).to receive_messages(update_cached_due_dates?: false, saved_change_to_grading_type?: true)
        expect(LatePolicyApplicator).to receive(:for_assignment).with(assignment)

        assignment.save!
      end

      it "invokes the LatePolicyApplicator only once if grading type changes and due dates also change" do
        assignment = @course.assignments.new(assignment_valid_attributes)

        allow(assignment).to receive_messages(update_cached_due_dates?: true, saved_change_to_grading_type?: true)
        expect(LatePolicyApplicator).to receive(:for_assignment).with(assignment).once

        assignment.save!
      end

      it "does not invoke the LatePolicyApplicator if neither grading type nor due dates change" do
        assignment = @course.assignments.new(assignment_valid_attributes)

        allow(assignment).to receive_messages(update_cached_due_dates?: false, saved_change_to_grading_type?: false)
        expect(LatePolicyApplicator).not_to receive(:for_assignment).with(assignment)

        assignment.save!
      end

      it "invokes the LatePolicyApplicator only once if grading type does not change but due dates change" do
        assignment = @course.assignments.new(assignment_valid_attributes)

        allow(assignment).to receive_messages(update_cached_due_dates?: true, saved_change_to_grading_type?: false)
        expect(LatePolicyApplicator).to receive(:for_assignment).with(assignment).once

        assignment.save!
      end
    end

    describe "update_cached_due_dates" do
      it "invokes SubmissionLifecycleManager if due_at is changed" do
        assignment = @course.assignments.new(assignment_valid_attributes)
        expect(SubmissionLifecycleManager).to receive(:recompute).with(assignment, update_grades: true)

        assignment.update!(due_at: assignment.due_at + 1.day)
      end

      it "invokes SubmissionLifecycleManager if workflow_state is changed" do
        assignment = @course.assignments.new(assignment_valid_attributes)
        expect(SubmissionLifecycleManager).to receive(:recompute).with(assignment, update_grades: true)

        assignment.destroy
      end

      it "invokes SubmissionLifecycleManager if only_visible_to_overrides is changed" do
        assignment = @course.assignments.new(assignment_valid_attributes)
        expect(SubmissionLifecycleManager).to receive(:recompute).with(assignment, update_grades: true)

        assignment.update!(only_visible_to_overrides: !assignment.only_visible_to_overrides?)
      end

      it "invokes SubmissionLifecycleManager if called in a before_save context" do
        assignment = @course.assignments.new(assignment_valid_attributes)
        allow(assignment).to receive(:update_cached_due_dates?).and_return(true)
        expect(SubmissionLifecycleManager).to receive(:recompute).with(assignment, update_grades: true)

        assignment.save!
      end

      it "invokes SubmissionLifecycleManager if called in an after_save context" do
        assignment = @course.assignments.new(assignment_valid_attributes)

        Assignment.suspend_callbacks(:update_cached_due_dates) do
          assignment.update!(due_at: assignment.due_at + 1.day)
        end

        expect(SubmissionLifecycleManager).to receive(:recompute).with(assignment, update_grades: true)

        assignment.update_cached_due_dates
      end

      it "does not invoke SubmissionLifecycleManager on an unchanged assignment in a before_save context" do
        assignment = Assignment.suspend_callbacks(:update_cached_due_dates) do
          @course.assignments.create(assignment_valid_attributes)
        end
        assignment.reload

        expect(SubmissionLifecycleManager).not_to receive(:recompute)
        assignment.update_cached_due_dates
      end
    end

    describe "automatic setting of post policies" do
      let(:teacher) { @course.enroll_teacher(User.create!, enrollment_state: :active).user }

      context "for newly-created assignments" do
        it "the post policy is set to manual for a manually-posted course" do
          @course.default_post_policy.update!(post_manually: true)
          assignment = @course.assignments.create!
          expect(assignment.post_policy).to be_post_manually
        end

        it "the post policy is set to automatic for a automatically-posted course" do
          @course.default_post_policy.update!(post_manually: false)
          assignment = @course.assignments.create!
          expect(assignment.post_policy).not_to be_post_manually
        end

        it "the post policy is set to automatic if the course has no post policy" do
          @course.default_post_policy.destroy
          assignment = @course.assignments.create!
          expect(assignment.post_policy).not_to be_post_manually
        end

        it "the assignment receives its own PostPolicy object" do
          assignment = @course.assignments.create!
          expect(assignment.post_policy).to be_present
        end
      end

      context "when muting an assignment" do
        it "sets the post policy of the assignment to manual" do
          assignment = @course.assignments.create!
          assignment.update!(muted: false)
          assignment.mute!

          expect(assignment.post_policy).to be_post_manually
        end
      end

      context "when unmuting an assignment" do
        it "sets the post policy of assignments to automatic" do
          assignment = @course.assignments.create!
          assignment.unmute!

          expect(assignment.post_policy).not_to be_post_manually
        end
      end
    end

    describe "#supports_grade_by_question?" do
      it "returns false when the assignment is not a quiz" do
        assignment = @course.assignments.create!(submission_types: "online_text_entry")
        expect(assignment.supports_grade_by_question?).to be false
      end

      it "returns true when the assignment is a classic quiz" do
        assignment = @course.assignments.create!(submission_types: "online_quiz")
        expect(assignment.reload.supports_grade_by_question?).to be true
      end
    end

    describe "#submitted?" do
      before do
        @assignment = @course.assignments.create!(submission_types: "online_text_entry")
      end

      it "returns false when the student is not assigned" do
        @assignment.update!(only_visible_to_overrides: true)
        expect(@assignment.submitted?(user: @initial_student)).to be false
        expect(@assignment.submitted?(submission: @assignment.submission_for_student(@initial_student))).to be false
      end

      it "returns false when the student is assigned, but hasn't submitted" do
        expect(@assignment.submitted?(user: @initial_student)).to be false
        expect(@assignment.submitted?(submission: @assignment.submission_for_student(@initial_student))).to be false
      end

      it "returns true when the student is assigned and hasn't submitted, but the assignment is non-digital" do
        @assignment.update!(submission_types: "on_paper")
        expect(@assignment.submitted?(user: @initial_student)).to be true
        expect(@assignment.submitted?(submission: @assignment.submission_for_student(@initial_student))).to be true
      end

      it "returns true when the student has submitted" do
        @assignment.submit_homework(@initial_student, body: "hi")
        expect(@assignment.submitted?(user: @initial_student)).to be true
        expect(@assignment.submitted?(submission: @assignment.submission_for_student(@initial_student))).to be true
      end
    end

    describe "multiple_distinct_due_dates?" do
      it "returns true if the assignment has multiple unique due dates" do
        course_with_teacher(active_all: true)
        student_in_course(active_all: true, user_name: "some user")
        student_in_course(active_all: true, user_name: "some user2")
        assignment = @course.assignments.create!(due_at: 5.days.from_now)
        expect { create_adhoc_override_for_assignment(assignment, @student, due_at: 2.days.from_now) }.to change { assignment.reload.multiple_distinct_due_dates? }.from(false).to(true)
      end
    end

    describe "#assigned_to_student" do
      it "returns assignments assigned to the given student" do
        assignment = @course.assignments.create!
        expect(@course.assignments.assigned_to_student(@initial_student.id)).to include assignment
      end

      it "does not return assignments not assigned to the given student" do
        new_student = student_in_course(course: @course, active_all: true, user_name: "new student").user
        assignment = @course.assignments.create!(only_visible_to_overrides: true)
        create_adhoc_override_for_assignment(assignment, new_student)
        aggregate_failures do
          expect(@course.assignments.assigned_to_student(new_student.id)).to include assignment
          expect(@course.assignments.assigned_to_student(@initial_student.id)).not_to include assignment
        end
      end

      it "returns assignments for a which a student does not have visibility but is assigned" do
        assignment = @course.assignments.create!
        # deactivated students can not view assignments they are assigned to
        @course.enrollments.find_by(user: @initial_student).deactivate
        expect(@course.assignments.assigned_to_student(@initial_student.id)).to include assignment
      end
    end

    describe "#update_submittable" do
      before do
        Timecop.freeze(1.day.ago) do
          assignment_quiz([], course: @course)
        end
      end

      let(:assignment) { @assignment }
      let(:quiz) { @quiz }

      context "for an assignment with an associated quiz" do
        it "updates the quiz when the assignment is updated normally" do
          course_attachment = attachment_model(context: @course)
          expect do
            assignment.title = "a new and even better title"
            assignment.description = "<img src='/courses/#{@course.id}/attachments/#{course_attachment.id}' /> something something"
            assignment.saving_user = @teacher
            assignment.save!
          end.to change { quiz.reload.updated_at }
        end

        it "does not attempt to update the quiz when posting/hiding changes the assignment's muted status" do
          expect do
            assignment.hide_submissions(submission_ids: assignment.submissions.pluck(:id))
          end.not_to change { quiz.reload.updated_at }
        end
      end
    end

    describe "sets root_account_id from Context" do
      it "sets root_account_id before_create" do
        assignment = Assignment.create!(
          course: @course,
          name: "some assignment"
        )
        expect(assignment.root_account_id).to eq @course.root_account_id
      end
    end

    describe "assignment changes that impact submission grades" do
      before(:once) do
        @assignment = @course.assignments.create!(grading_type: "points")
        @assignment.grade_student(@student, grade: 5, grader: @teacher)
        @assistant = User.create!
        @course.enroll_ta(@assistant, enrollment_state: "active")
      end

      let(:submission) { @assignment.submissions.find_by(user: @student) }

      it "updates the grader on submissions to the updating user" do
        @assignment.updating_user = @assistant
        @assignment.grading_type = "percent"
        expect { @assignment.save! }.to change {
          submission.reload.grader
        }.from(@teacher).to(@assistant)
      end

      it "does not update the grader if the change does not impact grades" do
        @assignment.updating_user = @assistant
        @assignment.title = "This Won't Impact Grades!"
        expect { @assignment.save! }.not_to change {
          submission.reload.grader
        }.from(@teacher)
      end

      it "does not update the grader if updating user is not available" do
        @assignment.grading_type = "percent"
        expect { @assignment.save! }.not_to change {
          submission.reload.grader
        }.from(@teacher)
      end
    end

    describe "mark_module_progressions_outdated" do
      before :once do
        @assignment = @course.assignments.create!(assignment_valid_attributes)
        @module = @course.context_modules.create!(name: "a module")
        @module.publish
        tag = @module.add_item({ id: @assignment.id, type: "assignment" })
        @module.completion_requirements = { tag.id => { type: "must_view" } }
        @module.save!
        @module.evaluate_for(@initial_student)
      end

      it "updates course's modules' progressions and associated users when dates are updated" do
        progression = ContextModuleProgression.for_course(@course).for_user(@initial_student).first
        expect(progression.current).to be_truthy
        initial_timestamp = @initial_student.updated_at
        @assignment.due_at = 5.days.from_now
        @assignment.save!
        expect(progression.reload.current).to be_falsey
        expect(@initial_student.reload.updated_at > initial_timestamp).to be_truthy
      end

      it "does not update progressions if due date info is unchanged" do
        progression = ContextModuleProgression.for_course(@course).for_user(@initial_student).first
        expect(progression.current).to be_truthy
        @assignment.title = "hello!"
        @assignment.save!
        expect(progression.reload.current).to be_truthy
      end
    end
  end

  describe "scope: expects_submissions" do
    it "includes assignments expecting online submissions" do
      assignment_model(submission_types: "online_text_entry,online_url,online_upload", course: @course)
      expect(Assignment.submittable).not_to be_empty
    end

    it "excludes submissions for assignments expecting on_paper submissions" do
      assignment_model(submission_types: "on_paper", course: @course)
      expect(Assignment.submittable).to be_empty
    end

    it "excludes submissions for assignments not expecting submissions" do
      assignment_model(submission_types: "none", course: @course)
      expect(Assignment.submittable).to be_empty
    end
  end

  describe "scope: expecting_submission" do
    it "includes assignments expecting online submissions" do
      assignment_model(submission_types: "online_text_entry,online_url,online_upload", course: @course)
      expect(Assignment.expecting_submission).not_to be_empty
    end

    it "optionally excludes other assignment types" do
      assignment_model(submission_types: "online_url", course: @course)
      expect(Assignment.expecting_submission(additional_excludes: "online_url")).to be_empty
    end

    it "excludes submissions for assignments expecting on_paper submissions" do
      assignment_model(submission_types: "on_paper", course: @course)
      expect(Assignment.expecting_submission).to be_empty
    end

    it "excludes submissions for assignments not expecting submissions" do
      assignment_model(submission_types: "none", course: @course)
      expect(Assignment.expecting_submission).to be_empty
    end

    it "excludes submissions for not graded assignments" do
      assignment_model(submission_types: "not_graded", course: @course)
      expect(Assignment.expecting_submission).to be_empty
    end
  end

  describe "#visible_to_students_in_course_with_da" do
    let(:student_enrollment) { @course.enrollments.find_by(user: @student) }
    let(:visible_assignments) do
      Assignment.visible_to_students_in_course_with_da([@student.id], [@course.id])
    end

    it "excludes unpublished assignments" do
      assignment = @course.assignments.create!(workflow_state: "unpublished")
      expect(visible_assignments).not_to include assignment
    end

    it "excludes assignments not assigned to the given user" do
      section = @course.course_sections.create!
      assignment = @course.assignments.create!(only_visible_to_overrides: true)
      create_section_override_for_assignment(assignment, course_section: section)
      expect(visible_assignments).not_to include assignment
    end

    it "excludes assignments assigned to a deactivated enrollment for the given user" do
      assignment = @course.assignments.create!(only_visible_to_overrides: true)
      create_section_override_for_assignment(assignment, course_section: student_enrollment.course_section)
      student_enrollment.deactivate
      expect(visible_assignments).not_to include assignment
    end

    it "excludes assignments that were assigned to the given user and then unassigned" do
      section = @course.course_sections.create!
      assignment = @course.assignments.create! # initially assigned
      assignment.update!(only_visible_to_overrides: true) # unassigned
      create_section_override_for_assignment(assignment, course_section: section)
      expect(visible_assignments).not_to include assignment
    end

    it "excludes assignments for which the given user submitted something before being unassigned" do
      section = @course.course_sections.create!
      assignment = @course.assignments.create!(submission_types: ["online_text_entry"]) # initially assigned
      assignment.submit_homework(@student, submission_type: :online_text_entry, body: :foo)
      assignment.update!(only_visible_to_overrides: true) # unassigned
      create_section_override_for_assignment(assignment, course_section: section)
      expect(visible_assignments).not_to include assignment
    end

    it "includes assignments assigned to a concluded enrollment for the given user if due date in past" do
      one_week_prev = 1.week.ago
      assignment = @course.assignments.create!(only_visible_to_overrides: true, due_at: one_week_prev)
      create_section_override_for_assignment(assignment, course_section: student_enrollment.course_section, due_at: one_week_prev)
      student_enrollment.conclude
      expect(visible_assignments).to include assignment
    end

    it "includes assignments assigned to an active enrollment for the given user" do
      assignment = @course.assignments.create!(only_visible_to_overrides: true)
      create_section_override_for_assignment(assignment, course_section: student_enrollment.course_section)
      expect(visible_assignments).to include assignment
    end
  end

  describe "#annotated_document?" do
    before(:once) do
      @assignment = @course.assignments.build
    end

    it 'returns true if submission_types equals "student_annotation"' do
      @assignment.submission_types = "student_annotation"
      expect(@assignment).to be_annotated_document
    end

    it 'returns true if submission_types contains "student_annotation"' do
      @assignment.submission_types = "online_upload,student_annotation"
      expect(@assignment).to be_annotated_document
    end

    it "returns false if submission_types is nil" do
      expect(@assignment).not_to be_annotated_document
    end

    it "returns false if submission_types does not include student_annotation" do
      @assignment.submission_types = "online_upload"
      expect(@assignment).not_to be_annotated_document
    end
  end

  describe "#user_can_read_grades?" do
    let_once(:assignment) { @course.assignments.create! }

    it "returns true when the user has permission to manage grades" do
      @course.root_account.role_overrides.create!(permission: "manage_grades", enabled: true, role: teacher_role)
      @course.root_account.role_overrides.create!(permission: "view_all_grades", enabled: false, role: teacher_role)
      expect(assignment.user_can_read_grades?(@teacher)).to be true
    end

    it "returns true when the user has permission to view all grades" do
      @course.root_account.role_overrides.create!(permission: "manage_grades", enabled: false, role: teacher_role)
      @course.root_account.role_overrides.create!(permission: "view_all_grades", enabled: true, role: teacher_role)
      expect(assignment.user_can_read_grades?(@teacher)).to be true
    end

    it "returns false when the user does not have sufficient privileges" do
      @course.root_account.role_overrides.create!(permission: "manage_grades", enabled: false, role: teacher_role)
      @course.root_account.role_overrides.create!(permission: "view_all_grades", enabled: false, role: teacher_role)
      expect(assignment.user_can_read_grades?(@teacher)).to be false
    end
  end

  describe "#can_read_assignment?" do
    let_once(:course) { Course.create! }
    let_once(:teacher) { course_with_teacher(course:, active_all: true).user }
    let_once(:student) { student_in_course(course:, active_all: true).user }
    let_once(:admin) { account_admin_user(account: course.account) }
    let_once(:ta) { ta_in_course(course:, active_all: true).user }
    let_once(:assignment) { course.assignments.create!(title: "Test Assignment") }

    context "when assignment is published" do
      before { assignment.update!(workflow_state: "published") }

      it "returns true for teacher with read permission" do
        expect(assignment.can_read_assignment?(teacher)).to be true
      end

      it "returns true for admin with read permission" do
        expect(assignment.can_read_assignment?(admin)).to be true
      end

      it "returns true for TA with read permission" do
        expect(assignment.can_read_assignment?(ta)).to be true
      end

      it "returns false for nil user" do
        expect(assignment.can_read_assignment?(nil)).to be false
      end

      it "returns false for user without read permission" do
        other_course = Course.create!
        other_teacher = course_with_teacher(course: other_course, active_all: true).user
        expect(assignment.can_read_assignment?(other_teacher)).to be false
      end

      it "returns false for student with deactivated enrollment" do
        student_enrollment = course.enrollments.find_by(user: student)
        student_enrollment.deactivate
        expect(assignment.can_read_assignment?(student)).to be false
      end

      it "returns false for user from different account without cross-account access" do
        other_account = Account.create!
        other_course = other_account.courses.create!
        other_user = course_with_teacher(course: other_course, active_all: true).user
        expect(assignment.can_read_assignment?(other_user)).to be false
      end

      it "returns false for user without enrollment" do
        random_user = User.create!
        expect(assignment.can_read_assignment?(random_user)).to be false
      end

      it "returns true for student with concluded course" do
        course.complete!
        expect(assignment.can_read_assignment?(student)).to be true
      end

      it "returns true for teacher with concluded course" do
        course.complete!
        expect(assignment.can_read_assignment?(teacher)).to be true
      end

      it "returns true for TA with concluded course" do
        course.complete!
        expect(assignment.can_read_assignment?(ta)).to be true
      end
    end

    context "when assignment is unpublished" do
      before { assignment.update!(workflow_state: "unpublished") }

      it "returns true for teacher with view_unpublished_items permission" do
        expect(assignment.can_read_assignment?(teacher)).to be true
      end

      it "returns true for admin with view_unpublished_items permission" do
        expect(assignment.can_read_assignment?(admin)).to be true
      end

      it "returns true for ta with view_unpublished_items permission" do
        expect(assignment.can_read_assignment?(ta)).to be true
      end

      it "returns false for student without view_unpublished_items permission" do
        expect(assignment.can_read_assignment?(student)).to be false
      end

      it "returns false for nil user" do
        expect(assignment.can_read_assignment?(nil)).to be false
      end

      it "returns false for admin without read_course_content permission" do
        account = course.root_account
        role = custom_account_role("CustomAccountUser", account:)
        RoleOverride.manage_role_override(account, role, :read_course_content, override: false)
        custom_admin = account_admin_user(account:, role:, active_all: true)
        expect(assignment.can_read_assignment?(custom_admin)).to be false
      end

      it "returns true for admin with read_course_content permission" do
        account = course.root_account
        role = custom_account_role("CustomAccountUser", account:)
        RoleOverride.manage_role_override(account, role, :read_course_content, override: true)
        custom_admin = account_admin_user(account:, role:, active_all: true)
        expect(assignment.can_read_assignment?(custom_admin)).to be true
      end

      it "returns true when passed with valid session parameter" do
        session = { user_id: teacher.id }
        expect(assignment.can_read_assignment?(teacher, session)).to be true
      end

      it "returns true when passed with nil session parameter" do
        expect(assignment.can_read_assignment?(teacher, nil)).to be true
      end

      it "returns true for teacher with concluded enrollment" do
        teacher_enrollment = course.enrollments.find_by(user: teacher)
        teacher_enrollment.conclude
        expect(assignment.can_read_assignment?(teacher)).to be true
      end

      it "returns true for ta with concluded enrollment" do
        ta_enrollment = course.enrollments.find_by(user: ta)
        ta_enrollment.conclude
        expect(assignment.can_read_assignment?(ta)).to be true
      end
    end
  end

  describe "#duplicate" do
    it "duplicates the assignment" do
      assignment = assignment_model(course: @course, title: "Wiki Assignment")
      rubric = @course.rubrics.create! { |r| r.user = @teacher }
      rubric_association_params = ActiveSupport::HashWithIndifferentAccess.new({
                                                                                 hide_score_total: "0",
                                                                                 purpose: "grading",
                                                                                 skip_updating_points_possible: false,
                                                                                 update_if_existing: true,
                                                                                 use_for_grading: "1",
                                                                                 association_object: assignment
                                                                               })

      rubric_assoc = RubricAssociation.generate(@teacher, rubric, @course, rubric_association_params)
      assignment.rubric_association = rubric_assoc
      assignment.attachments.push(Attachment.new)
      assignment.submissions.push(Submission.new)
      new_assignment = assignment.duplicate
      expect(new_assignment.id).to be_nil
      expect(new_assignment.new_record?).to be true
      expect(new_assignment.attachments.length).to be(0)
      expect(new_assignment.submissions.length).to be(0)
      expect(new_assignment.rubric_association).not_to be_nil
      expect(new_assignment.title).to eq "Wiki Assignment Copy"
      expect(new_assignment.duplicate_of).to eq assignment
      expect(new_assignment.workflow_state).to eq "unpublished"
      new_assignment.save!
      new_assignment2 = assignment.duplicate
      expect(new_assignment2.title).to eq "Wiki Assignment Copy 2"
      new_assignment2.save!
      expect(assignment.duplicates).to match_array [new_assignment, new_assignment2]
      # Go back to the first new assignment to test something just ending in
      # "Copy"
      new_assignment3 = new_assignment.duplicate
      expect(new_assignment3.title).to eq "Wiki Assignment Copy 3"
    end

    it "does not duplicate the sis_source_id" do
      assignment = @course.assignments.create!(sis_source_id: "abc")
      new_assignment = assignment.duplicate
      expect(new_assignment).to be_valid
      expect(new_assignment.sis_source_id).to be_nil
    end

    it "does not explode duplicating a mismatched rubric association" do
      assmt = @course.assignments.create!(title: "assmt", points_possible: 3)
      rubric = @course.rubrics.new(title: "rubric")
      rubric.update_with_association(@teacher,
                                     {
                                       criteria: { "0" => { description: "correctness", points: 15, ratings: { "0" => { points: 15, description: "a description" } }, }, },
                                     },
                                     @course,
                                     {
                                       association_object: assmt,
                                       update_if_existing: true,
                                       use_for_grading: "1",
                                       purpose: "grading",
                                       skip_updating_points_possible: true
                                     })
      new_assmt = assmt.reload.duplicate
      new_assmt.save!
      expect(new_assmt.points_possible).to eq 3
    end

    context "with an assignment that can't be duplicated" do
      let(:assignment) { @course.assignments.create!(assignment_valid_attributes) }

      before { allow(assignment).to receive(:can_duplicate?).and_return(false) }

      it "raises an exception" do
        expect { assignment.duplicate }.to raise_error(RuntimeError)
      end
    end
  end

  describe "#can_duplicate?" do
    subject { assignment.can_duplicate? }

    let(:assignment) { @course.assignments.create!(assignment_valid_attributes) }

    context "with a regular assignment" do
      it { is_expected.to be true }
    end

    context "with a quiz" do
      before { allow(assignment).to receive(:quiz?).and_return(true) }

      it { is_expected.to be false }
    end
  end

  describe "#representatives" do
    it "optionally returns group members along with the reps" do
      @first_student = @student
      @second_student = student_in_course(active_all: true).user
      group_category = @course.group_categories.create!(name: "My Category")
      group = @course.groups.create!(name: "My Group", group_category:)
      group.add_user(@first_student)
      group.add_user(@second_student)
      group.save!
      assignment = @course.assignments.create!(assignment_valid_attributes.merge(group_category:))
      rep, others = assignment.representatives(user: @teacher, include_others: true).first
      aggregate_failures do
        expect(rep.id).to eq @first_student.id
        expect(others.count).to eq 1
        expect(others.first.id).to eq @second_student.id
      end
    end

    context "when filtering by section" do
      before(:once) do
        @student_enrollment = @enrollment
        @assignment = @course.assignments.create!(assignment_valid_attributes)
      end

      describe "concluded students" do
        before(:once) do
          @student_enrollment.conclude
        end

        it "excludes concluded students by default" do
          representatives = @assignment.representatives(
            user: @teacher,
            section_id: @student_enrollment.course_section_id
          )
          expect(representatives).not_to include @initial_student
        end

        it "includes concluded students if the includes param has :completed" do
          representatives = @assignment.representatives(
            user: @teacher,
            includes: [:completed],
            section_id: @student_enrollment.course_section_id
          )
          expect(representatives).to include @initial_student
        end

        it "excludes concluded students if the includes param does not have :completed" do
          representatives = @assignment.representatives(
            user: @teacher,
            includes: [:inactive],
            section_id: @student_enrollment.course_section_id
          )
          expect(representatives).not_to include @initial_student
        end
      end

      describe "deactivated students" do
        before(:once) do
          @student_enrollment.deactivate
        end

        it "includes deactivated students by default" do
          representatives = @assignment.representatives(
            user: @teacher,
            section_id: @student_enrollment.course_section_id
          )
          expect(representatives).to include @initial_student
        end

        it "includes deactivated students if the includes param has :inactive" do
          representatives = @assignment.representatives(
            user: @teacher,
            includes: [:inactive],
            section_id: @student_enrollment.course_section_id
          )
          expect(representatives).to include @initial_student
        end

        it "excludes deactivated students if the includes param does not have :inactive" do
          representatives = @assignment.representatives(
            user: @teacher,
            includes: [:completed],
            section_id: @student_enrollment.course_section_id
          )
          expect(representatives).not_to include @initial_student
        end
      end
    end

    context "individual students" do
      it "sorts by sortable_name" do
        student_one = student_in_course(
          active_all: true, name: "Frodo Bravo", sortable_name: "Bravo, Frodo"
        ).user
        student_two = student_in_course(
          active_all: true, name: "Alfred Charlie", sortable_name: "Charlie, Alfred"
        ).user
        student_three = student_in_course(
          active_all: true, name: "Beauregard Alpha", sortable_name: "Alpha, Beauregard"
        ).user

        expect(User).to receive(:best_unicode_collation_key).with("sortable_name").and_call_original

        assignment = @course.assignments.create!(assignment_valid_attributes)
        representatives = assignment.representatives(user: @teacher)

        expect(representatives[0].name).to eql(student_three.name)
        expect(representatives[1].name).to eql(student_one.name)
        expect(representatives[2].name).to eql(student_two.name)
      end
    end

    context "group assignments with all students assigned to a group" do
      include GroupsCommon

      it "sorts by group name" do
        student_one = student_in_course(
          active_all: true, name: "Frodo Bravo", sortable_name: "Bravo, Frodo"
        ).user
        student_two = student_in_course(
          active_all: true, name: "Alfred Charlie", sortable_name: "Charlie, Alfred"
        ).user
        student_three = student_in_course(
          active_all: true, name: "Beauregard Alpha", sortable_name: "Alpha, Beauregard"
        ).user

        group_category = @course.group_categories.create!(name: "Test Group Set")
        group_one = @course.groups.create!(name: "Group B", group_category:)
        group_two = @course.groups.create!(name: "Group A", group_category:)
        group_three = @course.groups.create!(name: "Group C", group_category:)

        add_user_to_group(student_one, group_one, is_leader: true)
        add_user_to_group(student_two, group_two, is_leader: true)
        add_user_to_group(student_three, group_three, is_leader: true)
        add_user_to_group(@initial_student, group_three, is_leader: true)

        assignment = @course.assignments.create!(
          assignment_valid_attributes.merge(
            group_category:,
            grade_group_students_individually: false
          )
        )

        expect(Canvas::ICU).to receive(:collate_by).and_call_original

        representatives = assignment.representatives(user: @teacher)

        expect(representatives[0].name).to eql(group_two.name)
        expect(representatives[1].name).to eql(group_one.name)
        expect(representatives[2].name).to eql(group_three.name)
      end
    end

    context "group assignments with no students assigned to a group" do
      it "sorts by sortable_name" do
        student_one = student_in_course(
          active_all: true, name: "Frodo Bravo", sortable_name: "Bravo, Frodo"
        ).user
        student_two = student_in_course(
          active_all: true, name: "Alfred Charlie", sortable_name: "Charlie, Alfred"
        ).user
        student_three = student_in_course(
          active_all: true, name: "Beauregard Alpha", sortable_name: "Alpha, Beauregard"
        ).user

        group_category = @course.group_categories.create!(name: "Test Group Set")

        assignment = @course.assignments.create!(
          assignment_valid_attributes.merge(
            group_category:,
            grade_group_students_individually: false
          )
        )

        expect(Canvas::ICU).to receive(:collate_by).and_call_original

        representatives = assignment.representatives(user: @teacher)

        expect(representatives[0].name).to eql(student_three.name)
        expect(representatives[1].name).to eql(student_one.name)
        expect(representatives[2].name).to eql(student_two.name)
        expect(representatives[3].name).to eql(@initial_student.name)
      end
    end

    context "group assignments with some students assigned to a group and some not" do
      include GroupsCommon

      it "sorts by student name and group name" do
        student_one = student_in_course(
          active_all: true, name: "Frodo Bravo", sortable_name: "Bravo, Frodo"
        ).user
        student_two = student_in_course(
          active_all: true, name: "Alfred Charlie", sortable_name: "Charlie, Alfred"
        ).user
        student_three = student_in_course(
          active_all: true, name: "Beauregard Alpha", sortable_name: "Alpha, Beauregard"
        ).user

        group_category = @course.group_categories.create!(name: "Test Group Set")
        group_one = @course.groups.create!(name: "Group B", group_category:)
        group_two = @course.groups.create!(name: "Group A", group_category:)

        add_user_to_group(student_one, group_one, is_leader: true)
        add_user_to_group(student_two, group_two, is_leader: true)

        assignment = @course.assignments.create!(
          assignment_valid_attributes.merge(
            group_category:,
            grade_group_students_individually: false
          )
        )

        expect(Canvas::ICU).to receive(:collate_by).and_call_original

        representatives = assignment.representatives(user: @teacher)

        expect(representatives[0].name).to eql(student_three.name)
        expect(representatives[1].name).to eql(group_two.name)
        expect(representatives[2].name).to eql(group_one.name)
        expect(representatives[3].name).to eql(@initial_student.name)
      end
    end

    context "differentiated assignments and deactivated students" do
      before do
        @student_enrollment = @enrollment
        @assignment = @course.assignments.create!(assignment_valid_attributes.merge(only_visible_to_overrides: true))
        create_adhoc_override_for_assignment(@assignment, @student_enrollment.user)
        @student_enrollment.deactivate
      end

      it "excludes deactivated students by default" do
        representatives = @assignment.representatives(user: @teacher)
        expect(representatives).not_to include @initial_student
      end

      it "includes deactivated students if passed ignore_student_visibility" do
        representatives = @assignment.representatives(user: @teacher, ignore_student_visibility: true)
        expect(representatives).to include @initial_student
      end

      it "excludes deactivated students if the includes param does not have :inactive" do
        representatives = @assignment.representatives(user: @teacher, includes: [:completed], ignore_student_visibility: true)
        expect(representatives).not_to include @initial_student
      end
    end

    context "filter SpeedGrader by student group" do
      include GroupsCommon

      before do
        @course.account.settings[:allow_assign_to_differentiation_tags] = { value: true }
        @course.account.save!
        @course.root_account.enable_feature!(:filter_speed_grader_by_student_group)
        @course.update!(filter_speed_grader_by_student_group: true)
        @course.account.reload

        @collab_student = student_in_course(active_all: true, name: "Collab Student").user
        @non_collab_student = student_in_course(active_all: true, name: "Non Collab Student").user

        collab_group_category = @course.group_categories.create!(name: "Collab Group Set")
        @collab_group = @course.groups.create!(name: "Collab Group", group_category: collab_group_category)

        non_collab_group_category = @course.group_categories.create!(name: "Non Collab Group Set", non_collaborative: true)
        @non_collab_group = @course.groups.create!(name: "Non Collab Group", group_category: non_collab_group_category, non_collaborative: true)

        @non_collab_group.add_user(@non_collab_student)
        @collab_group.add_user(@collab_student)

        @assignment = @course.assignments.create!(
          title: "filtering assignment",
          submission_types: "online_text_entry",
          grading_type: "points",
          points_possible: 10
        )
      end

      it "returns collaborative groups_members when asked for" do
        @teacher.preferences[:gradebook_settings] = {
          @course.global_id => {
            "filter_rows_by" => {
              "student_group_id" => @collab_group.id,
            }
          }
        }

        # when representatives is requested by speedgrader, it passes ignore_student_visibility: true
        representatives = @assignment.representatives(user: @teacher, group_id: @collab_group.id, ignore_student_visibility: true)
        expect(representatives).to contain_exactly(@collab_student)
      end

      it "returns non-collaborative groups_members when asked for" do
        @teacher.preferences[:gradebook_settings] = {
          @course.global_id => {
            "filter_rows_by" => {
              "student_group_id" => @non_collab_group.id,
            }
          }
        }

        # when representatives is requested by speedgrader, it passes ignore_student_visibility: true
        representatives = @assignment.representatives(user: @teacher, group_id: @non_collab_group.id, ignore_student_visibility: true)
        expect(representatives).to contain_exactly(@non_collab_student)
      end
    end
  end

  context "group assignments with all students assigned to a group and grade_group_students_individually set to true" do
    include GroupsCommon

    it "sorts by sortable_name" do
      student_one = student_in_course(
        active_all: true, name: "Frodo Bravo", sortable_name: "Bravo, Frodo"
      ).user
      student_two = student_in_course(
        active_all: true, name: "Alfred Charlie", sortable_name: "Charlie, Alfred"
      ).user
      student_three = student_in_course(
        active_all: true, name: "Beauregard Alpha", sortable_name: "Alpha, Beauregard"
      ).user

      group_category = @course.group_categories.create!(name: "Test Group Set")
      group_one = @course.groups.create!(name: "Group B", group_category:)
      group_two = @course.groups.create!(name: "Group A", group_category:)
      group_three = @course.groups.create!(name: "Group C", group_category:)

      add_user_to_group(student_one, group_one, is_leader: true)
      add_user_to_group(student_two, group_two, is_leader: true)
      add_user_to_group(student_three, group_three, is_leader: true)
      add_user_to_group(@initial_student, group_three, is_leader: true)

      assignment = @course.assignments.create!(
        assignment_valid_attributes.merge(
          group_category:,
          grade_group_students_individually: true
        )
      )

      expect(User).to receive(:best_unicode_collation_key).with("sortable_name").and_call_original

      representatives = assignment.representatives(user: @teacher)

      expect(representatives[0].name).to eql(student_three.name)
      expect(representatives[1].name).to eql(student_one.name)
      expect(representatives[2].name).to eql(student_two.name)
      expect(representatives[3].name).to eql(@initial_student.name)
    end
  end

  describe "#has_student_submissions?" do
    before :once do
      setup_assignment_with_students
    end

    it "does not allow itself to be unpublished if it has student submissions" do
      @assignment.submit_homework @stu1, submission_type: "online_text_entry"
      expect(@assignment).not_to be_can_unpublish

      @assignment.unpublish
      expect(@assignment).not_to be_valid
      expect(@assignment.errors["workflow_state"]).to include("Can't unpublish if there are student submissions")
    end

    it "does allow itself to be unpublished if it has nil submissions" do
      @assignment.submit_homework @stu1, submission_type: nil
      expect(@assignment).to be_can_unpublish
      @assignment.unpublish
      expect(@assignment.workflow_state).to eq "unpublished"
    end
  end

  describe "#grade_to_score" do
    before(:once) { setup_assignment_without_submission }

    let(:set_type_and_save) do
      lambda do |type|
        @assignment.grading_type = type
        @assignment.save
      end
    end

    # The test cases for grading_type of points, percent,
    # letter_grade, and gpa_scale are covered by the tests of
    # interpret_grade as that is doing the work.  The cases tested
    # here are all contained solely within grade_to_score

    it "returns nil for a nil grade" do
      expect(@assignment.grade_to_score(nil)).to be_nil
    end

    it "returns nil for a not_graded assignment" do
      set_type_and_save.call("not_graded")
      expect(@assignment.grade_to_score("3")).to be_nil
    end

    it "returns an exception for an unknown grading type" do
      set_type_and_save.call("totally_fake_grading")
      expect { @assignment.grade_to_score("3") }.to raise_error("oops, we need to interpret a new grading_type. get coding.")
    end

    context "with a pass/fail assignment" do
      before(:once) do
        @assignment.grading_type = "pass_fail"
        @assignment.points_possible = 6.0
        @assignment.save
      end

      let(:points_possible) { @assignment.points_possible }

      it "returns points possible for maximum points" do
        expect(@assignment.grade_to_score(points_possible.to_s)).to eql(points_possible)
      end

      it "returns nil for partial points" do
        expect(@assignment.grade_to_score("3")).to be_nil
      end

      it "returns 0.0 for 0 points" do
        expect(@assignment.grade_to_score("0")).to be(0.0)
      end

      it "returns nil for an empty string" do
        expect(@assignment.grade_to_score("")).to be_nil
      end
    end
  end

  describe "#save_grade_to_submission" do
    before(:once) do
      setup_assignment_with_students
    end

    it "sets workflow_state to unsubmitted when score is nil and there's no attempt" do
      @assignment.grade_student(@student, grade: 10, grader: @teacher)
      @submission = @assignment.grade_student(@student, grade: nil, grader: @teacher).first
      expect(@submission.workflow_state).to eq("unsubmitted")
    end

    it "does not set workflow_state to unsubmitted when score is nil but there is an attempt" do
      @assignment.submit_homework(@student, body: "attempt for #{@student.name}")
      @assignment.grade_student(@student, grade: 10, grader: @teacher)
      @submission = @assignment.grade_student(@student, grade: nil, grader: @teacher).first

      expect(@submission.workflow_state).not_to eq("unsubmitted")
    end
  end

  describe "#grade_student" do
    let_once(:now) { Time.zone.now }
    let_once(:student) { User.create!.tap { |u| course.enroll_student(u, enrollment_state: "active") } }
    let_once(:teacher) { User.create!.tap { |u| course.enroll_teacher(u, enrollment_state: "active") } }
    let_once(:assignment) { course.assignments.create! }
    let_once(:course) do
      course = Account.default.courses.create!
      course.offer!
      course
    end

    describe "grade_posting_in_progress" do
      let(:submission) { instance_double(Submission) }

      before do
        allow(assignment).to receive(:find_or_create_submissions)
          .with([student], Submission.preload(:grading_period, :stream_item))
          .and_yield(submission)
      end

      it "sets grade_posting_in_progress to false when absent" do
        expect(assignment).to receive(:save_grade_to_submission)
          .with(submission, student, nil, { grade: 10, grader: teacher })
        assignment.grade_student(student, grade: 10, grader: teacher)
      end

      it "sets grade_posting_in_progress to true when present" do
        expect(assignment).to receive(:save_grade_to_submission)
          .with(submission, student, nil, { grade: 10, grader: teacher, grade_posting_in_progress: true })
        assignment.grade_student(student, grade: 10, grader: teacher, grade_posting_in_progress: true)
      end

      it "sets grade_posting_in_progress to false when present" do
        expect(assignment).to receive(:save_grade_to_submission)
          .with(submission, student, nil, { grade: 10, grader: teacher, grade_posting_in_progress: false })
        assignment.grade_student(student, grade: 10, grader: teacher, grade_posting_in_progress: false)
      end
    end

    it "raises a GradeError when grader does not have permission" do
      expect do
        assignment.grade_student(student, grade: 42, grader: student)
      end.to raise_error(Assignment::GradeError)
    end

    context "with a submission that has an existing grade" do
      around(:once) do |block|
        Timecop.freeze(now) do
          block.call
        end
      end

      before(:once) do
        assignment.update!(points_possible: 100, due_at: 36.hours.ago(now), submission_types: %w[online_text_entry])
        late_policy_factory(course:, deduct: 15.0, every: :day, missing: 80.0)
        assignment.submit_homework(student, submission_type: :online_text_entry, body: :foo)
      end

      it "applies the late penalty to a full credit grade" do
        submission, * = assignment.grade_student(student, grade: "100", grader: teacher)
        expect(submission.grade).to eql("70")
      end

      it "applies the late penalty to a grade less than full credit" do
        submission, * = assignment.grade_student(student, grade: "70", grader: teacher)
        expect(submission.grade).to eql("40")
      end
    end

    context "with a submission" do
      subject_once { submissions }
      let_once(:submissions) { assignment.grade_student(student, grade: "10", grader: teacher) }

      it { is_expected.to be_an Array }

      it "now has a submission" do
        assignment.reload
        expect(assignment.submissions.count).to be 1
      end

      describe "the submission after grading" do
        subject_once(:submission) { submissions.first }

        describe "#state" do
          it { expect(submission.state).to be :graded }
        end

        describe "#score" do
          it { expect(submission.score).to eq 10.0 }
        end

        describe "#user_id" do
          it { expect(submission.user_id).to eq student.id }
        end

        it "has a version length of one" do
          expect(submission.versions.length).to eq 1
        end

        it "new version is created when current grade is empty and there are previously graded versions" do
          assignment.grade_student(student, grade: "", grader: teacher)
          updated_submission = assignment.grade_student(student, grade: "6", grader: teacher)
          expect(updated_submission[0].versions.length).to eq 3
        end
      end
    end

    context "with no student" do
      it "raises an error" do
        expect { assignment.grade_student(nil) }.to raise_error(Assignment::GradeError, "Student is required")
      end
    end

    context "with a student that does not belong" do
      it "raises an error" do
        expect { assignment.grade_student(User.new) }.to raise_error(Assignment::GradeError, "Student must be enrolled in the course as a student to be graded")
      end
    end

    context "with an invalid initial grade" do
      before :once do
        @result = assignment.grade_student(student, grade: "{", grader: teacher)
        assignment.reload
      end

      it "does not change the workflow_state to graded" do
        expect(@result.first.grade).to be_nil
        expect(@result.first.workflow_state).not_to eq "graded"
      end
    end

    context "with an excused assignment" do
      before :once do
        @result = assignment.grade_student(student, grader: teacher, excuse: true)
        assignment.reload
      end

      it "excuses the assignment and marks it as graded" do
        expect(@result.first.grade).to be_nil
        expect(@result.first.workflow_state).to eql "graded"
        expect(@result.first.excused?).to be true
      end
    end

    context "with graded_anonymously provenance" do
      it "records the supplied grading provenance" do
        assignment.grade_student(student, graded_anonymously: true, grade: "10", grader: teacher)
        assignment.reload
        expect(assignment.submissions.first.graded_anonymously).to be_truthy
      end

      it "preserves provenance when no grading mode is supplied" do
        assignment.grade_student(student, graded_anonymously: true, grade: "10", grader: teacher)
        assignment.reload
        assignment.grade_student(student, grade: "10", grader: teacher)
        assignment.reload
        # should still true because grade didn't actually change
        expect(assignment.submissions.first.graded_anonymously).to be_truthy
      end
    end

    describe "submission posting" do
      context "when the submission is unposted" do
        it "posts the submission if a grade is assigned" do
          submission, * = assignment.grade_student(student, grader: teacher, score: 50)
          expect(submission).to be_posted
        end

        it "posts the submission if an excusal is granted" do
          submission, * = assignment.grade_student(student, grader: teacher, excused: true)
          expect(submission).to be_posted
        end

        it "does not post the submission for a manually-posted assignment" do
          assignment.post_policy.update!(post_manually: true)
          submission, * = assignment.grade_student(student, grader: teacher, score: 50)
          expect(submission).not_to be_posted
        end
      end

      it "does not update the posted_at date for a previously-posted submission" do
        submission = assignment.submissions.find_by!(user: student)
        submission.update!(posted_at: 1.day.ago)

        expect do
          assignment.grade_student(student, grader: teacher, score: 50)
        end.not_to change {
          submission.reload.posted_at
        }
      end
    end

    describe "grade change audit records" do
      context "when assignment posts manually" do
        before do
          assignment.ensure_post_policy(post_manually: true)
        end

        it "inserts a record" do
          expect(Auditors::GradeChange).to receive(:record).once
          assignment.grade_student(student, grade: 10, grader: teacher)
        end
      end

      context "when assignment posts automatically" do
        before do
          assignment.ensure_post_policy(post_manually: false)
        end

        it "inserts a record" do
          expect(Auditors::GradeChange).to receive(:record)
          assignment.grade_student(student, grade: 10, grader: teacher)
        end
      end
    end
  end

  describe "#all_context_module_tags" do
    let(:assignment) { Assignment.new }
    let(:content_tag) { ContentTag.new }

    it "returns the context module tags for a 'normal' assignment " \
       "(non-quiz)" do
      assignment.submission_types = "online_text_entry"
      assignment.context_module_tags << content_tag
      expect(assignment.all_context_module_tags).to eq [content_tag]
    end

    it "returns the context_module_tags on the quiz if the assignment is " \
       "associated with a quiz" do
      quiz = assignment.build_quiz
      quiz.context_module_tags << content_tag
      assignment.submission_types = "online_quiz"
      expect(assignment.all_context_module_tags).to eq([content_tag])
    end

  end

  it "updates a submission's graded_at when grading it" do
    setup_assignment_with_homework
    @assignment.grade_student(@user, grade: 1, grader: @teacher)
    @submission = @assignment.submissions.first
    original_graded_at = @submission.graded_at
    new_time = 1.hour.from_now
    allow(Time).to receive(:now).and_return(new_time)
    @assignment.grade_student(@user, grade: 2, grader: @teacher)
    @submission.reload
    expect(@submission.graded_at).not_to eql original_graded_at
  end

  describe "#update_submission" do
    before :once do
      setup_assignment_with_homework
      @assignment.unmute!
    end

    let(:assignment) { assignment_model(course: @course) }

    it "hides grading comments if assignment is muted and commenter is teacher" do
      @assignment.mute!
      @assignment.update_submission(@user, comment: "hi", author: @teacher)
      submission = @assignment.submissions.first
      comment = submission.submission_comments.first
      expect(comment).to be_hidden
    end

    it "hides grading comments if commenter is teacher and assignment is muted after commenting" do
      @assignment.update_submission(@user, comment: "hi", author: @teacher)
      @assignment.mute!
      submission = @assignment.submissions.first
      comment = submission.submission_comments.first
      expect(comment).to be_hidden
    end

    it "does not hide grading comments if assignment is not muted even if commenter is teacher" do
      @assignment.update_submission(@user, comment: "hi", author: @teacher)
      submission = @assignment.submissions.first
      comment = submission.submission_comments.first
      expect(comment).not_to be_hidden
    end

    it "does not hide grading comments if assignment is muted and commenter is student" do
      @assignment.mute!
      @assignment.update_submission(@user, comment: "hi", author: @student1)
      submission = @assignment.submissions.first
      comment = submission.submission_comments.first
      expect(comment).not_to be_hidden
    end

    it "does not hide grading comments if commenter is student and assignment is muted after commenting" do
      @assignment.update_submission(@user, comment: "hi", author: @student1)
      @assignment.mute!
      submission = @assignment.submissions.first
      comment = submission.submission_comments.first
      expect(comment).not_to be_hidden
    end

    it "does not hide grading comments if assignment is muted and no commenter is provided" do
      @assignment.mute!
      @assignment.update_submission(@user, comment: "hi")
      submission = @assignment.submissions.first
      comment = submission.submission_comments.first
      expect(comment).not_to be_hidden
    end

    it "hides grading comments if hidden is true" do
      @assignment.update_submission(@user, comment: "hi", hidden: true)
      submission = @assignment.submissions.first
      comment = submission.submission_comments.first
      expect(comment).to be_hidden
    end

    it "does not hide grading comments even if muted and posted by teacher if hidden is nil" do
      @assignment.mute!
      @assignment.update_submission(@user, comment: "hi", author: @teacher, hidden: nil)
      submission = @assignment.submissions.first
      comment = submission.submission_comments.first
      expect(comment).not_to be_hidden
    end

    it "raises an error if original_student is nil" do
      expect do
        assignment.update_submission(nil)
      end.to raise_error "Student Required"
    end

    context "when the student is not in a group" do
      let!(:associate_student_and_submission) do
        assignment.submissions.find_by user: @student
      end
      let(:update_submission_response) { assignment.update_submission(@student) }

      it "returns an Array" do
        expect(update_submission_response.class).to eq Array
      end

      it "returns a collection of submissions" do
        assignment.update_submission(@student).first
        expect(update_submission_response.first.class).to eq Submission
      end
    end

    context "when the student is in a group" do
      let!(:create_a_group_with_a_submitted_assignment) do
        setup_assignment_with_group
        @assignment.submit_homework(
          @u1,
          submission_type: "online_text_entry",
          body: "Some text for you"
        )
      end

      context "when a comment is submitted" do
        let(:update_assignment_with_comment) do
          @assignment.update_submission(
            @u2,
            comment: "WAT?",
            group_comment: true,
            user_id: @course.teachers.first.id
          )
        end

        it "returns an Array" do
          expect(update_assignment_with_comment).to be_an_instance_of Array
        end

        it "creates a comment for each student in the group" do
          expect do
            update_assignment_with_comment
          end.to change { SubmissionComment.count }.by(@u1.groups.first.users.count)
        end

        it "creates comments with the same group_comment_id" do
          update_assignment_with_comment
          comments = SubmissionComment.last(@u1.groups.first.users.count)
          expect(comments.first.group_comment_id).to eq comments.last.group_comment_id
        end
      end

      context "when a comment is not submitted" do
        it "returns an Array" do
          expect(@assignment.update_submission(@u2).class).to eq Array
        end
      end
    end
  end

  describe "#infer_grading_type" do
    before do
      setup_assignment_without_submission
    end

    it "infers points if none is set" do
      @assignment.grading_type = nil
      @assignment.infer_grading_type
      expect(@assignment.grading_type).to eq "points"
    end

    it "maintains existing type for vanilla assignments" do
      @assignment.grading_type = "letter_grade"
      @assignment.infer_grading_type
      expect(@assignment.grading_type).to eq "letter_grade"
    end

  end

  context "needs_grading_count" do
    specs_require_cache(:redis_cache_store)

    before :once do
      setup_assignment_with_homework
    end

    it "delegates to NeedsGradingCountQuery" do
      query = instance_double(Assignments::NeedsGradingCountQuery)
      expect(query).to receive(:manual_count).and_return({ @assignment.global_id => 1 })
      expect(Assignments::NeedsGradingCountQuery).to receive(:new).with([@assignment]).and_return(query)
      @assignment.needs_grading_count
    end

    it "updates when section (and its enrollments) are moved" do
      @assignment.update_attribute(:updated_at, 1.minute.ago)
      expect(@assignment.needs_grading_count).to be(1)
      expect(Assignments::NeedsGradingCountQuery.new([@assignment], nil).manual_count[@assignment.global_id]).to be(1)
      course2 = @course.account.courses.create!
      e = @course.enrollments.where(user_id: @user.id).first.course_section
      e.move_to_course(course2)
      @assignment.reload
      expect(Assignments::NeedsGradingCountQuery.new([@assignment], nil).manual_count[@assignment.global_id]).to be(0)
      expect(@assignment.needs_grading_count).to be(0)
    end

    it "updated_at should be set when needs_grading_count changes due to a submission" do
      @assignment.update_attribute(:muted, false) # otherwise this gets saved by another callback because it thinks all the submissions are posted
      expect(@assignment.needs_grading_count).to be(1)
      old_timestamp = Time.now.utc - 1.minute
      Assignment.where(id: @assignment).update_all(updated_at: old_timestamp)
      old_cache_key = @assignment.cache_key(:needs_grading)

      @assignment.grade_student(@user, grade: "0", grader: @teacher)
      Timecop.freeze(1.minute.from_now) do
        @assignment.reload
        expect(@assignment.needs_grading_count).to be(0)
        expect(@assignment.updated_at).to eq old_timestamp
        expect(@assignment.cache_key(:needs_grading)).to be > old_cache_key
      end
    end

    it "needs_grading cache_key should be reset when needs_grading_count changes due to an enrollment change" do
      expect(@assignment.needs_grading_count).to be(1)
      old_timestamp = Time.now.utc - 1.minute
      Assignment.where(id: @assignment).update_all(updated_at: old_timestamp)
      old_cache_key = @assignment.cache_key(:needs_grading)

      @course.enrollments.where(user_id: @user).first.destroy
      Timecop.freeze(1.minute.from_now) do
        @assignment.reload
        expect(@assignment.needs_grading_count).to be(0)
        expect(@assignment.updated_at).to eq old_timestamp
        expect(@assignment.cache_key(:needs_grading)).to be > old_cache_key
      end
    end
  end

  context "differentiated_assignment visibility" do
    describe "students_with_visibility" do
      before :once do
        setup_differentiated_assignments
      end

      context "differentiated_assignment" do
        it "returns assignments only when a student has overrides" do
          expect(@assignment.students_with_visibility.include?(@student1)).to be_truthy
          expect(@assignment.students_with_visibility.include?(@student2)).to be_falsey
        end

        it "does not return students outside the class" do
          expect(@assignment.students_with_visibility.include?(@student3)).to be_falsey
        end

        it "does not return students that were graded then deactivated in the assigned section, and are active in another section" do
          @course.enroll_student(
            @student1,
            section: @section2,
            allow_multiple_enrollments: true,
            enrollment_state: "active"
          )
          @assignment.grade_student(@student1, score: 10, grader: @teacher)
          @course.enrollments.find_by(user: @student1, course_section: @section1).deactivate
          expect(@assignment.students_with_visibility).not_to include @student1
        end

        it "does not return students that submitted then were deactivated in the assigned section, and are active in another section" do
          @course.enroll_student(
            @student1,
            section: @section2,
            allow_multiple_enrollments: true,
            enrollment_state: "active"
          )
          @assignment.submit_homework(@student1, submission_type: "online_url", url: "http://example.com")
          @course.enrollments.find_by(user: @student1, course_section: @section1).deactivate
          expect(@assignment.students_with_visibility).not_to include @student1
        end
      end

      context "permissions" do
        before :once do
          @assignment.submission_types = "online_text_entry"
          @assignment.save!
        end

        it "does not allow students without visibility to submit" do
          expect(@assignment.check_policy(@student1)).to include :submit
          expect(@assignment.check_policy(@student2)).not_to include :submit
        end
      end
    end
  end

  context "grading" do
    before :once do
      setup_assignment_without_submission
    end

    context "pass fail assignments" do
      before :once do
        @assignment.grading_type = "pass_fail"
        @assignment.points_possible = 0.0
        @assignment.save
      end

      let(:submission) { @assignment.submissions.first }

      it "preserves pass with zero points possible" do
        @assignment.grade_student(@user, grade: "pass", grader: @teacher)
        expect(submission.grade).to eql("complete")
      end

      it "preserves fail with zero points possible" do
        @assignment.grade_student(@user, grade: "fail", grader: @teacher)
        expect(submission.grade).to eql("incomplete")
      end

      it "properly computes pass/fail for nil" do
        @assignment.points_possible = 10
        grade = @assignment.score_to_grade(nil)
        expect(grade).to eql("incomplete")
      end
    end

    it "preserves letter grades with zero points possible" do
      @assignment.grading_type = "letter_grade"
      @assignment.points_possible = 0.0
      @assignment.save!

      s = @assignment.grade_student(@user, grade: "C", grader: @teacher)
      expect(s).to be_is_a(Array)
      @assignment.reload
      expect(@assignment.submissions.size).to be(1)
      @submission = @assignment.submissions.first
      expect(@submission.state).to be(:graded)
      expect(@submission.score).to be(0.0)
      expect(@submission.grade).to eql("C")
      expect(@submission.user_id).to eql(@user.id)
    end

    it "normalizes letter grade casing with zero points possible" do
      @assignment.grading_type = "letter_grade"
      @assignment.points_possible = 0.0
      @assignment.save!

      grade = @assignment.score_to_grade(0, "b+")
      expect(grade).to eql("B+")
    end

    it "preserves invalid letter grades with zero points possible when not in scheme" do
      @assignment.grading_type = "letter_grade"
      @assignment.points_possible = 0.0
      @assignment.save!

      grade = @assignment.score_to_grade(0, "Z")
      expect(grade).to eql("Z")
    end

    it "properly calculates letter grades" do
      @assignment.grading_type = "letter_grade"
      @assignment.points_possible = 10
      grade = @assignment.score_to_grade(8.7)
      expect(grade).to eql("B+")
    end

    it "properly allows decimal points in grading" do
      @assignment.grading_type = "letter_grade"
      @assignment.points_possible = 10
      grade = @assignment.score_to_grade(8.6999)
      expect(grade).to eql("B")
    end

    it "matches grade to score conversion with decimal part in points possible" do
      @assignment.grading_type = "letter_grade"
      @assignment.points_possible = 8.7
      gs = @assignment.context.grading_standards.build({ title: "Custom GS" })
      gs.data = { "A" => 0.91,
                  "A-" => 0.90,
                  "B+" => 0.87,
                  "B" => 0.84,
                  "B-" => 0.80,
                  "C+" => 0.77,
                  "C" => 0.74,
                  "C-" => 0.70,
                  "D+" => 0.67,
                  "D" => 0.64,
                  "D-" => 0.61,
                  "F" => 0.0 }
      gs.assignments << @assignment
      gs.save!
      @assignment.save!
      score = @assignment.grade_to_score("A-")
      expect(@assignment.score_to_grade(score)).to eql("A-")
    end

    it "does not return more than 3 decimal digits" do
      @assignment.grading_type = "letter_grade"
      @assignment.points_possible = 8.7
      gs = @assignment.context.grading_standards.build({ title: "Custom GS" })
      gs.data = { "A" => 0.91,
                  "A-" => 0.90,
                  "B+" => 0.87,
                  "B" => 0.84,
                  "B-" => 0.80,
                  "C+" => 0.77,
                  "C" => 0.74,
                  "C-" => 0.70,
                  "D+" => 0.67,
                  "D" => 0.64,
                  "D-" => 0.61,
                  "F" => 0.0 }
      gs.assignments << @assignment
      gs.save!
      @assignment.save!
      score = @assignment.grade_to_score("A-")
      decimal_part = score.to_s.split(".")[1]
      expect(decimal_part.length).to be <= 3
    end

    it "preserves letter grades grades with nil points possible" do
      @assignment.grading_type = "letter_grade"
      @assignment.points_possible = nil
      @assignment.save!

      s = @assignment.grade_student(@user, grade: "C", grader: @teacher)
      expect(s).to be_is_a(Array)
      @assignment.reload
      expect(@assignment.submissions.size).to be(1)
      @submission = @assignment.submissions.first
      expect(@submission.state).to be(:graded)
      expect(@submission.score).to be(0.0)
      expect(@submission.grade).to eql("C")
      expect(@submission.user_id).to eql(@user.id)
    end

    it "preserves gpa scale grades with nil points possible" do
      @assignment.grading_type = "gpa_scale"
      @assignment.points_possible = nil
      @assignment.context.grading_standards.build({ title: "GPA" })
      gs = @assignment.context.grading_standards.last
      gs.data = { "4.0" => 0.94,
                  "3.7" => 0.90,
                  "3.3" => 0.87,
                  "3.0" => 0.84,
                  "2.7" => 0.80,
                  "2.3" => 0.77,
                  "2.0" => 0.74,
                  "1.7" => 0.70,
                  "1.3" => 0.67,
                  "1.0" => 0.64,
                  "0" => 0.01,
                  "M" => 0.0 }
      gs.assignments << @assignment
      gs.save!
      @assignment.save!

      s = @assignment.grade_student(@user, grade: "3.0", grader: @teacher)
      expect(s).to be_is_a(Array)
      @assignment.reload
      expect(@assignment.submissions.size).to be(1)
      @submission = @assignment.submissions.first
      expect(@submission.state).to be(:graded)
      expect(@submission.score).to be(0.0)
      expect(@submission.grade).to eql("3.0")
      expect(@submission.user_id).to eql(@user.id)
    end

    context "when force_letter_grade is true" do
      it "returns letter grading standard grade for points" do
        @assignment.grading_type = "points"
        @assignment.points_possible = 10
        @assignment.save!
        submission = @assignment.grade_student(@user, grade: "9", grader: @teacher).first
        expect(@assignment.score_to_grade(submission.score, submission.grade, force_letter_grade: true)).to eq "A-"
      end

      it "returns 'complete' for 0/0" do
        @assignment.grading_type = "points"
        @assignment.points_possible = 0
        @assignment.save!
        submission = @assignment.grade_student(@user, grade: "0", grader: @teacher).first
        expect(@assignment.score_to_grade(submission.score, submission.grade, force_letter_grade: true)).to eq "complete"
      end

      it "returns given grade for -1/0" do
        @assignment.grading_type = "points"
        @assignment.points_possible = 0
        @assignment.save!
        submission = @assignment.grade_student(@user, grade: -1, grader: @teacher).first
        expect(@assignment.score_to_grade(submission.score, submission.grade, force_letter_grade: true)).to eq "-1"
      end

      it "returns highest grading scheme grade when 1/0" do
        @assignment.grading_type = "points"
        @assignment.points_possible = 0
        @assignment.save!
        submission = @assignment.grade_student(@user, grade: 1, grader: @teacher).first
        expect(@assignment.score_to_grade(submission.score, submission.grade, force_letter_grade: true)).to eq "A"
      end
    end

    describe "#grading_standard_or_default" do
      before do
        @gs1 = @course.grading_standards.create! standard_data: {
          a: { name: "OK", value: 100 },
          b: { name: "Bad", value: 0 },
        }
        @gs2 = @course.grading_standards.create! standard_data: {
          a: { name: "🚀", value: 100 },
          b: { name: "🚽", value: 0 },
        }

        @gs3 = @course.grading_standards.create! standard_data: {
          a: { name: "Happy", value: 100 },
          b: { name: "Sad", value: 0 },
        }
      end

      it "returns the assignment-specific grading standard if there is one, first and foremost" do
        @assignment.update_attribute :grading_standard, @gs1
        @course.update_attribute :grading_standard, @gs3
        expect(@assignment.grading_standard_or_default).to eql @gs1
      end

      it "uses the course specified standard if there is one" do
        @course.update_attribute :grading_standard, @gs3
        expect(@assignment.grading_standard_or_default).to eql @gs3
      end

      it "uses the course default if there is one" do
        @course.update_attribute :grading_standard, @gs2
        expect(@assignment.grading_standard_or_default).to eql @gs2
      end

      it "uses the canvas default" do
        expect(@assignment.grading_standard_or_default.title).to eql "Default Grading Scheme"
      end
    end

    it "converts using numbers sensitive to floating point errors" do
      @assignment.grading_type = "letter_grade"
      @assignment.points_possible = 100
      gs = @assignment.context.grading_standards.build({ title: "Numerical" })
      gs.data = { "A" => 0.29, "F" => 0.00 }
      gs.assignments << @assignment
      gs.save!
      @assignment.save!

      # 0.29 * 100 = 28.999999999999996 in ruby, which matches F instead of A
      expect(@assignment.score_to_grade(29)).to eq("A")
    end

    it "preserves gpa scale grades with zero points possible" do
      @assignment.grading_type = "gpa_scale"
      @assignment.points_possible = 0.0
      @assignment.context.grading_standards.build({ title: "GPA" })
      gs = @assignment.context.grading_standards.last
      gs.data = { "4.0" => 0.94,
                  "3.7" => 0.90,
                  "3.3" => 0.87,
                  "3.0" => 0.84,
                  "2.7" => 0.80,
                  "2.3" => 0.77,
                  "2.0" => 0.74,
                  "1.7" => 0.70,
                  "1.3" => 0.67,
                  "1.0" => 0.64,
                  "0" => 0.01,
                  "M" => 0.0 }
      gs.assignments << @assignment
      gs.save!
      @assignment.save!

      s = @assignment.grade_student(@user, grade: "3.0", grader: @teacher)
      expect(s).to be_is_a(Array)
      @assignment.reload
      expect(@assignment.submissions.size).to be(1)
      @submission = @assignment.submissions.first
      expect(@submission.state).to be(:graded)
      expect(@submission.score).to be(0.0)
      expect(@submission.grade).to eql("3.0")
      expect(@submission.user_id).to eql(@user.id)
    end

    it "handles percent grades with nil points possible" do
      @assignment.grading_type = "percent"
      @assignment.points_possible = nil
      grade = @assignment.score_to_grade(5.0)
      expect(grade).to eql("5%")
    end

    it "rounds down percent grades to 2 decimal places" do
      @assignment.grading_type = "percent"
      @assignment.points_possible = 100
      grade = @assignment.score_to_grade(57.8934)
      expect(grade).to eql("57.89%")
    end

    it "rounds up percent grades to 2 decimal places" do
      @assignment.grading_type = "percent"
      @assignment.points_possible = 100
      grade = @assignment.score_to_grade(57.895)
      expect(grade).to eql("57.9%")
    end

    it "gives a grade to extra credit assignments" do
      @assignment.grading_type = "points"
      @assignment.points_possible = 0.0
      @assignment.save
      s = @assignment.grade_student(@user, grade: "1", grader: @teacher)
      expect(s).to be_is_a(Array)
      @assignment.reload
      expect(@assignment.submissions.size).to be(1)
      @submission = @assignment.submissions.first
      expect(@submission.state).to be(:graded)
      expect(@submission).to eql(s[0])
      expect(@submission.score).to be(1.0)
      expect(@submission.grade).to eql("1")
      expect(@submission.user_id).to eql(@user.id)

      @submission.score = 2.0
      @submission.save
      @submission.reload
      expect(@submission.grade).to eql("2")
    end

    it "is able to grade an already-existing submission" do
      s = @a.submit_homework(@user)
      s2 = @a.grade_student(@user, grade: "10", grader: @teacher)
      s.reload
      expect(s).to eql(s2[0])
      # there should only be one version, even though the grade changed
      expect(s.versions.length).to be(1)
      expect(s2[0].state).to be(:graded)
    end

    context "group assignments" do
      before :once do
        @student1, @student2 = n_students_in_course(2, course: @course)
        @gc = @course.group_categories.create! name: "a name"
        group = @gc.groups.create! name: "zxcv", context: @course
        [@student1, @student2].each do |u|
          group.group_memberships.create! user: u, workflow_state: "accepted"
        end
        @assignment.update_attribute :group_category, @gc
      end

      context "when excusing an assignment" do
        it "marks the assignment as excused" do
          submission, = @assignment.grade_student(@student, grader: @teacher, excuse: true)
          expect(submission).to be_excused
        end

        it "doesn't mark everyone in the group excused" do
          sub1, sub2 = @assignment.grade_student(@student1, grader: @teacher, excuse: true)

          expect(sub1.user).to eq @student1
          expect(sub1).to be_excused
          expect(sub2).to be_nil
        end

        context "when trying to grade and excuse simultaneously" do
          it "raises an error" do
            expect do
              @assignment.grade_student(
                @student1,
                grade: 0,
                excuse: true
              )
            end.to raise_error("Cannot simultaneously grade and excuse an assignment")
          end
        end
      end

      context "when not excusing an assignment" do
        it "grades every member of the group" do
          sub1, sub2 = @assignment.grade_student(
            @student1,
            grade: 38,
            grader: @teacher,
            excuse: false
          )

          expect(sub1.user).to eq @student1
          expect(sub1.grade).to eq "38"
          expect(sub2.user).to eq @student2
          expect(sub2.grade).to eq "38"
        end

        it "doesn't overwrite the grades of group members who have been excused" do
          sub1 = @assignment.grade_student(@student1, grader: @teacher, excuse: true).first
          expect(sub1).to be_excused

          sub2, sub3 = @assignment.grade_student(@student2, grade: 10, grader: @teacher)
          expect(sub1.reload).to be_excused
          expect(sub2.user).to eq @student2
          expect(sub2.grade).to eq "10"
          expect(sub3).to be_nil
        end

        it "grades the target student synchronously and other members asynchronously with async_grade_group: true" do
          assignment = @course.assignments.create!(group_category: @gc)
          graded_submissions = assignment.grade_student(
            @student1,
            score: 42,
            grader: @teacher,
            async_grade_group: true
          )

          expect(graded_submissions.size).to eq 1
          sub1 = graded_submissions.first
          expect(sub1.user).to eq @student1
          expect(sub1.score).to eq 42

          expect { run_jobs }.to change {
            assignment.submissions.find_by(user: @student2).score
          }.from(nil).to(42)
        end
      end
    end
  end

  describe "interpret_grade" do
    before :once do
      setup_assignment_without_submission
    end

    it "returns nil when no grade was entered and assignment uses a grading standard (letter grade)" do
      @assignment.points_possible = 100
      expect(@assignment.interpret_grade("")).to be_nil
    end

    it "allows grading an assignment with nil points_possible" do
      @assignment.points_possible = nil
      expect(@assignment.interpret_grade("100%")).to eq 0
    end

    it "does not round scores" do
      @assignment.points_possible = 15
      expect(@assignment.interpret_grade("88.75%")).to eq 13.3125
    end

    it "does not return more than 3 decimal digits" do
      @assignment.points_possible = 100
      score = @assignment.interpret_grade("55%")
      decimal_part = score.to_s.split(".")[1]
      expect(decimal_part.length).to be <= 3
    end

    context "with numeric grading standard" do
      before(:once) do
        @assignment.update!(grading_type: "letter_grade", points_possible: 10.0)
        grading_standard = @course.grading_standards.build(title: "Number Before Letter")
        grading_standard.data = {
          "1" => 0.9,
          "2" => 0.8,
          "3" => 0.7,
          "4" => 0.6,
          "5" => 0.5,
          "6" => 0
        }
        grading_standard.assignments << @assignment
        grading_standard.save!
      end

      it "does not match a numeric grading standard if points are preferred over grading scheme value" do
        @assignment.points_possible = 100
        expect(@assignment.interpret_grade("1", prefer_points_over_scheme: true)).to eq 1.0
      end

      it "matches a numeric grading standard if grading scheme value is preferred over points" do
        @assignment.points_possible = 100
        expect(@assignment.interpret_grade("1")).to eq 100.0
      end
    end

    context "with alphanumeric grades" do
      before(:once) do
        @assignment.update!(grading_type: "letter_grade", points_possible: 10.0)
        grading_standard = @course.grading_standards.build(title: "Number Before Letter")
        grading_standard.data = {
          "1A" => 0.9,
          "2B" => 0.8,
          "3C" => 0.7,
          "4D" => 0.6,
          "5+" => 0.5,
          "5F" => 0
        }
        grading_standard.assignments << @assignment
        grading_standard.save!
      end

      it "does not treat maximum grade as a number" do
        expect(@assignment.interpret_grade("1A")).to eq 10.0
      end

      it "does not treat lower grade as a number" do
        expect(@assignment.interpret_grade("2B")).to eq 8.9
      end

      it "does not treat number followed by plus symbol as a number" do
        expect(@assignment.interpret_grade("5+")).to eq 5.9
      end

      it "treats unsigned integer score as a number" do
        expect(@assignment.interpret_grade("7")).to eq 7.0
      end

      it "treats negative score with decimals as a number" do
        expect(@assignment.interpret_grade("-.2")).to eq(-0.2)
      end

      it "treats positive score with decimals as a number" do
        expect(@assignment.interpret_grade("+0.35")).to eq 0.35
      end

      it "treats number with percent symbol as a percentage" do
        expect(@assignment.interpret_grade("75.2%")).to eq 7.52
      end
    end

    context "with gpa_scale" do
      before(:once) do
        @assignment.update!(grading_type: "gpa_scale", points_possible: 10.0)
      end

      it "accepts numbers" do
        expect(@assignment.interpret_grade("9.5")).to eq 9.5
      end
    end
  end

  describe "#submit_homework" do
    before(:once) do
      course_with_student(active_all: true)
      @a = @course.assignments.create! title: "blah",
                                       submission_types: "online_text_entry,online_url",
                                       points_possible: 10
    end

    context "when submission_type is student_annotation" do
      before(:once) do
        @annotatable_attachment = attachment_model(context: @course)
        @a.update!(annotatable_attachment: @annotatable_attachment, submission_types: "student_annotation")
      end

      it "raises an error if an attachment id is not present in the options" do
        expect do
          @a.submit_homework(@user, submission_type: "student_annotation")
        end.to raise_error "Invalid Attachment"
      end

      it "raises an error if assignment is not an annotatable attachment" do
        @a.update!(submission_types: "online_text_entry")

        expect do
          @a.submit_homework(@user, annotatable_attachment_id: @annotatable_attachment.id, submission_type: "student_annotation")
        end.to raise_error "Invalid submission type"
      end

      it "raises an error if given attachment id does not match assignment's annotatable attachment id" do
        other_attachment = attachment_model(context: @course)

        expect do
          @a.submit_homework(@user, annotatable_attachment_id: other_attachment.id, submission_type: "student_annotation")
        end.to raise_error "Invalid Attachment"
      end

      it "changes a DocumentAnnotationContext from draft attempt to the current attempt" do
        submission = @a.submissions.find_by(user: @user)
        submission.update!(attempt: 7)
        annotation_context = submission.annotation_context(draft: true)

        expect do
          @a.submit_homework(@user, annotatable_attachment_id: @annotatable_attachment.id, submission_type: "student_annotation")
        end.to change {
          annotation_context.reload.submission_attempt
        }.from(nil).to(8)
      end

      it "does not change unrelated draft DocumentAnnotationContexts" do
        submission = @a.submissions.find_by(user: @user)
        other_attachment = attachment_model(context: @course)
        unrelated_annotation_context = submission.document_annotation_contexts.create!(
          attachment: other_attachment,
          submission_attempt: nil
        )

        expect do
          @a.submit_homework(@user, annotatable_attachment_id: @annotatable_attachment.id, submission_type: "student_annotation")
        end.not_to change {
          unrelated_annotation_context.reload.submission_attempt
        }
      end
    end

    context "group submissions real_submitter_id" do
      it "sets real_submitter_id to the original submitter for all group member submissions" do
        student1 = @user
        student2 = student_in_course(active_all: true).user
        group_category = @course.group_categories.create!(name: "Group Set")
        group = @course.groups.create!(name: "Group 1", group_category:)
        group.add_user(student1)
        group.add_user(student2)

        assignment = @course.assignments.create!(
          assignment_valid_attributes.merge(
            group_category:,
            submission_types: "online_text_entry"
          )
        )

        primary_submission = assignment.submit_homework(student1, submission_type: "online_text_entry", body: "hello")
        groupmate_submission = assignment.submissions.find_by!(user: student2)

        expect(primary_submission.reload.real_submitter_id).to eq(student1.id)
        expect(groupmate_submission.reload.real_submitter_id).to eq(student1.id)
      end
    end

    it "creates a new version for each submission" do
      setup_assignment_without_submission
      @a.submit_homework(@user)
      @a.submit_homework(@user)
      @a.submit_homework(@user)
      @a.reload
      expect(@a.submissions.first.versions.length).to be(3)
    end

    it "doesn't mark as submitted if no submission" do
      s = @a.submit_homework(@user)
      expect(s.workflow_state).to eq "unsubmitted"
    end

    it "clears out stale submission information" do
      @a.submissions.find_by(user: @user).update(
        late_policy_status: "late",
        seconds_late_override: 120
      )
      s = @a.submit_homework(@user,
                             submission_type: "online_url",
                             url: "http://example.com")
      expect(s.submission_type).to eq "online_url"
      expect(s.url).to eq "http://example.com"
      expect(s.late_policy_status).to be_nil
      expect(s.seconds_late_override).to be_nil

      s2 = @a.submit_homework(@user,
                              submission_type: "online_text_entry",
                              body: "blah blah blah blah blah blah blah")
      expect(s2.submission_type).to eq "online_text_entry"
      expect(s2.body).to eq "blah blah blah blah blah blah blah"
      expect(s2.url).to be_nil
      expect(s2.workflow_state).to eq "submitted"

      @a.submissions.find_by(user: @user).update(
        late_policy_status: "late",
        seconds_late_override: 120
      )
      # comments shouldn't clear out submission data
      s3 = @a.submit_homework(@user, comment: "BLAH BLAH")
      expect(s3.body).to eq "blah blah blah blah blah blah blah"
      expect(s3.submission_comments.first.comment).to eq "BLAH BLAH"
      expect(s3.submission_type).to eq "online_text_entry"
      expect(s3.late_policy_status).to eq "late"
      expect(s3.seconds_late_override).to eq 120
    end
  end

  describe "muting" do
    before :once do
      assignment_model(course: @course)
      @student = @course.enroll_student(User.create!, enrollment_state: :active).user
      @teacher = @course.enroll_teacher(User.create!, enrollment_state: :active).user
    end

    it "defaults to muted" do
      expect(@course.assignments.create!).to be_muted
    end

    it "is mutable" do
      expect(@assignment.respond_to?(:mute!)).to be true
      @assignment.mute!
      expect(@assignment.muted?).to be true
    end

    it "is unmutable" do
      expect(@assignment.respond_to?(:unmute!)).to be true
      @assignment.mute!
      @assignment.unmute!
      expect(@assignment.muted?).to be false
    end

    describe "grade change audit records" do
      it "continues to insert grade change records when assignment is muted" do
        expect(Auditors::GradeChange).to receive(:record).once
        @assignment.grade_student(@student, grade: 10, grader: @teacher)
      end

      it "does not insert a grade change event when muting" do
        @assignment.unmute!
        @assignment.grade_student(@student, grade: 10, grader: @teacher)
        expect(Auditors::GradeChange::Stream).not_to receive(:insert)
        @assignment.mute!
      end
    end
  end

  describe "#unmute!" do
    before :once do
      @assignment = assignment_model(course: @course)
      @student = @course.enroll_student(User.create!, enrollment_state: :active).user
      @teacher = @course.enroll_teacher(User.create!, enrollment_state: :active).user
      @assignment.unmute!
    end

    it "returns falsey when assignment is not muted" do
      expect(@assignment.unmute!).to be_falsey
    end

    it "unmutes a muted assignment" do
      @assignment.mute!
      expect(@assignment.unmute!).to be(true)
      expect(@assignment).not_to be_muted
    end

    it "does not insert a grade change audit record when unmuting" do
      @assignment.mute!
      @assignment.grade_student(@student, grade: 10, grader: @teacher)
      expect(Auditors::GradeChange::Stream).not_to receive(:insert)
      @assignment.unmute!
    end
  end

  describe "infer_times" do
    it "sets to all_day" do
      assignment_model(due_at: "Sep 3 2008 12:00am",
                       lock_at: "Sep 3 2008 12:00am",
                       unlock_at: "Sep 3 2008 12:00am",
                       course: @course)
      expect(@assignment.all_day).to be(false)

      @assignment.due_at = Time.zone.parse("Sep 4 2008 12:00am")
      @assignment.lock_at = Time.zone.parse("Sep 4 2008 12:00am")
      @assignment.infer_times
      @assignment.save!
      expect(@assignment.all_day).to be(true)
      expect(@assignment.due_at.strftime("%H:%M")).to eql("23:59")
      expect(@assignment.lock_at.strftime("%H:%M")).to eql("23:59")
      expect(@assignment.unlock_at.strftime("%H:%M")).to eql("00:00")
      expect(@assignment.all_day_date).to eql(Date.parse("Sep 4 2008"))
    end

    it "does not set to all_day without infer_times call" do
      assignment_model(due_at: "Sep 3 2008 12:00am",
                       course: @course)
      expect(@assignment.all_day).to be(false)
      expect(@assignment.due_at.strftime("%H:%M")).to eql("00:00")
      expect(@assignment.all_day_date).to eql(Date.parse("Sep 3 2008"))
    end

    it "adjusts due_at when it has been modified on the object" do
      assignment = @course.assignments.create!(due_at: "Sep 3 2008 12:00am")
      assignment.due_at = "Sep 4 2008 12:00am"
      assignment.infer_times

      expect(assignment.due_at.to_fs(:time)).to eq "23:59"
    end

    it "does not adjust due_at when it has not been modified" do
      assignment = @course.assignments.create!(due_at: "Sep 3 2008 12:00am")
      expect do
        assignment.infer_times
      end.not_to change {
        assignment.due_at
      }
    end

    it "does not adjust due_at when it is not set to midnight" do
      assignment = @course.assignments.create!(due_at: "Sep 3 2008 12:00am")
      assignment.due_at = "Sep 3 2008 10:30pm"
      expect do
        assignment.infer_times
      end.not_to change {
        assignment.due_at
      }
    end

    it "adjusts lock_at when it has been modified on the object" do
      assignment = @course.assignments.create!(
        lock_at: "Sep 3 2008 12:00am"
      )
      assignment.lock_at = "Sep 4 2008 12:00am"
      assignment.infer_times

      expect(assignment.lock_at.to_fs(:time)).to eq "23:59"
    end

    it "does not adjust lock_at when it has not been modified" do
      assignment = @course.assignments.create!(lock_at: "Sep 3 2008 12:00am")
      expect do
        assignment.infer_times
      end.not_to change {
        assignment.lock_at
      }
    end

    it "does not adjust lock_at when it is not set to midnight" do
      assignment = @course.assignments.create!(due_at: "Sep 3 2008 12:00am")
      assignment.lock_at = "Sep 3 2008 10:30pm"
      expect do
        assignment.infer_times
      end.not_to change {
        assignment.lock_at
      }
    end
  end

  describe "all_day and all_day_date from due_at" do
    def fancy_midnight(opts = {})
      zone = opts[:zone] || Time.zone
      Time.use_zone(zone) do
        time = opts[:time] || Time.zone.now
        time.in_time_zone.midnight + 1.day - 1.minute
      end
    end

    before :once do
      @assignment = assignment_model(course: @course)
    end

    it "interprets 11:59pm as all day with no prior value" do
      @assignment.due_at = fancy_midnight(zone: "Alaska")
      @assignment.time_zone_edited = "Alaska"
      @assignment.save!
      expect(@assignment.all_day).to be true
    end

    it "interprets 11:59pm as all day with same-tz all-day prior value" do
      @assignment.due_at = fancy_midnight(zone: "Alaska") + 1.day
      @assignment.save!
      @assignment.due_at = fancy_midnight(zone: "Alaska")
      @assignment.time_zone_edited = "Alaska"
      @assignment.save!
      expect(@assignment.all_day).to be true
    end

    it "interprets 11:59pm as all day with other-tz all-day prior value" do
      @assignment.due_at = fancy_midnight(zone: "Baghdad")
      @assignment.save!
      @assignment.due_at = fancy_midnight(zone: "Alaska")
      @assignment.time_zone_edited = "Alaska"
      @assignment.save!
      expect(@assignment.all_day).to be true
    end

    it "interprets 11:59pm as all day with non-all-day prior value" do
      @assignment.due_at = fancy_midnight(zone: "Alaska") + 1.hour
      @assignment.save!
      @assignment.due_at = fancy_midnight(zone: "Alaska")
      @assignment.time_zone_edited = "Alaska"
      @assignment.save!
      expect(@assignment.all_day).to be true
    end

    it "does not interpret non-11:59pm as all day no prior value" do
      @assignment.due_at = fancy_midnight(zone: "Alaska").in_time_zone("Baghdad")
      @assignment.time_zone_edited = "Baghdad"
      @assignment.save!
      expect(@assignment.all_day).to be false
    end

    it "does not interpret non-11:59pm as all day with same-tz all-day prior value" do
      @assignment.due_at = fancy_midnight(zone: "Alaska")
      @assignment.save!
      @assignment.due_at = fancy_midnight(zone: "Alaska") + 1.hour
      @assignment.time_zone_edited = "Alaska"
      @assignment.save!
      expect(@assignment.all_day).to be false
    end

    it "does not interpret non-11:59pm as all day with other-tz all-day prior value" do
      @assignment.due_at = fancy_midnight(zone: "Baghdad")
      @assignment.save!
      @assignment.due_at = fancy_midnight(zone: "Alaska") + 1.hour
      @assignment.time_zone_edited = "Alaska"
      @assignment.save!
      expect(@assignment.all_day).to be false
    end

    it "does not interpret non-11:59pm as all day with non-all-day prior value" do
      @assignment.due_at = fancy_midnight(zone: "Alaska") + 1.hour
      @assignment.save!
      @assignment.due_at = fancy_midnight(zone: "Alaska") + 2.hours
      @assignment.time_zone_edited = "Alaska"
      @assignment.save!
      expect(@assignment.all_day).to be false
    end

    it "preserves all-day when only changing time zone" do
      @assignment.due_at = fancy_midnight(zone: "Alaska")
      @assignment.time_zone_edited = "Alaska"
      @assignment.save!
      @assignment.due_at = fancy_midnight(zone: "Alaska").in_time_zone("Baghdad")
      @assignment.time_zone_edited = "Baghdad"
      @assignment.save!
      expect(@assignment.all_day).to be true
    end

    it "preserves non-all-day when only changing time zone" do
      @assignment.due_at = fancy_midnight(zone: "Alaska").in_time_zone("Baghdad")
      @assignment.save!
      @assignment.due_at = fancy_midnight(zone: "Alaska")
      @assignment.time_zone_edited = "Alaska"
      @assignment.save!
      expect(@assignment.all_day).to be false
    end

    it "determines date from due_at's timezone" do
      @assignment.due_at = Time.zone.today.in_time_zone("Baghdad") + 1.hour # 01:00:00 AST +03:00 today
      @assignment.time_zone_edited = "Baghdad"
      @assignment.save!
      expect(@assignment.all_day_date).to eq Time.zone.today

      @assignment.due_at = @assignment.due_at.in_time_zone("Alaska") - 2.hours # 12:00:00 AKDT -08:00 previous day
      @assignment.time_zone_edited = "Alaska"
      @assignment.save!
      expect(@assignment.all_day_date).to eq Time.zone.today - 1.day
    end

    it "preserves all-day date when only changing time zone" do
      @assignment.due_at = Time.zone.today.in_time_zone("Baghdad") # 00:00:00 AST +03:00 today
      @assignment.time_zone_edited = "Baghdad"
      @assignment.save!
      @assignment.due_at = @assignment.due_at.in_time_zone("Alaska") # 13:00:00 AKDT -08:00 previous day
      @assignment.time_zone_edited = "Alaska"
      @assignment.save!
      expect(@assignment.all_day_date).to eq Time.zone.today
    end

    it "preserves non-all-day date when only changing time zone" do
      @assignment.due_at = Time.zone.today.in_time_zone("Alaska") - 11.hours # 13:00:00 AKDT -08:00 previous day
      @assignment.save!
      @assignment.due_at = @assignment.due_at.in_time_zone("Baghdad") # 00:00:00 AST +03:00 today
      @assignment.time_zone_edited = "Baghdad"
      @assignment.save!
      expect(@assignment.all_day_date).to eq Time.zone.today - 1.day
    end
  end

  describe "dates" do
    before :once do
      @assignment = assignment_model(course: @course)
    end

    it "does not allow lock_at date to be before due_date" do
      @assignment.due_at = Time.zone.today
      @assignment.lock_at = Time.zone.today - 2.days
      expect do
        @assignment.save!
      end.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "does not allow unlock_at date to be after due_date" do
      @assignment.due_at = Time.zone.today
      @assignment.unlock_at = Time.zone.today + 2.days
      expect do
        @assignment.save!
      end.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "does not allow unlock_at date to be after lock_at date" do
      @assignment.lock_at = Time.zone.today
      @assignment.unlock_at = Time.zone.today + 1.day
      expect do
        @assignment.save!
      end.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  it "destroys group overrides when the group category changes" do
    @assignment = assignment_model(course: @course)
    @assignment.group_category = group_category(context: @assignment.context)
    @assignment.save!

    overrides = Array.new(5) do
      override = @assignment.assignment_overrides.scope.new
      override.set = @assignment.group_category.groups.create!(context: @assignment.context)
      override.save!

      expect(override.workflow_state).to eq "active"
      override
    end
    old_version_number = @assignment.version_number

    @assignment.group_category = group_category(context: @assignment.context, name: "bar")
    @assignment.save!

    overrides.each do |override|
      override.reload

      expect(override.workflow_state).to eq "deleted"
      expect(override.versions.size).to eq 2
      expect(override.assignment_version).to eq old_version_number
    end
  end

  context "concurrent inserts" do
    before :once do
      assignment_model(course: @course)
      @assignment.context.reload

      @assignment.submissions.scope.delete_all
    end

    def concurrent_inserts
      real_sub = @assignment.submissions.build(user: @user)

      mock_submissions = Submission.none
      allow(mock_submissions).to receive(:build).and_return(real_sub).once
      allow(@assignment).to receive(:submissions).and_return(mock_submissions)

      sub = nil
      expect do
        sub = yield(@assignment, @user)
      end.not_to raise_error

      expect(sub).not_to be_new_record
      expect(sub).to eql real_sub
    end

    it "handles them gracefully in find_or_create_submission" do
      concurrent_inserts do |assignment, user|
        assignment.find_or_create_submission(user)
      end
    end

    it "handles them gracefully in submit_homework" do
      concurrent_inserts do |assignment, user|
        assignment.submit_homework(user, body: "test")
      end
    end
  end

  context "grading scales" do
    before :once do
      setup_assignment_without_submission
    end

    context "letter grades" do
      before :once do
        @assignment.update(grading_type: "letter_grade", points_possible: 20)
      end

      it "updates grades when assignment changes" do
        @enrollment = @student.enrollments.first
        @assignment.reload
        @sub = @assignment.grade_student(@student, grader: @teacher, grade: "C").first
        expect(@sub.grade).to eql("C")
        expect(@sub.score).to be(15.2)
        expect(@enrollment.reload.computed_current_score).to eq 76

        @assignment.points_possible = 30
        @assignment.save!
        @sub.reload
        expect(@sub.score).to be(15.2)
        expect(@sub.grade).to eql("F")
        expect(@enrollment.reload.computed_current_score).to eq 50.67
      end

      it "accepts lowercase letter grades" do
        @assignment.reload
        @sub = @assignment.grade_student(@student, grader: @teacher, grade: "c").first
        expect(@sub.grade).to eql("C")
        expect(@sub.score).to be(15.2)
      end
    end

    context "gpa scale grades" do
      before :once do
        @assignment.update(grading_type: "gpa_scale", points_possible: 20)
        @course.grading_standards.build({ title: "GPA" })
        gs = @course.grading_standards.last
        gs.data = { "4.0" => 0.94,
                    "3.7" => 0.90,
                    "3.3" => 0.87,
                    "3.0" => 0.84,
                    "2.7" => 0.80,
                    "2.3" => 0.77,
                    "2.0" => 0.74,
                    "1.7" => 0.70,
                    "1.3" => 0.67,
                    "1.0" => 0.64,
                    "0" => 0.01,
                    "M" => 0.0 }
        gs.assignments << @a
        gs.save!
      end

      it "updates grades when assignment changes" do
        @enrollment = @student.enrollments.first
        @assignment.reload
        @sub = @assignment.grade_student(@student, grader: @teacher, grade: "2.0").first
        expect(@sub.grade).to eql("2.0")
        expect(@sub.score).to be(15.2)
        expect(@enrollment.reload.computed_current_score).to eq 76

        @assignment.points_possible = 30
        @assignment.save!
        @sub.reload
        expect(@sub.score).to be(15.2)
        expect(@sub.grade).to eql("0")
        expect(@enrollment.reload.computed_current_score).to eq 50.67
      end

      it "accepts lowercase gpa grades" do
        @assignment.reload
        @sub = @assignment.grade_student(@student, grader: @teacher, grade: "m").first
        expect(@sub.grade).to eql("M")
        expect(@sub.score).to be(0.0)
      end
    end
  end

  describe "#grants_right?" do
    before(:once) do
      assignment_model(course: @course)
      @admin = account_admin_user
      teacher_in_course(course: @course)
      @grading_period_group = @course.root_account.grading_period_groups.create!(title: "Example Group")
      @grading_period_group.enrollment_terms << @course.enrollment_term
      @course.enrollment_term.save!
      @assignment.reload

      @grading_period_group.grading_periods.create!({
                                                      title: "Closed Grading Period",
                                                      start_date: 5.weeks.ago,
                                                      end_date: 3.weeks.ago,
                                                      close_date: 1.week.ago
                                                    })
      @grading_period_group.grading_periods.create!({
                                                      title: "Open Grading Period",
                                                      start_date: 3.weeks.ago,
                                                      end_date: 1.week.ago,
                                                      close_date: 1.week.from_now
                                                    })
    end

    context "to attach submission comment files" do
      it "is true when a student can read an assignment but the assignment is locked" do
        @assignment.due_at = 2.days.ago
        @assignment.lock_at = 1.day.ago
        @assignment.submission_types = "online_upload"
        @assignment.save!
        expect(@assignment.grants_right?(@student, :attach_submission_comment_files)).to be true
      end

      it "is true when an assignment is an online_quiz" do
        @assignment.due_at = 8.days.ago
        @assignment.lock_at = 1.week.ago
        @assignment.submission_types = "online_quiz"
        @assignment.save!
        expect(@assignment.grants_right?(@student, :attach_submission_comment_files)).to be true
      end

      it "is false when user is student in a limited access account" do
        @course.account.root_account.enable_feature!(:allow_limited_access_for_students)
        @course.account.settings[:enable_limited_access_for_students] = true
        @course.account.save!
        expect(@assignment.grants_right?(@student, :attach_submission_comment_files)).to be false
      end
    end

    context "to delete" do
      context "when there are no grading periods" do
        it "is true for admins" do
          allow(@course).to receive(:grading_periods?).and_return false
          expect(@assignment.reload.grants_right?(@admin, :delete)).to be true
        end

        it "is false for teachers" do
          allow(@course).to receive(:grading_periods?).and_return false
          expect(@assignment.reload.grants_right?(@teacher, :delete)).to be true
        end
      end

      context "when the assignment is due in a closed grading period" do
        before(:once) do
          @assignment.update(due_at: 4.weeks.ago)
        end

        it "is true for admins" do
          expect(@assignment.reload.grants_right?(@admin, :delete)).to be(true)
        end

        it "is false for teachers" do
          expect(@assignment.reload.grants_right?(@teacher, :delete)).to be(false)
        end
      end

      context "when the assignment is due in an open grading period" do
        before(:once) do
          @assignment.update(due_at: 2.weeks.ago)
        end

        it "is true for admins" do
          expect(@assignment.reload.grants_right?(@admin, :delete)).to be(true)
        end

        it "is true for teachers" do
          expect(@assignment.reload.grants_right?(@teacher, :delete)).to be(true)
        end
      end

      context "when the assignment is due after all grading periods" do
        before(:once) do
          @assignment.update(due_at: 1.day.from_now)
        end

        it "is true for admins" do
          expect(@assignment.reload.grants_right?(@admin, :delete)).to be(true)
        end

        it "is true for teachers" do
          expect(@assignment.reload.grants_right?(@teacher, :delete)).to be(true)
        end
      end

      context "when the assignment is due before all grading periods" do
        before(:once) do
          @assignment.update(due_at: 6.weeks.ago)
        end

        it "is true for admins" do
          expect(@assignment.reload.grants_right?(@admin, :delete)).to be(true)
        end

        it "is true for teachers" do
          expect(@assignment.reload.grants_right?(@teacher, :delete)).to be(true)
        end
      end

      context "when the assignment has no due date" do
        before(:once) do
          @assignment.update(due_at: nil)
        end

        it "is true for admins" do
          expect(@assignment.reload.grants_right?(@admin, :delete)).to be(true)
        end

        it "is true for teachers" do
          expect(@assignment.reload.grants_right?(@teacher, :delete)).to be(true)
        end
      end

      context "when the assignment is due in a closed grading period for a student" do
        before(:once) do
          @assignment.update(due_at: 2.days.from_now)
          override = @assignment.assignment_overrides.build
          override.set = @course.default_section
          override.override_due_at(4.weeks.ago)
          override.save!
        end

        it "is true for admins" do
          expect(@assignment.reload.grants_right?(@admin, :delete)).to be(true)
        end

        it "is false for teachers" do
          expect(@assignment.reload.grants_right?(@teacher, :delete)).to be(false)
        end
      end

      context "when the assignment is overridden with no due date for a student" do
        before(:once) do
          @assignment.update(due_at: nil)
          override = @assignment.assignment_overrides.build
          override.set = @course.default_section
          override.save!
        end

        it "is true for admins" do
          expect(@assignment.reload.grants_right?(@admin, :delete)).to be(true)
        end

        it "is true for teachers" do
          expect(@assignment.reload.grants_right?(@teacher, :delete)).to be(true)
        end
      end

      context "when the assignment has a deleted override in a closed grading period for a student" do
        before(:once) do
          @assignment.update(due_at: 2.days.from_now)
          override = @assignment.assignment_overrides.build
          override.set = @course.default_section
          override.override_due_at(4.weeks.ago)
          override.save!
          override.destroy
        end

        it "is true for admins" do
          expect(@assignment.reload.grants_right?(@admin, :delete)).to be(true)
        end

        it "is true for teachers" do
          expect(@assignment.reload.grants_right?(@teacher, :delete)).to be(true)
        end
      end

      context "when the assignment is overridden with no due date and is only visible to overrides" do
        before(:once) do
          @assignment.update(due_at: 4.weeks.ago, only_visible_to_overrides: true)
          override = @assignment.assignment_overrides.build
          override.set = @course.default_section
          override.save!
        end

        it "is true for admins" do
          expect(@assignment.reload.grants_right?(@admin, :delete)).to be(true)
        end

        it "is false for teachers" do
          # since the override does not have the due date overridden, we fall
          # back to using the assignment's due_at, which falls in a closed grading period
          expect(@assignment.reload.grants_right?(@teacher, :delete)).to be(false)
        end
      end
    end
  end

  context "as_json" do
    before :once do
      assignment_model(course: @course)
    end

    it "includes permissions if specified" do
      expect(@assignment.to_json).not_to match(/permissions/)
      expect(@assignment.to_json(permissions: { user: nil })).to match(/"permissions"\s*:\s*\{/)
      expect(@assignment.grants_right?(@teacher, :create)).to be(true)
      expect(@assignment.to_json(permissions: { user: @teacher, session: nil })).to match(/"permissions"\s*:\s*\{"/)
      hash = @assignment.as_json(permissions: { user: @teacher, session: nil })
      expect(hash["assignment"]).not_to be_nil
      expect(hash["assignment"]["permissions"]).not_to be_nil
      expect(hash["assignment"]["permissions"]).not_to be_empty
      expect(hash["assignment"]["permissions"]["read"]).to be(true)
    end

    it "serializes with roots included in nested elements" do
      @course.assignments.create!(title: "some assignment")
      hash = @course.as_json(include: :assignments)
      expect(hash["course"]).not_to be_nil
      expect(hash["course"]["assignments"]).not_to be_empty
      expect(hash["course"]["assignments"][0]).not_to be_nil
      expect(hash["course"]["assignments"][0]["assignment"]).not_to be_nil
    end

    it "serializes with permissions" do
      hash = @course.as_json(permissions: { user: @teacher, session: nil })
      expect(hash["course"]).not_to be_nil
      expect(hash["course"]["permissions"]).not_to be_nil
      expect(hash["course"]["permissions"]).not_to be_empty
      expect(hash["course"]["permissions"]["read"]).to be(true)
    end

    it "excludes root" do
      hash = @course.as_json(include_root: false, permissions: { user: @teacher, session: nil })
      expect(hash["course"]).to be_nil
      expect(hash["name"]).to eql(@course.name)
      expect(hash["permissions"]).not_to be_nil
      expect(hash["permissions"]).not_to be_empty
      expect(hash["permissions"]["read"]).to be(true)
    end

    it "includes group_category" do
      assignment_model(group_category: "Something", course: @course)
      hash = @assignment.as_json
      expect(hash["assignment"]["group_category"]).to eq "Something"
    end

    context "when including rubric_association" do
      before(:once) do
        @rubric = Rubric.create!(user: @teacher, context: @course)
      end

      context "when including root" do
        let(:json) { @assignment.as_json(include: [:rubric_association])[:assignment] }

        it "does not include a rubric_association when there is no rubric_association" do
          expect(json).not_to have_key "rubric_association"
        end

        it "does not include a rubric_association when there is a rubric_association but it is soft-deleted" do
          rubric_association = @rubric.associate_with(@assignment, @course, purpose: "grading")
          rubric_association.destroy
          expect(json).not_to have_key "rubric_association"
        end

        it "includes a rubric_association when there is a rubric_association and it is not deleted" do
          rubric_association = @rubric.associate_with(@assignment, @course, purpose: "grading")
          expect(json.dig("rubric_association", "rubric_association", "id")).to eq rubric_association.id
        end
      end

      context "when excluding root" do
        let(:json) { @assignment.as_json(include: [:rubric_association], include_root: false) }

        it "does not include a rubric_association when there is no rubric_association" do
          expect(json).not_to have_key "rubric_association"
        end

        it "does not include a rubric_association when there is a rubric_association but it is soft-deleted" do
          rubric_association = @rubric.associate_with(@assignment, @course, purpose: "grading")
          rubric_association.destroy
          expect(json).not_to have_key "rubric_association"
        end

        it "includes a rubric_association when there is a rubric_association and it is not deleted" do
          rubric_association = @rubric.associate_with(@assignment, @course, purpose: "grading")
          expect(json.dig("rubric_association", "id")).to eq rubric_association.id
        end
      end
    end
  end

  context "quizzes" do
    before :once do
      assignment_model(submission_types: "online_quiz", course: @course)
    end

    it "creates a quiz if none exists and specified" do
      @a.reload
      expect(@a.submission_types).to eql("online_quiz")
      expect(@a.quiz).not_to be_nil
      expect(@a.quiz.assignment_id).to eql(@a.id)
      @a.due_at = Time.zone.now
      @a.save
      @a.reload
      expect(@a.quiz).not_to be_nil
      expect(@a.quiz.assignment_id).to eql(@a.id)
    end

    it "deletes a quiz if no longer specified" do
      @a.reload
      expect(@a.submission_types).to eql("online_quiz")
      expect(@a.quiz).not_to be_nil
      expect(@a.quiz.assignment_id).to eql(@a.id)
      @a.submission_types = "on_paper"
      @a.save!
      @a.reload
      expect(@a.quiz).to be_nil
    end

    it "does not delete the assignment when unlinked from a quiz" do
      @a.reload
      expect(@a.submission_types).to eql("online_quiz")
      @quiz = @a.quiz
      @quiz.unpublish!
      expect(@quiz).not_to be_nil
      expect(@quiz.state).to be(:unpublished)
      expect(@quiz.assignment_id).to eql(@a.id)
      @a.submission_types = "on_paper"
      @a.save!
      @quiz = Quizzes::Quiz.find(@quiz.id)
      expect(@quiz.assignment_id).to be_nil
      expect(@quiz.state).to be(:deleted)
      @a.reload
      expect(@a.quiz).to be_nil
      expect(@a.state).to be(:unpublished)
    end

    it "does not delete the quiz if non-empty when unlinked" do
      @a.reload
      expect(@a.submission_types).to eql("online_quiz")
      @quiz = @a.quiz
      expect(@quiz).not_to be_nil
      expect(@quiz.assignment_id).to eql(@a.id)
      @quiz.quiz_questions.create!
      @quiz.generate_quiz_data
      @quiz.save!
      @a.quiz.reload
      expect(@quiz.root_entries).not_to be_empty
      @a.submission_types = "on_paper"
      @a.save!
      @a.reload
      expect(@a.quiz).to be_nil
      expect(@a.state).to be(:published)
      @quiz = Quizzes::Quiz.find(@quiz.id)
      expect(@quiz.assignment_id).to be_nil
      expect(@quiz.state).to be(:available)
    end

    it "grabs the original quiz if unlinked and relinked" do
      @a.reload
      expect(@a.submission_types).to eql("online_quiz")
      @quiz = @a.quiz
      expect(@quiz).not_to be_nil
      expect(@quiz.assignment_id).to eql(@a.id)
      @a.quiz.reload
      @a.submission_types = "on_paper"
      @a.save!
      @a.submission_types = "online_quiz"
      @a.save!
      @a.reload
      expect(@a.quiz).to eql(@quiz)
      expect(@a.state).to be(:published)
      @quiz.reload
      expect(@quiz.state).to be(:available)
    end

    it "updates the draft state of its associated quiz" do
      @a.reload
      @a.publish
      @a.save!
      expect(@a.quiz.reload).to be_published
      @a.unpublish
      expect(@a.quiz.reload).not_to be_published
    end

    describe "#quiz?" do
      it "knows that it is a quiz" do
        @a.reload
        expect(@a.quiz?).to be true
      end

      it "knows that an assignment is not a quiz" do
        @a.reload
        @a.quiz = nil
        @a.submission_types = "postal_delivery_of_an_elephant"
        expect(@a.quiz?).to be false
      end
    end
  end

  describe "scope :not_excluded_from_accessibility_scan" do
    let(:course) { course_model }

    it "includes regular assignments" do
      regular_assignment = course.assignments.create!(title: "Regular Assignment")
      expect(course.assignments.not_excluded_from_accessibility_scan).to include(regular_assignment)
    end

    it "excludes Classic Quiz assignments" do
      quiz = course.quizzes.create!(title: "Classic Quiz", quiz_type: "assignment")
      classic_quiz_assignment = quiz.assignment
      expect(course.assignments.not_excluded_from_accessibility_scan).not_to include(classic_quiz_assignment)
    end
  end

  describe ".assignment_scope_for_context" do
    it "includes assignments only from the specified course" do
      assignment = @course.assignments.create!
      other = Course.create!.assignments.create!
      scope = AbstractAssignment.assignment_scope_for_context(@course)
      expect(scope).to include(assignment)
      expect(scope).not_to include(other)
    end
  end

  context "participants" do
    before :once do
      setup_differentiated_assignments(ta: true)
    end

    it "returns users with visibility" do
      expect(@assignment.participants.length).to eq(4) # teacher, TA, 2 students
    end

    it "includes students with visibility" do
      expect(@assignment.participants.include?(@student1)).to be_truthy
    end

    it "excludes students with inactive enrollments" do
      @student1.student_enrollments.first.deactivate
      expect(@assignment.participants.include?(@student1)).to be_falsey
    end

    it "excludes students with completed enrollments" do
      @student1.student_enrollments.first.complete!
      expect(@assignment.participants.include?(@student1)).to be_falsey
    end

    it "excludes students whose only relevant enrollment is concluded" do
      student = create_users(1, return_type: :record).first
      student_in_section(@section2, user: student)
      student_in_section(@section1, user: student, allow_multiple_enrollments: true)
      @course.enrollments.find_by(user: student, course_section: @section1).complete!
      expect(@assignment.participants).not_to include(student)
    end

    it "excludes students with completed enrollments by date" do
      @course.start_at = 2.days.ago
      @course.conclude_at = 1.day.ago
      @course.restrict_enrollments_to_course_dates = true
      @course.save!
      expect(@assignment.participants.include?(@student1)).to be_falsey
    end

    it "excludes students with completed enrollments by date when not differentiated" do
      @course.update!(
        conclude_at: 1.day.ago,
        restrict_enrollments_to_course_dates: true,
        start_at: 2.days.ago
      )
      # reload the course to clear any cached results of the participating_students_by_date scope
      @course.reload

      @assignment.update!(only_visible_to_overrides: false)
      expect(@assignment.participants(by_date: true)).not_to include(@student1)
    end

    it "excludes students without visibility" do
      expect(@assignment.participants.include?(@student2)).to be_falsey
    end

    it "includes admins with visibility" do
      expect(@assignment.participants.include?(@teacher)).to be_truthy
      expect(@assignment.participants.include?(@ta)).to be_truthy
    end
  end

  context "broadcast policy" do
    context "due date changed" do
      before :once do
        Notification.create(name: "Assignment Due Date Changed")
      end

      it "creates a message when an assignment due date has changed" do
        assignment_model(title: "Assignment with unstable due date", course: @course)
        @a.created_at = 1.month.ago
        @a.due_at = 1.minute.from_now
        @a.save!
        expect(@a.messages_sent).to include("Assignment Due Date Changed")
        expect(@a.messages_sent["Assignment Due Date Changed"].first.from_name).to eq @course.name
      end

      it "does not create a message when everything but the assignment due date has changed" do
        t = Time.parse("Sep 1, 2009 5:00pm")
        assignment_model(title: "Assignment with unstable due date", due_at: t, course: @course)
        expect(@a.due_at).to eql(t)
        @a.submission_types = "online_url"
        @a.title = "New Title"
        @a.due_at = t + 1
        @a.description = "New description"
        @a.points_possible = 50
        @a.save!
        expect(@a.messages_sent).not_to include("Assignment Due Date Changed")
      end
    end

    context "assignment graded" do
      before(:once) { setup_assignment_with_students }

      specify { expect(@assignment).to be_published }

      it "notifies students when their grade is changed" do
        @sub2 = @assignment.grade_student(@stu2, grade: 8, grader: @teacher).first
        expect(@sub2.messages_sent).not_to be_empty
        expect(@sub2.messages_sent["Submission Graded"]).to be_present
        expect(@sub2.messages_sent["Submission Graded"].first.from_name).to eq @course.name
        expect(@sub2.messages_sent["Submission Grade Changed"]).to be_nil
        @sub2.update(graded_at: Time.zone.now - (60 * 60))
        @sub2 = @assignment.grade_student(@stu2, grade: 9, grader: @teacher).first
        expect(@sub2.messages_sent).not_to be_empty
        expect(@sub2.messages_sent["Submission Graded"]).to be_nil
        expect(@sub2.messages_sent["Submission Grade Changed"]).to be_present
        expect(@sub2.messages_sent["Submission Grade Changed"].first.from_name).to eq @course.name
      end

      it "does not notify students when their grade is changed when grades are not yet posted" do
        @assignment.ensure_post_policy(post_manually: true)
        @sub2 = @assignment.grade_student(@stu2, grade: 8, grader: @teacher).first
        @sub2.update(graded_at: Time.zone.now - (60 * 60))
        @sub2 = @assignment.grade_student(@stu2, grade: 9, grader: @teacher).first
        expect(@sub2.messages_sent).to be_empty
      end
    end

    context "assignment changed" do
      before :once do
        Notification.create(name: "Assignment Changed")
        assignment_model(course: @course)
        @a.unmute!
      end

      it "creates a message when an assignment changes after it's been published" do
        @a.created_at = Time.zone.parse("Jan 2 2000")
        @a.description = "something different"
        @a.notify_of_update = true
        @a.save
        expect(@a.messages_sent).to include("Assignment Changed")
        expect(@a.messages_sent["Assignment Changed"].first.from_name).to eq @course.name
      end

      it "does not create a message when an assignment changes SHORTLY AFTER it's been created" do
        @a.description = "something different"
        @a.save
        expect(@a.messages_sent).not_to include("Assignment Changed")
      end

      it "does not create a message when a muted assignment changes" do
        @a.mute!
        @a = Assignment.find(@a.id) # blank slate for messages_sent
        @a.description = "something different"
        @a.save
        expect(@a.messages_sent).to be_empty
      end
    end

    context "assignment created" do
      before :once do
        Notification.create(name: "Assignment Created")
      end

      it "creates a message when an assignment is added to a course in process" do
        assignment_model(course: @course)
        expect(@a.messages_sent).to include("Assignment Created")
        expect(@a.messages_sent["Assignment Created"].first.from_name).to eq @course.name
      end

      it "does not create a message in an unpublished course" do
        Notification.create(name: "Assignment Created")
        course_with_teacher(active_user: true)
        assignment_model(course: @course)
        expect(@a.messages_sent).not_to include("Assignment Created")
      end
    end

    context "varied due date notifications" do
      before :once do
        communication_channel(@teacher, { username: "teacher@instructure.com", active_cc: true })

        @studentA = user_with_pseudonym(active_all: true, name: "StudentA", username: "studentA@instructure.com")
        @ta = user_with_pseudonym(active_all: true, name: "TA1", username: "ta1@instructure.com")
        @course.enroll_student(@studentA).update_attribute(:workflow_state, "active")
        @course.enroll_user(@ta, "TaEnrollment", enrollment_state: "active", limit_privileges_to_course_section: true)

        @section2 = @course.course_sections.create!(name: "section 2")
        @studentB = user_with_pseudonym(active_all: true, name: "StudentB", username: "studentB@instructure.com")
        @ta2 = user_with_pseudonym(active_all: true, name: "TA2", username: "ta2@instructure.com")
        @section2.enroll_user(@studentB, "StudentEnrollment", "active")
        @course.enroll_user(@ta2, "TaEnrollment", section: @section2, enrollment_state: "active", limit_privileges_to_course_section: true)

        Time.zone = "Alaska"
        default_due = Time.zone.parse("01 Jan 2011 14:00 AKST")
        section_2_due = Time.zone.parse("02 Jan 2011 14:00 AKST")
        @assignment = @course.assignments.build(title: "some assignment", due_at: default_due, submission_types: ["online_text_entry"])
        @assignment.save_without_broadcasting!
        override = @assignment.assignment_overrides.build
        override.set = @section2
        override.override_due_at(section_2_due)
        override.save!
      end

      context "assignment created" do
        before :once do
          Notification.create(name: "Assignment Created")
        end

        it "preload user roles for much fasterness" do
          expect(@assignment.context).to receive(:preloaded_user_has_been?).at_least(:once)

          @assignment.do_notifications!
        end

        it "notifies of the correct due date for the recipient, or 'multiple'" do
          @assignment.do_notifications!

          messages_sent = @assignment.messages_sent["Assignment Created"]
          expect(messages_sent.detect { |m| m.user_id == @teacher.id }.body).to include "Multiple Dates"
          expect(messages_sent.detect { |m| m.user_id == @studentA.id }.body).to include "Jan 1, 2011"
          expect(messages_sent.detect { |m| m.user_id == @ta.id }.body).to include "Multiple Dates"
          expect(messages_sent.detect { |m| m.user_id == @studentB.id }.body).to include "Jan 2, 2011"
          expect(messages_sent.detect { |m| m.user_id == @ta2.id }.body).to include "Multiple Dates"
        end

        it "notifies the correct people with differentiated_assignments enabled" do
          section = @course.course_sections.create!(name: "Lonely Section")
          student = student_in_section(section)
          @assignment.do_notifications!

          messages_sent = @assignment.messages_sent["Assignment Created"]
          expect(messages_sent.detect { |m| m.user_id == @teacher.id }.body).to include "Multiple Dates"
          expect(messages_sent.detect { |m| m.user_id == @studentA.id }.body).to include "Jan 1, 2011"
          expect(messages_sent.detect { |m| m.user_id == @ta.id }.body).to include "Multiple Dates"
          expect(messages_sent.detect { |m| m.user_id == @studentB.id }.body).to include "Jan 2, 2011"
          expect(messages_sent.detect { |m| m.user_id == @ta2.id }.body).to include "Multiple Dates"
          expect(messages_sent.detect { |m| m.user_id == student.id }).to be_nil
        end

        it "collapses identical instructor due dates" do
          # change the override to match the default due date
          override = @assignment.assignment_overrides.first
          override.override_due_at(@assignment.due_at)
          override.save!
          @assignment.reload

          @assignment.do_notifications!

          # when the override matches the default, show the default and not "Multiple"
          messages_sent = @assignment.messages_sent["Assignment Created"]
          messages_sent.each { |m| expect(m.body).to include "Jan 1, 2011" }
        end
      end

      context "assignment due date changed" do
        before :once do
          Notification.create(name: "Assignment Due Date Changed")
          Notification.create(name: "Assignment Due Date Override Changed")
        end

        it "notifies appropriate parties when the default due date changes" do
          @assignment.update_attribute(:created_at, 1.day.ago)

          @assignment.due_at = Time.zone.parse("09 Jan 2011 14:00 AKST")
          @assignment.save!

          messages_sent = @assignment.messages_sent["Assignment Due Date Changed"]
          expect(messages_sent.detect { |m| m.user_id == @teacher.id }.body).to include "Jan 9, 2011"
          expect(messages_sent.detect { |m| m.user_id == @studentA.id }.body).to include "Jan 9, 2011"
          expect(messages_sent.detect { |m| m.user_id == @ta.id }.body).to include "Jan 9, 2011"
          expect(messages_sent.detect { |m| m.user_id == @studentB.id }).to be_nil
          expect(messages_sent.detect { |m| m.user_id == @ta2.id }.body).to include "Jan 9, 2011"
        end

        it "notifies appropriate parties when an override due date changes" do
          @assignment.update_attribute(:created_at, 1.day.ago)

          override = @assignment.assignment_overrides.first.reload
          override.override_due_at(Time.zone.parse("11 Jan 2011 11:11 AKST"))
          override.save!

          messages_sent = override.messages_sent["Assignment Due Date Changed"]
          expect(messages_sent.detect { |m| m.user_id == @studentA.id }).to be_nil
          expect(messages_sent.detect { |m| m.user_id == @studentB.id }.body).to include "Jan 11, 2011"

          messages_sent = override.messages_sent["Assignment Due Date Override Changed"]
          expect(messages_sent.detect { |m| m.user_id == @ta.id }).to be_nil
          expect(messages_sent.detect { |m| m.user_id == @teacher.id }.body).to include "Jan 11, 2011"
          expect(messages_sent.detect { |m| m.user_id == @ta2.id }.body).to include "Jan 11, 2011"
        end
      end

      context "assignment submitted late" do
        before :once do
          Notification.create(name: "Assignment Submitted")
          Notification.create(name: "Assignment Submitted Late")
        end

        it "sends a late submission notification iff the submit date is late for the submitter" do
          fake_submission_time = Time.zone.parse "Jan 01 17:00:00 -0900 2011"
          allow(Time).to receive(:now).and_return(fake_submission_time)
          subA = @assignment.submit_homework @studentA, submission_type: "online_text_entry", body: "ooga"
          subB = @assignment.submit_homework @studentB, submission_type: "online_text_entry", body: "booga"

          expect(subA.messages_sent["Assignment Submitted Late"]).not_to be_nil
          expect(subB.messages_sent["Assignment Submitted Late"]).to be_nil
        end
      end

      context "group assignment submitted late" do
        before :once do
          Notification.create(name: "Group Assignment Submitted Late")
        end

        it "sends a late submission notification iff the submit date is late for the group" do
          @a = assignment_model(course: @course, group_category: "Study Groups", due_at: Time.zone.parse("Jan 01 17:00:00 -0900 2011"), submission_types: ["online_text_entry"])
          @group1 = @a.context.groups.create!(name: "Study Group 1", group_category: @a.group_category)
          @group1.add_user(@studentA)
          @group2 = @a.context.groups.create!(name: "Study Group 2", group_category: @a.group_category)
          @group2.add_user(@studentB)
          override = @a.assignment_overrides.new
          override.set = @group2
          override.override_due_at(Time.zone.parse("Jan 03 17:00:00 -0900 2011"))
          override.save!
          fake_submission_time = Time.zone.parse("Jan 02 17:00:00 -0900 2011")
          allow(Time).to receive(:now).and_return(fake_submission_time)
          subA = @assignment.submit_homework @studentA, submission_type: "online_text_entry", body: "eenie"
          subB = @assignment.submit_homework @studentB, submission_type: "online_text_entry", body: "meenie"

          expect(subA.messages_sent["Group Assignment Submitted Late"]).not_to be_nil
          expect(subB.messages_sent["Group Assignment Submitted Late"]).to be_nil
        end
      end
    end
  end

  context "group assignment" do
    before :once do
      setup_assignment_with_group
      @a.unmute!
    end

    it "submits the homework for all students in the same group" do
      sub = @a.submit_homework(@u1, submission_type: "online_text_entry", body: "Some text for you")
      expect(sub.user_id).to eql(@u1.id)
      @a.reload
      subs = @a.submissions.not_placeholder
      expect(subs.length).to be(2)
      expect(subs.map(&:group_id).uniq).to eql([@group.id])
      expect(subs.map(&:submission_type).uniq).to eql(["online_text_entry"])
      expect(subs.map(&:body).uniq).to eql(["Some text for you"])
    end

    it "creates attachment associations for all students in the same group when file_association_access flag is enabled" do
      attachment = attachment_model(context: @u1)
      attachment.root_account.enable_feature!(:file_association_access)
      body = "<a href='/users/#{@u1.id}/files/#{attachment.id}'>#{attachment.display_name}</a>"
      @a.submit_homework(@u1, submission_type: "online_text_entry", body:)
      @a.reload

      sub1, sub2 = @a.all_submissions.where(user_id: [@u1.id, @u2.id])

      expect(attachment.attachment_associations.count).to eq(2)
      expect(attachment.attachment_associations.pluck(:context_id)).to match_array([sub1.id, sub2.id])
    end

    it "submits the homework for all students in the group if grading them individually" do
      @a.update_attribute(:grade_group_students_individually, true)
      @a.submit_homework(@u1, submission_type: "online_text_entry", body: "Test submission")
      @a.reload
      submissions = @a.submissions.not_placeholder
      expect(submissions.length).to be 2
      expect(submissions.map(&:group_id).uniq).to eql [@group.id]
      expect(submissions.map(&:submission_type).uniq).to eql ["online_text_entry"]
      expect(submissions.map(&:body).uniq).to eql ["Test submission"]
    end

    it "updates submission for all students in the same group" do
      res = @a.grade_student(@u1, grade: "10", grader: @teacher)
      expect(res).not_to be_nil
      expect(res).not_to be_empty
      expect(res.length).to be(2)
      expect(res.map(&:user)).to include(@u1)
      expect(res.map(&:user)).to include(@u2)
    end

    it "creates an initial submission comment for only the submitter by default" do
      sub = @a.submit_homework(@u1, submission_type: "online_text_entry", body: "Some text for you", comment: "hey teacher, i hate my group. i did this entire project by myself :(")
      expect(sub.user_id).to eql(@u1.id)
      expect(sub.submission_comments.size).to be 1
      @a.reload
      other_sub = (@a.submissions - [sub])[0]
      expect(other_sub.submission_comments.size).to be 0
    end

    it "adds a submission comment for only the specified user by default" do
      @a.submit_homework(@u1, submission_type: "online_text_entry", body: "Some text for you", comment: "ohai teacher, we had so much fun working together", group_comment: "1")
      res = @a.update_submission(@u1, comment: "woot")
      expect(res).not_to be_nil
      expect(res).not_to be_empty
      expect(res.length).to be(1)
      expect(res.find { |s| s.user == @u1 }.submission_comments).not_to be_empty
      expect(res.find { |s| s.user == @u2 }).to be_nil # .submission_comments.should be_empty
    end

    it "updates submission for only the individual student if set thay way" do
      @a.update_attribute(:grade_group_students_individually, true)
      res = @a.grade_student(@u1, grade: "10", grader: @teacher)
      expect(res).not_to be_nil
      expect(res).not_to be_empty
      expect(res.length).to be(1)
      expect(res[0].user).to eql(@u1)
    end

    it "creates an initial submission comment for all group members if specified" do
      sub = @a.submit_homework(@u1, submission_type: "online_text_entry", body: "Some text for you", comment: "ohai teacher, we had so much fun working together", group_comment: "1")
      expect(sub.user_id).to eql(@u1.id)
      expect(sub.submission_comments.size).to be 1
      @a.reload
      other_sub = (@a.submissions.not_placeholder - [sub])[0]
      expect(other_sub.submission_comments.size).to be 1
    end

    it "adds a submission comment for all group members if specified" do
      @a.submit_homework(@u1, submission_type: "online_text_entry", body: "Some text for you")
      res = @a.update_submission(@u1, comment: "woot", group_comment: "1")
      expect(res).not_to be_nil
      expect(res).not_to be_empty
      expect(res.length).to be(2)
      expect(res.find { |s| s.user == @u1 }.submission_comments).not_to be_empty
      expect(res.find { |s| s.user == @u2 }.submission_comments).not_to be_empty
      # all the comments should have the same group_comment_id, for deletion
      comments = SubmissionComment.for_assignment_id(@a.id).to_a
      expect(comments.size).to eq 2
      group_comment_id = comments[0].group_comment_id
      expect(group_comment_id).to be_present
      expect(comments.all? { |c| c.group_comment_id == group_comment_id }).to be_truthy
    end

    it "hides grading comments for all group members if commenter is teacher and grades are hidden after commenting" do
      @a.update_submission(@u1, comment: "woot", group_comment: "1", author: @teacher)
      @a.mute!

      comments = @a.submissions.preload(:submission_comments).map(&:submission_comments).flatten
      expect(comments.map(&:hidden?)).to all(be true)
    end

    it "does not hide grading comments for all group members if commenter is student and assignment is muted after commenting" do
      @a.update_submission(@u1, comment: "woot", group_comment: "1", author: @u1)
      @a.mute!

      comments = @a.submissions.preload(:submission_comments).map(&:submission_comments).flatten
      expect(comments.map(&:hidden?)).to all(be false)
    end

    it "shows grading comments for all group members if commenter is teacher and assignment is unmuted" do
      @a.mute!
      @a.update_submission(@u1, comment: "woot", group_comment: "1", author: @teacher)
      @a.unmute!

      comments = @a.submissions.preload(:submission_comments).map(&:submission_comments).flatten
      expect(comments.map(&:hidden?)).to all(be false)
    end

    it "return the single submission if the user is not in a group" do
      res = @a.grade_student(@u3, comment: "woot", group_comment: "1")
      expect(res).not_to be_nil
      expect(res).not_to be_empty
      expect(res.length).to be(1)
      res = @a.update_submission(@u3, comment: "woot", group_comment: "1")
      comments = res.find { |s| s.user == @u3 }.submission_comments
      expect(comments.size).to eq 1
      expect(comments[0].group_comment_id).to be_nil
    end

    it "shares the uploaded file but keeps an individual override off the other member's grade" do
      @a.update_attribute :submission_types, "online_upload"
      f = @u1.attachments.create! uploaded_data: StringIO.new("blah"),
                                  context: @u1,
                                  filename: "blah.txt"
      @a.submit_homework(@u1, attachments: [f])
      @a.grade_student(@u1, score: 8, grader: @teacher)
      @a.update!(grade_group_students_individually: true)
      @a.grade_student(@u2, score: 9, grader: @teacher)

      submissions = @a.submissions.reload.not_placeholder.index_by(&:user_id)
      expect(submissions.transform_values(&:score)).to eq(@u1.id => 8, @u2.id => 9)
      submissions.each_value { |submission| expect(submission.attachments).to eq [f] }
    end
  end

  context "adheres_to_policy" do
    it "serializes permissions" do
      @assignment = @course.assignments.create!(title: "some assignment")
      data = @assignment.as_json(permissions: { user: @user, session: nil })
      expect(data).not_to be_nil
      expect(data["assignment"]).not_to be_nil
      expect(data["assignment"]["permissions"]).not_to be_nil
      expect(data["assignment"]["permissions"]).not_to be_empty
    end
  end

  describe "sections_with_visibility" do
    before(:once) do
      course_with_teacher(active_all: true)
      @section = @course.course_sections.create!
      @student = student_in_section(@section)
      @assignment, @assignment2, @assignment3 = (1..3).map { @course.assignments.create! }

      @assignment.only_visible_to_overrides = true
      create_section_override_for_assignment(@assignment, course_section: @section)

      @assignment2.only_visible_to_overrides = true

      @assignment3.only_visible_to_overrides = false
      create_section_override_for_assignment(@assignment3, course_section: @section)
      [@assignment, @assignment2, @assignment3].each(&:save!)
    end

    it "returns only sections with overrides with differentiated assignments on" do
      expect(@assignment.sections_with_visibility(@teacher)).to eq [@section]
      expect(@assignment2.sections_with_visibility(@teacher)).to eq []
      expect(@assignment3.sections_with_visibility(@teacher)).to eq @course.course_sections
    end
  end

  context "modules" do
    it "is locked when part of a locked module" do
      ag = @course.assignment_groups.create!
      a1 = ag.assignments.create!(context: course_factory)
      expect(a1.locked_for?(@user)).to be_falsey

      m = @course.context_modules.create!
      ct = ContentTag.new
      ct.content_id = a1.id
      ct.content_type = "Assignment"
      ct.context_id = course_factory.id
      ct.context_type = "Course"
      ct.title = "Assignment"
      ct.tag_type = "context_module"
      ct.context_module_id = m.id
      ct.context_code = "course_#{@course.id}"
      ct.save!

      m.unlock_at = Time.now.in_time_zone + 1.day
      m.save
      a1.reload
      expect(a1.locked_for?(@user)).to be_truthy
    end


    it "is locked when associated quiz is part of a locked module" do
      a1 = assignment_model(course: @course, submission_types: "online_quiz")
      a1.reload
      expect(a1.locked_for?(@user)).to be_falsey

      m = @course.context_modules.create!
      m.add_item(id: a1.quiz.id, type: "quiz")

      m.unlock_at = Time.now.in_time_zone + 1.day
      m.save
      a1.reload
      expect(a1.locked_for?(@user)).to be_truthy
    end
  end

  context "group_students" do
    it "returns [nil, [student]] unless the assignment has a group_category" do
      @assignment = assignment_model(course: @course)
      @student = user_model
      expect(@assignment.group_students(@student)).to eq [nil, [@student]]
    end

    it "returns [nil, [student]] if the context doesn't have any active groups in the same category" do
      @assignment = assignment_model(group_category: "Fake Category", course: @course)
      @student = user_model
      expect(@assignment.group_students(@student)).to eq [nil, [@student]]
    end

    it "returns [nil, [student]] if the student isn't in any of the candidate groups" do
      @assignment = assignment_model(group_category: "Category", course: @course)
      @group = @course.groups.create(name: "Group", group_category: @assignment.group_category)
      @student = user_model
      expect(@assignment.group_students(@student)).to eq [nil, [@student]]
    end

    it "returns [group, [students from group]] if the student is in one of the candidate groups" do
      @assignment = assignment_model(group_category: "Category", course: @course)
      @course.enroll_student(@student1 = user_model)
      @course.enroll_student(@student2 = user_model)
      @course.enroll_student(@student3 = user_model)
      @group1 = @course.groups.create(name: "Group 1", group_category: @assignment.group_category)
      @group1.add_user(@student1)
      @group1.add_user(@student2)
      @group2 = @course.groups.create(name: "Group 2", group_category: @assignment.group_category)
      @group2.add_user(@student3)

      # have to reload because the enrolled students above don't show up in
      # Course#students until the course has been reloaded
      result = @assignment.reload.group_students(@student1)
      expect(result.first).to eq @group1
      expect(result.last.map(&:id).sort).to eq [@student1, @student2].map(&:id).sort
    end

    it "returns distinct users" do
      s1, s2 = n_students_in_course(2)

      section = @course.course_sections.create! name: "some section"
      e = @course.enroll_user s1,
                              "StudentEnrollment",
                              section:,
                              allow_multiple_enrollments: true
      e.update_attribute :workflow_state, "active"

      gc = @course.group_categories.create! name: "Homework Groups"
      group = gc.groups.create! name: "Group 1", context: @course
      group.add_user(s1)
      group.add_user(s2)

      a = @course.assignments.create! name: "Group Assignment",
                                      group_category_id: gc.id
      g, students = a.group_students(s1)
      expect(g).to eq group
      expect(students.sort_by(&:id)).to eq [s1, s2]
    end
  end

  it "provides has_group_category?" do
    assignment = assignment_model(course: @course)
    expect(assignment.has_group_category?).to be_falsey
    assignment.group_category = assignment.context.group_categories.create(name: "my category")
    expect(assignment.has_group_category?).to be_truthy
    assignment.group_category = nil
    expect(assignment.has_group_category?).to be_falsey
  end

  context "generate comments from submissions" do
    def create_and_submit
      setup_assignment_without_submission

      @attachment = @user.attachments.new filename: "homework.doc"
      @attachment.content_type = "foo/bar"
      @attachment.size = 10
      @attachment.save!

      @submission = @assignment.submit_homework @user, submission_type: :online_upload, attachments: [@attachment]
    end

    it "infer_comment_context_from_filenames" do
      create_and_submit
      ignore_file = "/tmp/._why_macos_why.txt"
      @assignment.instance_variable_set :@ignored_files, []
      expect(@assignment.send(:infer_comment_context_from_filename, ignore_file)).to be_nil
      expect(@assignment.instance_variable_get(:@ignored_files)).to eq [ignore_file]

      filename = [@user.last_name_first, @user.id, @attachment.id, @attachment.display_name].join("_")

      expect(@assignment.send(:infer_comment_context_from_filename, filename)).to eq({
                                                                                       user: @user,
                                                                                       submission: @submission,
                                                                                       filename:,
                                                                                       display_name: @attachment.display_name
                                                                                     })
      expect(@assignment.instance_variable_get(:@ignored_files)).to eq [ignore_file]
    end

    it "matches an upload using a submission alias" do
      create_and_submit

      filename = ["LATE", "anon", @submission.anonymous_id, @attachment.id, @attachment.display_name].join("_")

      expect(@assignment.send(:infer_comment_context_from_filename, filename)).to eq({
                                                                                       user: @user,
                                                                                       submission: @submission,
                                                                                       filename:,
                                                                                       display_name: @attachment.display_name
                                                                                     })
    end

    it "ignores when assignment.id does not belog to the user" do
      create_and_submit
      false_attachment = @attachment
      student_in_course(active_all: true, user_name: "other user")
      create_and_submit
      ignore_file = [@user.last_name_first, @user.id, false_attachment.id, @attachment.display_name].join("_")
      @assignment.instance_variable_set :@ignored_files, []
      expect(@assignment.send(:infer_comment_context_from_filename, ignore_file)).to be_nil
      expect(@assignment.instance_variable_get(:@ignored_files)).to eq [ignore_file]
    end
  end

  context "attribute freezing" do
    before :once do
      @asmnt = @course.assignments.create!(title: "lock locky")
      @att_map = { "lock_at" => "yes",
                   "assignment_group" => "no",
                   "title" => "no",
                   "assignment_group_id" => "no",
                   "submission_types" => "yes",
                   "points_possible" => "yes",
                   "description" => "yes",
                   "grading_type" => "yes" }
    end

    def stub_plugin
      allow(PluginSetting).to receive(:settings_for_plugin).and_return(@att_map)
    end

    it "is not frozen if not copied" do
      stub_plugin
      @asmnt.freeze_on_copy = true
      expect(@asmnt.frozen?).to be false
      @att_map.each_key { |att| expect(@asmnt.att_frozen?(att)).to be false }
    end

    it "is not frozen if copied but not frozen set" do
      stub_plugin
      @asmnt.copied = true
      expect(@asmnt.frozen?).to be false
      @att_map.each_key { |att| expect(@asmnt.att_frozen?(att)).to be false }
    end

    it "is not frozen if plugin not enabled" do
      @asmnt.copied = true
      @asmnt.freeze_on_copy = true
      expect(@asmnt.frozen?).to be false
      @att_map.each_key { |att| expect(@asmnt.att_frozen?(att)).to be false }
    end

    context "assignments are frozen" do
      before :once do
        @admin = account_admin_user
        teacher_in_course(course: @course)
      end

      before do
        stub_plugin
        @asmnt.copied = true
        @asmnt.freeze_on_copy = true
      end

      it "is frozen" do
        expect(@asmnt.frozen?).to be true
      end

      it "flags specific attributes as frozen for no user" do
        @att_map.each_pair do |att, setting|
          expect(@asmnt.att_frozen?(att)).to eq(setting == "yes")
        end
      end

      it "flags specific attributes as frozen for teacher" do
        @att_map.each_pair do |att, setting|
          expect(@asmnt.att_frozen?(att, @teacher)).to eq(setting == "yes")
        end
      end

      it "does not flag attributes as frozen for admin" do
        @att_map.each_key do |att|
          expect(@asmnt.att_frozen?(att, @admin)).to be false
        end
      end

      it "is frozen for nil user" do
        expect(@asmnt.frozen_for_user?(nil)).to be true
      end

      it "is not frozen for admin" do
        expect(@asmnt.frozen_for_user?(@admin)).to be false
      end

      it "does not validate if saving without user" do
        @asmnt.description = "new description"
        @asmnt.save
        expect(@asmnt.valid?).to be false
        expect(@asmnt.errors["description"]).to eq ["You don't have permission to edit the locked attribute description"]
      end

      it "allows teacher to edit unlocked attributes" do
        @asmnt.title = "new title"
        @asmnt.updating_user = @teacher
        @asmnt.save!

        @asmnt.reload
        expect(@asmnt.title).to eq "new title"
      end

      it "does not allow teacher to edit locked attributes" do
        @asmnt.description = "new description"
        @asmnt.updating_user = @teacher
        @asmnt.save

        expect(@asmnt.valid?).to be false
        expect(@asmnt.errors["description"]).to eq ["You don't have permission to edit the locked attribute description"]

        @asmnt.reload
        expect(@asmnt.description).not_to eq "new title"
      end

      it "allows admin to edit unlocked attributes" do
        @asmnt.description = "new description"
        @asmnt.updating_user = @admin
        @asmnt.save!

        @asmnt.reload
        expect(@asmnt.description).to eq "new description"
      end
    end
  end

  context "not_locked scope" do
    before :once do
      assignment_quiz([], course: @course, user: @user)
      # Setup default values for tests (leave unsaved for easy changes)
      @quiz.unlock_at = nil
      @quiz.lock_at = nil
      @quiz.due_at = 2.days.from_now
    end

    before do
      user_session(@user)
    end

    it "includes assignments with no locks" do
      @quiz.save!
      list = Assignment.not_locked.to_a
      expect(list.size).to be 1
      expect(list.first.title).to eql "Test Quiz"
    end

    it "includes assignments with unlock_at in the past" do
      @quiz.unlock_at = 1.day.ago
      @quiz.save!
      list = Assignment.not_locked.to_a
      expect(list.size).to be 1
      expect(list.first.title).to eql "Test Quiz"
    end

    it "includes assignments where lock_at is future" do
      @quiz.lock_at = 3.days.from_now
      @quiz.save!
      list = Assignment.not_locked.to_a
      expect(list.size).to be 1
      expect(list.first.title).to eql "Test Quiz"
    end

    it "includes assignments where unlock_at is in the past and lock_at is future" do
      @quiz.unlock_at = 1.day.ago
      @quiz.due_at = 1.hour.ago
      @quiz.lock_at = 1.day.from_now
      @quiz.save!
      list = Assignment.not_locked.to_a
      expect(list.size).to be 1
      expect(list.first.title).to eql "Test Quiz"
    end

    it "does not include assignments where unlock_at is in future" do
      @quiz.unlock_at = 1.day.from_now
      @quiz.save!
      expect(Assignment.not_locked.count).to be 0
    end

    it "does not include assignments where lock_at is in past" do
      @quiz.lock_at = 1.hour.ago
      @quiz.due_at = 1.day.ago
      @quiz.save!
      expect(Assignment.not_locked.count).to be 0
    end
  end

  context "due_between_with_overrides" do
    before :once do
      @assignment = @course.assignments.create!(title: "assignment", due_at: Time.zone.now)
      @overridden_assignment = @course.assignments.create!(title: "overridden_assignment", due_at: Time.zone.now)

      @overridden_assignment.assignment_overrides.create!(set: @course.default_section)
    end

    before do
      @results = @course.assignments.due_between_with_overrides(1.day.ago, 1.day.from_now)
    end

    it "returns assignments between the given dates" do
      expect(@results).to include(@assignment)
    end

    it "returns overridden assignments that are due between the given dates" do
      expect(@results).to include(@overridden_assignment)
    end
  end

  context "destroy" do
    before :once do
      assignment_model
    end

    it "raises an error on validation error" do
      assignment = Assignment.new
      expect { assignment.destroy }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "refreshes the course participation counts" do
      expect_any_instance_of(Progress).to receive(:process_job)
        .with(@assignment.context,
              :refresh_content_participation_counts,
              singleton: "refresh_content_participation_counts:#{@assignment.context.global_id}")
      @assignment.destroy
    end

    it "destroys associated comment bank items" do
      assignment = @course.assignments.create!(title: "Test Assignment")
      user = User.create!(name: "Test User")
      @course.enroll_teacher(user)
      comment_bank_item = CommentBankItem.create!(
        course: @course,
        user:,
        assignment:,
        comment: "Test comment"
      )

      expect(comment_bank_item.reload.workflow_state).to eq "active"
      assignment.destroy
      expect(comment_bank_item.reload.workflow_state).to eq "deleted"
    end
  end

  describe "#too_many_qs_versions" do
    it "returns if there are too many versions to load at once" do
      quiz_with_graded_submission [], course: @course, user: @student
      submissions = @quiz.assignment.submissions

      stub_const("AbstractAssignment::QUIZ_SUBMISSION_VERSIONS_LIMIT", 3)
      @quiz_submission.versions.create!
      expect(@quiz.assignment.too_many_qs_versions?(submissions)).to be_falsey

      2.times { @quiz_submission.versions.create! }
      expect(@quiz.reload.assignment.too_many_qs_versions?(submissions)).to be_truthy
    end
  end

  describe "#quiz_submission_versions" do
    it "finds quiz submission versions for submissions" do
      quiz_with_graded_submission([], { course: @course, user: @student })
      @quiz.save!

      assignment  = @quiz.assignment
      submissions = assignment.submissions
      too_many    = assignment.too_many_qs_versions?(submissions)

      versions = assignment.quiz_submission_versions(submissions, too_many)

      expect(versions[@quiz_submission.id].size).to eq 1
    end
  end

  describe "update_student_submissions" do
    context "grade change events" do
      before(:once) do
        @assignment = @course.assignments.create!
        @assignment.grade_student(@student, grade: 5, grader: @teacher)
        @assistant = User.create!
        @course.enroll_ta(@assistant, enrollment_state: "active")
      end

      it "triggers a grade change event with the grader_id as the updating_user" do
        expect(Auditors::GradeChange).to receive(:record).once do |args|
          expect(args.fetch(:submission).grader_id).to eq @assistant.id
        end
        @assignment.update_student_submissions(@assistant)
      end

      it "triggers a grade change event using the grader_id on the submission if no updating_user is present" do
        expect(Auditors::GradeChange).to receive(:record).once do |args|
          expect(args.fetch(:submission).grader_id).to eq @teacher.id
        end

        @assignment.update_student_submissions(nil)
      end
    end

    context "pass/fail assignments" do
      before :once do
        @student1, @student2 = create_users_in_course(@course, 2, return_type: :record)
        @assignment = @course.assignments.create! grading_type: "pass_fail",
                                                  points_possible: 5
        @sub1 = @assignment.grade_student(@student1, grade: "complete", grader: @teacher).first
        @sub2 = @assignment.grade_student(@student2, grade: "incomplete", grader: @teacher).first
      end

      it "saves a version when changing grades" do
        @assignment.update_attribute :points_possible, 10
        expect(@sub1.reload.version_number).to eq 2
      end

      it "works for pass/fail assignments" do
        @assignment.update_attribute :points_possible, 10
        expect(@sub1.reload.grade).to eq "complete"
        expect(@sub2.reload.grade).to eq "incomplete"
      end

      it "works for pass/fail assignments with 0 points possible" do
        @assignment.update_attribute :points_possible, 0
        expect(@sub1.reload.grade).to eq "complete"
        expect(@sub2.reload.grade).to eq "incomplete"
      end
    end

    context "pass/fail assignments with initial 0 points possible" do
      before :once do
        setup_assignment_without_submission
        @assignment.grading_type = "pass_fail"
        @assignment.points_possible = 0.0
        @assignment.save
      end

      let(:submission) { @assignment.submissions.first }

      it "preserves pass/fail grade when changing from 0 to positive points possible" do
        @assignment.grade_student(@user, grade: "pass", grader: @teacher)
        @assignment.points_possible = 1.0
        @assignment.update_student_submissions(@teacher)

        submission.reload
        expect(submission.grade).to eql("complete")
      end

      it "changes the score of 'complete' pass/fail submissions to match the assignment's possible points" do
        @assignment.grade_student(@user, grade: "pass", grader: @teacher)
        @assignment.points_possible = 3.0
        @assignment.update_student_submissions(@teacher)

        submission.reload
        expect(submission.score).to be(3.0)
      end

      it "does not change the score of 'incomplete' pass/fail submissions if assignment points possible has changed" do
        @assignment.grade_student(@user, grade: "fail", grader: @teacher)
        @assignment.points_possible = 2.0
        @assignment.update_student_submissions(@teacher)

        submission.reload
        expect(submission.score).to be(0.0)
      end
    end
  end

  describe "#graded_count" do
    before :once do
      setup_assignment_without_submission
      @assignment.grade_student(@user, grade: 1, grader: @teacher)
    end

    it "counts the submissions that have been graded" do
      expect(@assignment.graded_count).to eq 1
    end

    it "returns the cached value if present" do
      @assignment = Assignment.select("assignments.*, 50 AS graded_count").where(id: @assignment).first
      expect(@assignment.graded_count).to eq 50
    end
  end

  describe "#submitted_count" do
    before :once do
      setup_assignment_without_submission
      @assignment.grade_student(@user, grade: 1, grader: @teacher)
      @assignment.submissions.first.update_attribute(:submission_type, "online_url")
    end

    it "counts the submissions that have submission types" do
      expect(@assignment.submitted_count).to eq 1
    end

    it "returns the cached value if present" do
      @assignment = Assignment.select("assignments.*, 50 AS submitted_count").where(id: @assignment).first
      expect(@assignment.submitted_count).to eq 50
    end
  end

  describe "linking overrides with quizzes" do
    let_once(:assignment) { assignment_model(course: @course, due_at: 5.days.from_now).reload }
    let_once(:override) { assignment_override_model(assignment:) }

    before :once do
      override.override_due_at(7.days.from_now)
      override.save!

      @override_student = override.assignment_override_students.build
      @override_student.user = @student
      @override_student.save!
    end

    context "before the assignment has a quiz" do
      context "override" do
        it "has a nil quiz" do
          expect(override.quiz).to be_nil
        end

        it "has an assignment" do
          expect(override.assignment).to eq assignment
        end
      end

      context "override student" do
        it "has a nil quiz" do
          expect(@override_student.quiz).to be_nil
        end

        it "has an assignment" do
          expect(@override_student.assignment).to eq assignment
        end
      end
    end

    context "once the assignment changes to a quiz submission" do
      before :once do
        assignment.submission_types = "online_quiz"
        assignment.save
        assignment.reload
        override.reload
        @override_student.reload
      end

      it "has a quiz" do
        expect(assignment.quiz).to be_present
      end

      context "override" do
        it "has an assignment" do
          expect(override.assignment).to eq assignment
        end

        it "has the assignment's quiz" do
          expect(override.quiz).to eq assignment.quiz
        end
      end

      context "override student" do
        it "has an assignment" do
          expect(@override_student.assignment).to eq assignment
        end

        it "has the assignment's quiz" do
          expect(@override_student.quiz).to eq assignment.quiz
        end
      end
    end
  end

  describe "updating cached due dates" do
    before :once do
      @assignment = assignment_model(course: @course)
      @assignment.due_at = 2.weeks.from_now
      @assignment.save
    end

    it "triggers when assignment is created" do
      new_assignment = @course.assignments.build
      expect(SubmissionLifecycleManager).to receive(:recompute).with(new_assignment, hash_including(update_grades: true))
      new_assignment.save
    end

    it "triggers when due_at changes" do
      expect(SubmissionLifecycleManager).to receive(:recompute).with(@assignment, hash_including(update_grades: true))
      @assignment.due_at = 1.week.from_now
      @assignment.save
    end

    it "triggers when due_at changes to nil" do
      expect(SubmissionLifecycleManager).to receive(:recompute).with(@assignment, hash_including(update_grades: true))
      @assignment.due_at = nil
      @assignment.save
    end

    it "triggers when assignment deleted" do
      expect(SubmissionLifecycleManager).to receive(:recompute).with(@assignment, hash_including(update_grades: true))
      @assignment.destroy
    end

    it "does not trigger when nothing changed" do
      expect(SubmissionLifecycleManager).not_to receive(:recompute)
      @assignment.save
    end
  end

  describe "#title_slug" do
    before :once do
      @assignment = assignment_model(course: @course)
    end

    let(:errors) do
      @assignment.valid?
      @assignment.errors
    end

    it "hards truncate at 30 characters" do
      @assignment.title = "a" * 31
      expect(@assignment.title.length).to eq 31
      expect(@assignment.title_slug.length).to eq 30
      expect(@assignment.title).to match(/^#{@assignment.title_slug}/)
    end

    it "does not change the title" do
      title = "a" * 31
      @assignment.title = title
      expect(@assignment.title_slug).not_to eq @assignment.title
      expect(@assignment.title).to eq title
    end

    it "leaves short titles alone" do
      @assignment.title = "short title"
      expect(@assignment.title_slug).to eq @assignment.title
    end

    it "does not allow titles over 255 char" do
      @assignment.title = "a" * 256
      expect(errors[:title]).not_to be_empty
    end
  end

  describe "title_with_id" do
    before :once do
      @assignment = assignment_model(course: @course)
    end

    it "formats the title and id of the assignment" do
      @assignment.title = "Assignment Title"
      expect(@assignment.title_with_id).to match("#{@assignment.title} (#{@assignment.id})")
    end
  end

  describe "title_and_id" do
    it "extracts the title and id of the assignment" do
      expect(Assignment.title_and_id("Assignment 1 (1)")).to eq(["Assignment 1", "1"])
    end
  end

  describe "allowed_extensions=" do
    it "accepts a string as input" do
      a = Assignment.new
      a.allowed_extensions = "doc,xls,txt"
      expect(a.allowed_extensions).to eq %w[doc xls txt]
    end

    it "accepts an array as input" do
      a = Assignment.new
      a.allowed_extensions = %w[doc xls txt]
      expect(a.allowed_extensions).to eq %w[doc xls txt]
    end

    it "sanitizes the string" do
      a = Assignment.new
      a.allowed_extensions = ".DOC, .XLS, .TXT"
      expect(a.allowed_extensions).to eq %w[doc xls txt]
    end

    it "sanitizes the array" do
      a = Assignment.new
      a.allowed_extensions = [".DOC", " .XLS", " .TXT"]
      expect(a.allowed_extensions).to eq %w[doc xls txt]
    end

    it "must not allow allowed_extensions longer than the maximum length" do
      a = Assignment.new(assignment_valid_attributes.merge({
                                                             course: @course,
                                                             allowed_extensions: ["docx", "pdf"] * 20
                                                           }))
      expect { a.save! }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe "generating comments from files" do
    let(:attachment_data) { { uploaded_data: stub_file_data("submissions.zip", "", "application/zip") } }

    before :once do
      @students = create_users_in_course(@course, 3, return_type: :record)

      @assignment = @course.assignments.create! name: "zip upload test",
                                                submission_types: %w[online_upload]
    end

    def zip_submissions
      zip = Attachment.new filename: "submissions.zip"
      zip.user = @teacher
      zip.workflow_state = "to_be_zipped"
      zip.context = @assignment
      zip.save!

      # add all submissions from the assignment to the zip file
      ContentZipper.process_attachment(zip, @teacher)
      raise "zip failed" if zip.workflow_state != "zipped"

      # return a tempfile for use in generating comments
      zip.open
    end

    def generate_comments(user, attachment_id = nil)
      tempfile = zip_submissions

      # create an uploaded file with the zipped submissions, as would be uploaded by the user
      uploaded_data = ActionDispatch::Http::UploadedFile.new(tempfile:, filename: "submissions.zip")

      @assignment.generate_comments_from_files_later(
        { uploaded_data: },
        user,
        attachment_id
      )

      # invoke the job that was created by the previous step
      expect_any_instance_of(ZipExtractor).to receive(:remove_extracted_files!)
      job = Delayed::Job.where(tag: "Assignment#generate_comments_from_files").order(:id).last
      job.invoke_job
    end

    it "works for individuals" do
      s1 = @students.first
      submit_homework(s1)

      generate_comments(@teacher)
      results = @assignment.submission_reupload_progress.results

      expect(results[:comments].map { |c| c[:submission][:user_id] }).to eq [s1.id]
      expect(results[:ignored_files]).to be_empty
    end

    it "accepts an optional attachment ID to fetch an existing attachment instead of generating a new one" do
      student = @students.first
      submit_homework(student)

      uploaded_data = ActionDispatch::Http::UploadedFile.new(tempfile: zip_submissions, filename: "submissions.zip")
      attachment = @teacher.attachments.create!(uploaded_data:)
      generate_comments(@teacher, attachment.id)
      submission = @assignment.submission_reupload_progress.results.dig(:comments, 0, :submission)
      expect(submission[:user_id]).to eq student.id
    end

    it "assigns an anonymous_id for each submission" do
      student = @students.first
      submit_homework(student)

      generate_comments(@teacher)
      submission = @assignment.submission_reupload_progress.results.dig(:comments, 0, :submission)
      expect(submission).to have_key :anonymous_id
    end

    it "works for groups" do
      s1, s2 = @students

      gc = @course.group_categories.create! name: "Homework Groups"
      @assignment.update group_category_id: gc.id,
                         grade_group_students_individually: false
      g1, _g2 = Array.new(2) { |i| gc.groups.create! name: "Group #{i}", context: @course }
      g1.add_user(s1)
      g1.add_user(s2)

      submit_homework(s1)

      generate_comments(@teacher)
      results = @assignment.submission_reupload_progress.results
      submission_user_ids = results[:comments].map { |c| c[:submission][:user_id] }

      expect(submission_user_ids.sort).to eq [s1.id, s2.id]
    end

    it "works for groups that has number on the name" do
      s1, s2 = @students

      gc = @course.group_categories.create! name: "12345 Groups"
      @assignment.update group_category_id: gc.id,
                         grade_group_students_individually: false
      g1, _g2 = Array.new(2) { |i| gc.groups.create! name: "12345#{i}", context: @course }

      g1.add_user(s1)
      g1.add_user(s2)

      submit_homework(s1)

      generate_comments(@teacher)

      results = @assignment.submission_reupload_progress.results
      submission_user_ids = results[:comments].map { |c| c[:submission][:user_id] }

      expect(submission_user_ids.sort).to eq [s1.id, s2.id]
    end

    it "works with groups that has number more than 2 strings separated by underscore" do
      s1, s2 = @students

      gc = @course.group_categories.create! name: "12345 Groups"
      @assignment.update group_category_id: gc.id,
                         grade_group_students_individually: false
      g1, _g2 = Array.new(2) { |i| gc.groups.create! name: "#{i}_group_1234_#{i}", context: @course }

      g1.add_user(s1)
      g1.add_user(s2)

      submit_homework(s1)

      generate_comments(@teacher)

      results = @assignment.submission_reupload_progress.results
      submission_user_ids = results[:comments].map { |c| c[:submission][:user_id] }

      expect(submission_user_ids.sort).to eq [s1.id, s2.id]
    end

    it "works with groups that has number on the name and underscore" do
      s1, s2 = @students

      gc = @course.group_categories.create! name: "12345 Groups"
      @assignment.update group_category_id: gc.id,
                         grade_group_students_individually: false
      g1, _g2 = Array.new(2) { |i| gc.groups.create! name: "eval123group_12345#{i}", context: @course }

      g1.add_user(s1)
      g1.add_user(s2)

      submit_homework(s1)

      generate_comments(@teacher)
      results = @assignment.submission_reupload_progress.results
      submission_user_ids = results[:comments].map { |c| c[:submission][:user_id] }

      expect(submission_user_ids.sort).to eq [s1.id, s2.id]
    end

    it "works when the group name is numbers only with one or more spaces" do
      s1, s2 = @students

      gc = @course.group_categories.create! name: "12345 Groups"
      @assignment.update group_category_id: gc.id,
                         grade_group_students_individually: false

      g1 = gc.groups.create!(name: "1 2", context: @course)
      g1.add_user(s1)
      g1.add_user(s2)

      submit_homework(s1)

      generate_comments(@teacher)
      results = @assignment.submission_reupload_progress.results
      submission_user_ids = results[:comments].map { |c| c[:submission][:user_id] }

      expect(submission_user_ids.sort).to eq [s1.id, s2.id]
    end

    it "works when there's a group name that matches the end of a student's ID" do
      s1, s2 = @students

      gc = @course.group_categories.create! name: "12345 Groups"
      @assignment.update group_category_id: gc.id,
                         grade_group_students_individually: false

      g1 = gc.groups.create!(name: "012345", context: @course)
      gc.groups.create!(name: s1.id.to_s.last, context: @course)
      g1.add_user(s1)
      g1.add_user(s2)

      submit_homework(s1)

      generate_comments(@teacher)
      results = @assignment.submission_reupload_progress.results
      submission_user_ids = results[:comments].map { |c| c[:submission][:user_id] }

      expect(submission_user_ids.sort).to eq [s1.id, s2.id]
    end

    describe "newly-created comments" do
      before do
        @assignment = @course.assignments.create!(name: "Mute Comment Test", submission_types: %w[online_upload])
      end

      let(:added_comment) { @assignment.submission_for_student(@student).submission_comments.last }

      context "for a manually-posted assignment" do
        before do
          @assignment.post_policy.update!(post_manually: true)
        end

        it "hides new comments if the submission is not posted" do
          submit_homework(@student)
          generate_comments(@user)
          expect(added_comment).to be_hidden
        end

        it "shows new comments if the submission is posted" do
          submit_homework(@student)
          @assignment.post_submissions

          generate_comments(@user)
          expect(added_comment).not_to be_hidden
        end
      end

      context "for a automatically-posted assignment" do
        it "shows new comments if the submission is posted" do
          submit_homework(@student)
          @assignment.post_submissions

          generate_comments(@user)
          expect(added_comment).not_to be_hidden
        end

        it "hides new comments if the submission is graded but not posted" do
          submit_homework(@student)
          @assignment.grade_student(@student, grade: 1, grader: @teacher)
          @assignment.hide_submissions

          generate_comments(@user)
          expect(added_comment).to be_hidden
        end

        it "shows new comments if the submission is neither graded nor posted" do
          submit_homework(@student)

          generate_comments(@user)
          expect(added_comment).not_to be_hidden
        end
      end
    end
  end

  describe "#restore" do
    it "restores to unpublished if draft state w/ no submissions" do
      assignment_model course: @course
      @a.destroy
      @a.restore
      expect(@a.reload).to be_unpublished
    end

    it "restores to published if draft state w/ submissions" do
      setup_assignment_with_homework
      @assignment.destroy
      @assignment.restore
      expect(@assignment.reload).to be_published
    end

    it "refreshes the course participation counts" do
      assignment = assignment_model(course: @course)
      assignment.destroy
      expect_any_instance_of(Progress).to receive(:process_job)
        .with(assignment.context,
              :refresh_content_participation_counts,
              singleton: "refresh_content_participation_counts:#{assignment.context.global_id}")
        .once
      assignment.restore
    end

    it "restores associated comment bank items" do
      assignment = @course.assignments.create!(title: "Test Assignment")
      user = User.create!(name: "Test User")
      @course.enroll_teacher(user)
      comment_bank_item = CommentBankItem.create!(
        course: @course,
        user:,
        assignment:,
        comment: "Test comment"
      )

      assignment.destroy
      expect(comment_bank_item.reload.workflow_state).to eq "deleted"

      assignment.restore
      expect(comment_bank_item.reload.workflow_state).to eq "active"
    end
  end

  describe "#readable_submission_type" do
    it "works for on paper assignments" do
      assignment_model(submission_types: "on_paper", course: @course)
      expect(@assignment.readable_submission_types).to eq "on paper"
    end
  end

  describe "#update_grading_period_grades with no grading periods" do
    before :once do
      assignment_model(course: @course)
    end

    it "does not update grades when due_at changes" do
      expect(@assignment.context).not_to receive(:recompute_student_scores)
      @assignment.due_at = 6.months.ago
      @assignment.save!
    end
  end

  describe "#update_grading_period_grades" do
    before :once do
      assignment_model(course: @course)
      @grading_period_group = @course.root_account.grading_period_groups.create!(title: "Example Group")
      @grading_period_group.enrollment_terms << @course.enrollment_term
      @grading_period_group.grading_periods.create!(
        title: "GP1",
        start_date: 9.months.ago,
        end_date: 5.months.ago
      )
      @grading_period_group.grading_periods.create!(
        title: "GP2",
        start_date: 4.months.ago,
        end_date: 2.months.from_now
      )
      @course.enrollment_term.save!
      @assignment.reload
    end

    it "updates grades when due_at changes to a grading period" do
      expect(@assignment.context).to receive(:recompute_student_scores).twice
      @assignment.due_at = 6.months.ago
      @assignment.save!
    end

    it "updates grades twice when due_at changes to another grading period" do
      @assignment.due_at = 1.month.ago
      @assignment.save!
      expect(@assignment.context).to receive(:recompute_student_scores).twice
      @assignment.due_at = 6.months.ago
      @assignment.save!
    end

    it "does not update grades if grading period did not change" do
      @assignment.due_at = 1.month.ago
      @assignment.save!
      expect(@assignment.context).not_to receive(:recompute_student_scores)
      @assignment.due_at = 2.months.ago
      @assignment.save!
    end
  end

  describe "#update_submissions_and_grades_if_details_changed" do
    before :once do
      @assignment = @course.assignments.create! grading_type: "points", points_possible: 5
      student1, student2 = create_users_in_course(@course, 2, return_type: :record)
      @assignment.grade_student(student1, grade: 3, grader: @teacher).first
      @assignment.grade_student(student2, grade: 2, grader: @teacher).first
    end

    it "updates grades if points_possible changes" do
      expect(@assignment.context).to receive(:recompute_student_scores).once
      @assignment.points_possible = 3
      @assignment.save!
    end

    it "updates grades if workflow_state changes" do
      expect(@assignment.context).to receive(:recompute_student_scores).once
      @assignment.unpublish
    end

    it "updates when omit_from_final_grade changes" do
      expect(@assignment.context).to receive(:recompute_student_scores).once
      @assignment.update_attribute :omit_from_final_grade, true
    end

    it "updates when grading_type changes" do
      expect(@assignment.context).to receive(:recompute_student_scores).once
      @assignment.update_attribute :grading_type, "percent"
    end

    it "does not update grades otherwise" do
      expect(@assignment.context).not_to receive(:recompute_student_scores)
      @assignment.title = "hi"
      @assignment.due_at = 1.hour.ago
      @assignment.description = "blah"
      @assignment.save!
    end
  end

  describe "#add_submission_comment" do
    let(:assignment) { assignment_model(course: @course) }

    it "raises an error if original_student is nil" do
      expect do
        assignment.add_submission_comment(nil)
      end.to raise_error "Student Required"
    end

    context "when the student is not in a group" do
      let!(:associate_student_and_submission) do
        assignment.submissions.find_by user: @student
      end
      let(:update_submission_response) do
        assignment.add_submission_comment(@student, comment: "WAT?")
      end

      it "returns an Array" do
        expect(update_submission_response.class).to eq Array
      end

      it "returns a collection of submission comments" do
        expect(update_submission_response.first.class).to eq SubmissionComment
      end
    end

    context "when the student is in a group" do
      let!(:create_a_group_with_a_submitted_assignment) do
        setup_assignment_with_group
        @assignment.submit_homework(
          @u1,
          submission_type: "online_text_entry",
          body: "Some text for you"
        )
      end

      context "when a comment is submitted" do
        let(:update_assignment_with_comment) do
          @assignment.add_submission_comment(
            @u2,
            comment: "WAT?",
            group_comment: true,
            user_id: @course.teachers.first.id
          )
        end

        it "returns an Array" do
          expect(update_assignment_with_comment).to be_an_instance_of Array
        end

        it "creates a comment for each student in the group" do
          expect do
            update_assignment_with_comment
          end.to change { SubmissionComment.count }.by(@u1.groups.first.users.count)
        end

        it "creates comments with the same group_comment_id" do
          comments = update_assignment_with_comment
          expect(comments.first.group_comment_id).to eq comments.last.group_comment_id
        end
      end

      context "when a comment is not submitted" do
        it "returns an Array" do
          expect(@assignment.add_submission_comment(@u2).class).to eq Array
        end
      end
    end
  end

  describe "#in_closed_grading_period?" do
    subject(:assignment) { @course.assignments.create! }

    context "when there are no grading periods" do
      it { is_expected.not_to be_in_closed_grading_period }
    end

    context "when there is a past and current grading period" do
      before(:once) do
        @old, @current = create_grading_periods_for(@course, grading_periods: [:old, :current])
      end

      context "when there are no submissions in a closed grading period" do
        it { is_expected.not_to be_in_closed_grading_period }
      end

      context "when there are at least one submission in a closed grading period" do
        before { assignment.update!(due_at: 3.months.ago) }

        it { is_expected.to be_in_closed_grading_period }

        context "when a grading period is deleted for a submission" do
          before { @old.grading_period_group.destroy }

          it { is_expected.not_to be_in_closed_grading_period }
        end
      end

      context "when a single submission is in a closed grading period via overrides" do
        let(:user) { student_in_course(active_all: true, user_name: "another student").user }

        before { create_adhoc_override_for_assignment(assignment, user, due_at: 3.months.ago) }

        it { is_expected.to be_in_closed_grading_period }
      end

      context "when there is a soft deleted closed grading period pointed at by concluded submissions" do
        before do
          # We need to set up a situation where a submission owned by
          # a concluded enrollment points at a soft deleted grading
          # period that would be considered closed.
          student_enrollment = student_in_course(course: assignment.context, active_all: true, user_name: "another student")
          current_dup = @current.dup
          assignment.update(due_at: 45.days.ago(Time.zone.now))
          @current.update!(end_date: 1.month.ago(Time.zone.now))
          student_enrollment.conclude
          @current.destroy!
          current_dup.save!
        end

        context "without preloaded submissions" do
          it { is_expected.not_to be_in_closed_grading_period }
        end

        context "with preloaded submissions" do
          before { assignment.submissions.load }

          it { is_expected.not_to be_in_closed_grading_period }
        end
      end

      context "when the only submissions in a closed grading period belong to non-active students" do
        let(:course) { assignment.course }
        let(:active_enrollment) { @initial_student.student_enrollments.find_by(course:) }
        let(:completed_enrollment) { course.enroll_student(User.create!, workflow_state: "active") }
        let(:inactive_enrollment) { course.enroll_student(User.create!, workflow_state: "active") }

        before do
          assignment.update!(due_at: 1.day.after(@current.start_date))
          create_adhoc_override_for_assignment(
            assignment,
            completed_enrollment.user,
            due_at: 1.day.after(@old.start_date)
          )
          completed_enrollment.conclude

          create_adhoc_override_for_assignment(
            assignment,
            inactive_enrollment.user,
            due_at: 1.day.after(@old.start_date)
          )
          inactive_enrollment.deactivate

          SubmissionLifecycleManager.recompute_course(course, run_immediately: true)
        end

        context "without preloaded submissions" do
          it { is_expected.not_to be_in_closed_grading_period }
        end

        context "with preloaded submission" do
          before { assignment.submissions.load }

          it { is_expected.not_to be_in_closed_grading_period }
        end
      end
    end
  end

  describe "#enrollment_active_for_assignment?" do
    before do
      @assignment = @course.assignments.create!
      @sec1 = @course.course_sections.create!(name: "section 1")
      @sec2 = @course.course_sections.create!(name: "section 2")
      @sec3 = @course.course_sections.create!(name: "section 3")

      @student = student_in_course(course: @course, active_all: true, user_name: "student").user
      @course.enroll_student(@student, enrollment_state: "active", section: @sec1, allow_multiple_enrollments: true)
      concluded_enrollment = @course.enroll_student(@student, enrollment_state: "active", section: @sec2, allow_multiple_enrollments: true)
      deleted_enrollment = @course.enroll_student(@student, enrollment_state: "active", section: @sec3, allow_multiple_enrollments: true)

      concluded_enrollment.conclude
      deleted_enrollment.destroy
    end

    it "returns true if there are no module or assignment overrides" do
      expect(@assignment.enrollment_active_for_assignment?(@student)).to be_truthy
    end

    it "returns false if the student has no active enrollments" do
      student2 = student_in_course(course: @course, active_all: true, user_name: "student 2").user
      deleted_enrollment = @course.enroll_student(student2, enrollment_state: "active", section: @sec2)
      deleted_enrollment.destroy

      expect(@assignment.enrollment_active_for_assignment?(student2)).to be_falsey
    end

    it "returns true if the assignment has a Course override" do
      create_course_override_for_assignment(@assignment)
      expect(@assignment.enrollment_active_for_assignment?(@student)).to be_truthy
    end

    it "returns true if the assignment has an ADHOC override that applies to the student" do
      create_adhoc_override_for_assignment(@assignment, @student)
      @assignment.update!(only_visible_to_overrides: true)
      expect(@assignment.enrollment_active_for_assignment?(@student)).to be_truthy
    end

    it "returns true if the assignment has a Group override that applies to the student" do
      group_category(context: @course, name: "group category 1")
      group_assignment = @course.assignments.create!(group_category: @group_category)
      group = @group_category.groups.create!(context: @course)
      group.add_user(@student, "accepted")
      create_group_override_for_assignment(group_assignment, { user: @student, group: })
      @assignment.update!(only_visible_to_overrides: true)
      expect(@assignment.enrollment_active_for_assignment?(@student)).to be_truthy
    end

    it "returns true if the assignment has a CourseSection override for a section the student has an active enrollment in" do
      create_section_override_for_assignment(@assignment, course_section: @sec1)
      create_section_override_for_assignment(@assignment, course_section: @sec2)
      @assignment.update!(only_visible_to_overrides: true)
      expect(@assignment.enrollment_active_for_assignment?(@student)).to be_truthy
    end

    it "returns false if the assignment is assigned to a CourseSection the student is concluded in" do
      create_section_override_for_assignment(@assignment, course_section: @sec2)
      @assignment.update!(only_visible_to_overrides: true)
      expect(@assignment.enrollment_active_for_assignment?(@student)).to be_falsey
    end

    it "does not evaluate deleted overrides" do
      student1 = @student
      student2 = student_in_course(course: @course, active_all: true, user_name: "student 2").user
      override = create_adhoc_override_for_assignment(@assignment, student2)
      @assignment.update!(only_visible_to_overrides: true)
      # Assignment is not assigned to student1 because of active ADHOC override for student2
      expect(@assignment.enrollment_active_for_assignment?(student1)).to be_falsey
      override.destroy!
      # Assignment is assigned to student1 because the override was deleted
      expect(@assignment.enrollment_active_for_assignment?(student1)).to be_truthy
    end

    it "returns true if there is an ADHOC and Everyone Else assignment override" do
      student1 = @student
      student2 = student_in_course(course: @course, active_all: true, user_name: "student 2").user
      create_adhoc_override_for_assignment(@assignment, student2)
      # Include everyone else
      @assignment.update!(only_visible_to_overrides: false)
      expect(@assignment.enrollment_active_for_assignment?(student1)).to be_truthy
    end
  end

  describe "basic validation" do
    describe "possible points" do
      it "does not allow a negative value" do
        assignment = Assignment.new(points_possible: -1)
        assignment.valid?
        expect(assignment.errors.include?(:points_possible)).to be_truthy
      end

      it "does not allow a 1000000000 value" do
        assignment = Assignment.new(points_possible: 1_000_000_000)
        expect(assignment).not_to be_valid
        expect(assignment.errors.include?(:points_possible)).to be_truthy
      end

      it "allows a nil value" do
        assignment = Assignment.new(points_possible: nil)
        assignment.valid?
        expect(assignment.errors.include?(:points_possible)).to be_falsey
      end

      it "allows a 0 value" do
        assignment = Assignment.new(points_possible: 0)
        assignment.valid?
        expect(assignment.errors.include?(:points_possible)).to be_falsey
      end

      it "allows a positive value" do
        assignment = Assignment.new(points_possible: 13)
        assignment.valid?
        expect(assignment.errors.include?(:points_possible)).to be_falsey
      end

      it "does not attempt validation unless points_possible has changed" do
        assignment = Assignment.new(points_possible: -13)
        allow(assignment).to receive(:points_possible_changed?).and_return(false)
        assignment.valid?
        expect(assignment.errors.include?(:points_possible)).to be_falsey
      end
    end
  end

  describe "#ensure_points_possible!" do
    subject do
      assignment.ensure_points_possible!
      assignment.points_possible
    end

    let(:grading_type) { "points" }
    let(:points_possible) { nil }

    let(:assignment) do
      Assignment.create!(
        course: @course,
        name: "Subject",
        points_possible:,
        grading_type:
      )
    end

    context "when 'points_possible' already is present" do
      let(:points_possible) { 15.2 }

      it "does not modify the points possible" do
        expect(subject).to eq points_possible
      end
    end

    context "when 'points_possible' is blank" do
      shared_examples_for "pointed assignments" do
        it { is_expected.to eq 0.0 }
      end

      shared_examples_for "exports of non-pointed assignments" do
        it { is_expected.to be_nil }
      end

      context "and 'grading_type' is 'points'" do
        let(:grading_type) { "points" }

        it_behaves_like "pointed assignments"
      end

      context "and 'grading_type' is 'percent'" do
        let(:grading_type) { "percent" }

        it_behaves_like "pointed assignments"
      end

      context "and 'grading_type' is 'letter_grade'" do
        let(:grading_type) { "letter_grade" }

        it_behaves_like "pointed assignments"
      end

      context "and 'grading_type' is 'gpa_scale'" do
        let(:grading_type) { "gpa_scale" }

        it_behaves_like "pointed assignments"
      end

      context "and 'grading_type' is 'pass_fail'" do
        let(:grading_type) { "pass_fail" }

        it_behaves_like "exports of non-pointed assignments"
      end

      context "and 'grading_type' is 'not_graded'" do
        let(:grading_type) { "not_graded" }

        it_behaves_like "exports of non-pointed assignments"
      end
    end
  end

  describe "#a2_enabled?" do
    before do
      allow(@course).to receive(:feature_enabled?) { false }
      allow(@course).to receive(:feature_enabled?).with(:assignments_2_student) { true }
    end

    let(:assignment) do
      @course.assignments.create!(assignment_valid_attributes)
    end

    it "returns false if the assignment_2_student flag is not enabled" do
      allow(@course).to receive(:feature_enabled?).with(:assignments_2_student) { false }
      assignment.submission_types = "online_text_entry"

      expect(assignment).not_to be_a2_enabled
    end

    it "returns false for a quiz assignment" do
      assignment.build_quiz
      assignment.submission_types = "online_quiz"
      expect(assignment).not_to be_a2_enabled
    end
    [
      "online_text_entry",
      "online_upload",
      "online_url",
      "on_paper",
      "none",
      "not_graded",
      ""
    ].each do |type|
      it "returns true if the assignment_2_student flag is on and the submission type is #{type}" do
        assignment.submission_types = type
        expect(assignment).to be_a2_enabled
      end
    end
  end

  describe "title validation" do
    let(:assignment) do
      @course.assignments.create!(assignment_valid_attributes)
    end
    let(:errors) do
      assignment.valid?
      assignment.errors
    end

    it "must allow a title equal to the maximum length" do
      assignment.title = "a" * Assignment.maximum_string_length
      expect(errors[:title]).to be_empty
    end

    it "must not allow a title longer than the maximum length" do
      assignment.title = "a" * (Assignment.maximum_string_length + 1)
      expect(errors[:title]).not_to be_empty
    end

    it "must allow a blank title when it is unchanged and was previously blank" do
      assignment.title = ""
      assignment.save(validate: false)

      assignment.valid?
      errors = assignment.errors
      expect(errors[:title]).to be_empty
    end

    it "must not allow the title to be blank if changed" do
      assignment.title = " "
      assignment.valid?
      errors = assignment.errors
      expect(errors[:title]).not_to be_empty
    end
  end

  describe "max_name_length" do
    let(:assignment) do
      @course.assignments.new(assignment_valid_attributes)
    end

    it "returns the assignment title limit" do
      expect(assignment.max_name_length).to eq(255)
    end
  end

  describe "group category validation" do
    before :once do
      @group_category = @course.group_categories.create! name: "groups"
      @groups = Array.new(2) do |i|
        @group_category.groups.create! name: "group #{i}", context: @course
      end
    end

    let_once(:a1) { assignment }

    def assignment(group_category = nil)
      a = @course.assignments.build name: "test"
      a.group_category = group_category
      a.tap(&:save!)
    end

    it "lets you change group category attributes before homework is submitted" do
      a1.group_category = @group_category
      expect(a1).to be_valid

      a2 = assignment(@group_category)
      a2.group_category = nil
      expect(a2).to be_valid
    end

    it "doesn't let you change group category attributes after homework is submitted" do
      a1.submit_homework @student, body: "hello, world"
      a1.group_category = @group_category
      expect(a1).not_to be_valid

      a2 = assignment(@group_category)
      a2.submit_homework @student, body: "hello, world"
      a2.group_category = nil
      expect(a2).not_to be_valid
    end

    it "recognizes if it has submissions and belongs to a deleted group category" do
      a1.group_category = @group_category
      a1.submit_homework @student, body: "hello, world"
      expect(a1.group_category_deleted_with_submissions?).to be false
      a1.group_category.destroy
      expect(a1.group_category_deleted_with_submissions?).to be true

      a2 = assignment(@group_category)
      a2.group_category.destroy
      expect(a2.group_category_deleted_with_submissions?).to be false
    end

    it "does not let student annotation assignments be group assignments" do
      assignment = @course.assignments.build(submission_types: "student_annotation", group_category: @group_category)
      assignment.validate
      expect(assignment.errors.full_messages).to include "Group category must be blank when annotatable_attachment_id is present"
    end
  end

  describe "context_module_tag_info" do
    before(:once) do
      @assignment = @course.assignments.create!(due_at: 1.week.ago,
                                                points_possible: 100,
                                                submission_types: "online_text_entry")
    end

    it "returns past_due if an assignment is due in the past and no submission exists" do
      info = @assignment.context_module_tag_info(@student, @course, has_submission: false)
      expect(info[:past_due]).to be_truthy
    end

    it "does not return past_due for assignments that don't expect submissions" do
      @assignment.submission_types = ""
      @assignment.save!
      info = @assignment.context_module_tag_info(@student, @course, has_submission: false)
      expect(info[:past_due]).to be_falsey
    end

    it "does not return past_due for assignments that were turned in on time" do
      Timecop.freeze(2.weeks.ago) { @assignment.submit_homework(@student, submission_type: "online_text_entry", body: "blah") }
      info = @assignment.context_module_tag_info(@student, @course, has_submission: true)
      expect(info[:past_due]).to be_falsey
    end

    it "does not return past_due for assignments that were turned in late" do
      @assignment.submit_homework(@student, submission_type: "online_text_entry", body: "blah")
      info = @assignment.context_module_tag_info(@student, @course, has_submission: true)
      expect(info[:past_due]).to be_falsey
    end

    it "does not return past_due for excused assignments even if due date is in the past" do
      submission = @assignment.submissions.find_by(user: @student)
      submission.update!(excused: true)
      info = @assignment.context_module_tag_info(@student, @course, has_submission: false)
      expect(info[:past_due]).to be_falsey
    end
  end

  describe "#touch_submissions_if_muted" do
    before(:once) do
      @assignment = @course.assignments.create! points_possible: 10
      @submission = @assignment.submit_homework(@student, body: "hello")
      @assignment.ensure_post_policy(post_manually: true)
    end

    it "touches submissions if you mute the assignment" do
      @assignment.update!(muted: false)
      @submission_last_updated_at = @submission.reload.updated_at
      @assignment.mute!
      expect(@submission.reload.updated_at).to be > @submission_last_updated_at
    end

    context "calls assignment_muted_changed" do
      it "for graded submissions" do
        @assignment.grade_student(@student, grade: 10, grader: @teacher)
        @called = false
        allow_any_instance_of(Submission).to receive(:assignment_muted_changed) do
          @called = true
          expect(submission_model).to eq @submission
        end

        @assignment.unmute!
        expect(@called).to be true
      end

      it "does not dispatch update for ungraded submissions" do
        expect_any_instance_of(Submission).not_to receive(:assignment_muted_changed)
        @assignment.unmute!
      end
    end
  end

  describe "#touch_assignment_and_submittable" do
    it "does touch assignment" do
      assignment = @course.assignments.create!(points_possible: 10, unlock_at: 30.minutes.from_now)
      expect(assignment).to receive(:touch).once
      assignment.touch_assignment_and_submittable
    end
  end

  describe "#touch_on_unlock_if_necessary" do
    it "schedules touch on unlock assignment delayed job" do
      unlock_at_date = 30.minutes.from_now
      assignment = @course.assignments.create!(points_possible: 10, unlock_at: unlock_at_date)
      singleton = "touch_on_unlock_assignment_#{assignment.global_id}_#{unlock_at_date}"
      assignment.touch_on_unlock_if_necessary

      job = Delayed::Job.where(tag: "Assignment#touch_assignment_and_submittable", singleton:).last
      expect(job.run_at).to eq unlock_at_date
    end
  end

  describe ".suspend_due_date_caching" do
    it "suspends the update_cached_due_dates after_save callback on Assignment" do
      Assignment.suspend_due_date_caching do
        expect(Assignment.send(:suspended_callback?, :update_cached_due_dates, :save, :after)).to be true
      end
    end

    it "suspends the update_cached_due_dates after_commit callback on AssignmentOverride" do
      Assignment.suspend_due_date_caching do
        expect(AssignmentOverride.send(:suspended_callback?, :update_cached_due_dates, :commit, :after)).to be true
      end
    end

    it "suspends the update_cached_due_dates after_create callback on AssignmentOverrideStudent" do
      Assignment.suspend_due_date_caching do
        expect(AssignmentOverrideStudent.send(:suspended_callback?, :update_cached_due_dates, :create, :after)).to be true
      end
    end

    it "suspends the update_cached_due_dates after_destroy callback on AssignmentOverrideStudent" do
      Assignment.suspend_due_date_caching do
        expect(AssignmentOverrideStudent.send(:suspended_callback?, :update_cached_due_dates, :destroy, :after)).to be true
      end
    end
  end

  describe ".with_student_submission_count" do
    specs_require_sharding

    it "doesn't reference multiple shards when accessed from a different shard" do
      @assignment = @course.assignments.create! points_possible: 10
      @shard1.activate do
        sql = @course.assignments.with_student_submission_count.to_sql
        expect(sql).to include(Shard.default.name)
        expect(sql).not_to include(@shard1.name)
      end
    end
  end

  describe "#can_view_speed_grader?" do
    before :once do
      @course = Course.create!
      @teacher = User.create!
      @course.enroll_teacher(@teacher, enrollment_state: "active")
      @assignment = @course.assignments.create!
    end

    it "returns false when the course does not allow SpeedGrader" do
      expect(@assignment.context).to receive(:allows_speed_grader?).and_return false
      expect(@assignment.can_view_speed_grader?(@teacher)).to be false
    end

    it "returns false when the user cannot view or manage grades" do
      @course.root_account.role_overrides.create!(permission: "manage_grades", enabled: false, role: teacher_role)
      @course.root_account.role_overrides.create!(permission: "view_all_grades", enabled: false, role: teacher_role)
      expect(@assignment.context).to receive(:allows_speed_grader?).and_return true
      expect(@assignment.can_view_speed_grader?(@teacher)).to be false
    end

    it "returns true when the course allows SpeedGrader and user can manage grades" do
      expect(@assignment.context).to receive(:allows_speed_grader?).and_return true
      expect(@assignment.can_view_speed_grader?(@teacher)).to be true
    end
  end

  describe "#effective_post_policy" do
    let(:course) { Course.create! }
    let(:assignment) { course.assignments.create!(title: "hi") }

    it "returns the post policy for the course if the assignment has no policy attached" do
      assignment.post_policy.destroy
      expect(assignment.reload.effective_post_policy).to eq(course.default_post_policy)
    end

    it "returns the post policy for the assignment if present" do
      assignment.post_policy.update!(post_manually: false)

      expect(assignment.effective_post_policy).to eq(assignment.post_policy)
    end
  end

  describe "#post_manually?" do
    let(:course) { Course.create! }
    let(:assignment) { course.assignments.create!(title: "hello") }

    context "when the assignment has a post policy" do
      it "returns true if the assignment's post policy has manual posting enabled" do
        assignment.post_policy.update!(post_manually: true)
        expect(assignment).to be_post_manually
      end

      it "returns false if the assignment's post policy has manual posting disabled" do
        assignment.post_policy.update!(post_manually: false)
        expect(assignment).not_to be_post_manually
      end
    end

    context "when the assignment has no post policy but the course does" do
      it "returns true if the course's post policy has manual posting enabled" do
        course.default_post_policy.update!(post_manually: true)
        assignment.post_policy.destroy
        expect(assignment.reload).to be_post_manually
      end

      it "returns false if the course's post policy has manual posting disabled" do
        course.default_post_policy.update!(post_manually: false)
        assignment.post_policy.destroy
        expect(assignment).not_to be_post_manually
      end
    end

    it "returns false if neither the assignment nor the course has a post policy attached" do
      course.default_post_policy.destroy
      assignment.post_policy.destroy
      expect(assignment).not_to be_post_manually
    end
  end

  describe "posting and unposting submissions" do
    let(:assignment) { @course.assignments.create!(title: "hi") }

    let!(:student1) do
      user = user_factory(active_all: true, active_state: "active", name: "Student 1")
      @course.enroll_student(user, enrollment_state: "active")
      user
    end
    let!(:student2) do
      user = user_factory(active_all: true, active_state: "active", name: "Student 2")
      @course.enroll_student(user, enrollment_state: "active")
      user
    end

    let(:student1_submission) { assignment.submission_for_student(student1) }
    let(:student2_submission) { assignment.submission_for_student(student2) }
    let(:teacher) { @course.enroll_teacher(User.create!, active_all: true).user }

    describe "#post_submissions" do
      it "updates the posted_at field of the specified submissions" do
        update_time = Time.zone.now
        Timecop.freeze(update_time) do
          assignment.post_submissions
        end

        expect(student1_submission.reload.posted_at).to eq(update_time)
      end

      it "does not update the posted_at field of submissions that were not specified" do
        assignment.post_submissions(submission_ids: [student1_submission.id])

        expect(student2_submission).not_to be_posted
      end

      it "reveals hidden comments on specified submissions" do
        comment = student1_submission.add_comment(author: teacher, hidden: true, comment: "ok")
        assignment.post_submissions

        expect(comment.reload).not_to be_hidden
      end

      it "does not update the posted_at field if skip_updating_timestamp is passed" do
        expect do
          assignment.post_submissions(skip_updating_timestamp: true)
        end.not_to change {
          assignment.submission_for_student(student1).posted_at
        }
      end

      it "calls broadcast_notifications for submissions" do
        expect(Submission.broadcast_policy_list).to receive(:broadcast).with(student1_submission)
        assignment.post_submissions(submission_ids: [student1_submission.id])
      end

      describe "refresh unread_count for content participation counts" do
        def student_unread_count_counts
          @course.reload.content_participation_counts.find_by(user_id: student1.id, content_type: "Submission")&.unread_count
        end

        context "when posting submissions" do
          before do
            assignment.ensure_post_policy(post_manually: true)
          end

          it "updates the unread_count if unread grade when posting" do
            assignment.grade_student(student1, grade: 10, grader: teacher)
            assignment.post_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 1
          end

          it "updates the unread_count for previously read grade when posting" do
            assignment.grade_student(student1, grade: 10, grader: teacher)
            ContentParticipation.where(user_id: student1).update_all(workflow_state: "read")
            assignment.post_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 1
          end

          it "does not update the unread_count for previously posted submissions" do
            assignment.grade_student(student1, grade: 10, grader: teacher)
            submission_id = assignment.submission_for_student(student1).id
            assignment.post_submissions(submission_ids: [submission_id], skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 1
            ContentParticipation.where(user_id: student1).update_all(workflow_state: "read")
            assignment.post_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 0
          end

          it "updates the unread_count if unread comment when posting" do
            student1_submission.add_comment(author: teacher, hidden: false, comment: "ok")
            assignment.post_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 1
          end

          it "updates the unread_count if unread rubric assessment when posting" do
            rubric_association_model(association_object: assignment, purpose: "grading")
            @rubric_association.assess({
                                         user: student1,
                                         assessor: teacher,
                                         artifact: student1_submission,
                                         assessment: { assessment_type: "grading", criterion_crit1: { points: 5 } }
                                       })

            assignment.post_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 1
          end

          it "unread_count is nil if there is no grade/comment/rubric participation" do
            assignment.post_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to be_nil
          end

          it "does not update unread_count if skip_content_participation_refresh is not passed in" do
            assignment.grade_student(student1, grade: 10, grader: teacher)
            assignment.post_submissions
            expect(student_unread_count_counts).to eq 0
          end
        end

        context "when hiding submissions" do
          before do
            assignment.ensure_post_policy(post_manually: true)
          end

          it "updates the unread_count if unread grade when hiding" do
            assignment.grade_student(student1, grade: 10, grader: teacher)
            assignment.post_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 1
            assignment.hide_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 0
          end

          it "updates the unread_count if unread comment when hiding" do
            student1_submission.add_comment(author: teacher, hidden: false, comment: "ok")
            assignment.post_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 1
            assignment.hide_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 0
          end

          it "updates the unread_count if unread rubric when hiding" do
            rubric_association_model(association_object: assignment, purpose: "grading")
            @rubric_association.assess({
                                         user: student1,
                                         assessor: teacher,
                                         artifact: student1_submission,
                                         assessment: { assessment_type: "grading", criterion_crit1: { points: 5 } }
                                       })

            assignment.post_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 1
            assignment.hide_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 0
          end

          it "unread_count is 0 if there is no grade/comment/rubric participation" do
            assignment.hide_submissions
            expect(ContentParticipationCount.unread_submission_count_for(@course, student1)).to eq 0
          end

          it "does not update unread_count if skip_content_participation_refresh is not passed in" do
            assignment.grade_student(student1, grade: 10, grader: teacher)
            assignment.post_submissions(skip_content_participation_refresh: false)
            expect(student_unread_count_counts).to eq 1
            assignment.hide_submissions
            expect(student_unread_count_counts).to eq 1
          end
        end

        context "when changing workflow_state for an assignment" do
          it "unread count changes between 0 and 1 when going to unpublished and published workflow_state" do
            assignment.grade_student(student1, grade: 10, grader: teacher)
            expect(student_unread_count_counts).to eq 1
            assignment.workflow_state = "unpublished"
            assignment.save!
            run_jobs
            expect(student_unread_count_counts).to eq 0
            assignment.workflow_state = "published"
            assignment.save!
            run_jobs
            expect(student_unread_count_counts).to eq 1
          end

          it "does call refresh_course_content_participation_counts when changing to a trigger workflow_state" do
            expect(assignment).to receive(:refresh_course_content_participation_counts).twice
            assignment.workflow_state = "unpublished"
            assignment.save!
            assignment.workflow_state = "published"
            assignment.save!
          end

          it "does not call refresh_course_content_participation_counts when changing something other than workflow_state" do
            assignment.title = "New Title"
            assignment.save!
            expect(assignment).not_to receive(:refresh_course_content_participation_counts)
          end
        end

        context "when changing submission_types for an assignment" do
          it "unread count changes between 0 and 1 when going to not_graded and any other submission_type" do
            assignment.grade_student(student1, grade: 10, grader: teacher)
            expect(student_unread_count_counts).to eq 1
            assignment.submission_types = "not_graded"
            assignment.save!
            run_jobs
            expect(student_unread_count_counts).to eq 0
            assignment.submission_types = "online_text_entry"
            assignment.save!
            run_jobs
            expect(student_unread_count_counts).to eq 1
          end

          it "does call refresh_course_content_participation_counts when changing to a not_graded submission_type" do
            expect(assignment).to receive(:refresh_course_content_participation_counts).twice
            assignment.submission_types = "not_graded"
            assignment.save!
            assignment.submission_types = "online_text_entry"
            assignment.save!
          end

          it "does not call refresh_course_content_participation_counts when not changing to something other than not_graded" do
            assignment.submission_types = "on_paper"
            assignment.save!
            expect(assignment).not_to receive(:refresh_course_content_participation_counts)
          end

          it "does not call refresh_course_content_participation_counts when changing something other than submission_types" do
            assignment.title = "New Title"
            assignment.save!
            expect(assignment).not_to receive(:refresh_course_content_participation_counts)
          end
        end
      end

      describe "grade change audit records" do
        context "when assignment posts manually" do
          before(:once) do
            assignment.ensure_post_policy(post_manually: true)
          end

          it "inserts a single grade change record" do
            expect(Auditors::GradeChange).to receive(:record).once
            assignment.grade_student(student1, grade: 10, grader: teacher)
          end

          it "does not insert a grade change record when posting" do
            expect(Auditors::GradeChange::Stream).not_to receive(:insert)
            assignment.post_submissions
          end

          it "does not insert a grade change record when hiding" do
            assignment.post_submissions
            expect(Auditors::GradeChange::Stream).not_to receive(:insert)
            assignment.hide_submissions
          end
        end

        context "when assignment posts automatically" do
          before(:once) do
            assignment.ensure_post_policy(post_manually: false)
          end

          it "inserts a single grade change record" do
            expect(Auditors::GradeChange).to receive(:record).once
            assignment.grade_student(student1, grade: 10, grader: teacher)
          end
        end
      end

      describe "Submissions Posted notification" do
        let_once(:notification) { Notification.find_or_create_by!(category: "Grading", name: "Submissions Posted") }
        let(:context) { { current_user: teacher } }
        let(:teacher_enrollment) { @course.teacher_enrollments.find_by!(user: teacher) }
        let(:section1) { @course.course_sections.create! }
        let(:submissions_posted_messages) do
          Message.where(
            notification:
          )
        end

        before do
          section1.enroll_user(student1, "StudentEnrollment", "active")
          student1.update!(email: "studentemail@example.com", workflow_state: :registered)
          student1.email_channel.update!(workflow_state: :active)
          teacher.update!(email: "teacheremail@example.com", workflow_state: :registered)
          teacher.email_channel.update!(workflow_state: :active)
          teacher_enrollment.update!(workflow_state: :active)
        end

        it "does not broadcast a notification when not including posting_params" do
          expect { assignment.post_submissions }.not_to change { submissions_posted_messages.count }
        end

        it "does not broadcast a notification for students" do
          expect do
            assignment.post_submissions(posting_params: { graded_only: false })
          end.not_to change {
            submissions_posted_messages.where(communication_channel: student1.communication_channels).count
          }
        end

        it "does not broadcast a notification for instructors that are not actively participating" do
          teacher_enrollment.enrollment_state.update!(state: "inactive")
          expect do
            assignment.post_submissions(posting_params: { graded_only: false })
          end.not_to change {
            submissions_posted_messages.where(communication_channel: teacher.communication_channels).count
          }
        end

        it "broadcasts a notification for actively participating instructors" do
          expect do
            assignment.post_submissions(posting_params: { graded_only: false })
          end.to change {
            submissions_posted_messages.where(communication_channel: teacher.communication_channels).count
          }.by(1)
        end

        it "broadcasts a notification when posting to everyone" do
          assignment.post_submissions(posting_params: { graded_only: false })
          body_text = "Grade changes and comments have been released for everyone."
          expect(submissions_posted_messages.order(:id).last.body).to include body_text
        end

        it "broadcasts a notification when posting to everyone graded" do
          assignment.grade_student(student1, grader: teacher, score: 1)
          assignment.post_submissions(posting_params: { graded_only: true })
          body_text = "Grade changes and comments have been released for everyone graded."
          expect(submissions_posted_messages.order(:id).last.body).to include body_text
        end

        it "broadcasts a notification when posting to everyone in sections" do
          assignment.post_submissions(posting_params: { graded_only: false, section_names: ["section 1"] })
          body_text = "Grade changes and comments have been released for everyone in sections: section 1."
          expect(submissions_posted_messages.order(:id).last.body).to include body_text
        end

        it "broadcasts a notification when posting to everyone graded in sections" do
          assignment.grade_student(student1, grader: teacher, score: 1)
          assignment.post_submissions(posting_params: { graded_only: true, section_names: ["section 1"] })
          body_text = "Grade changes and comments have been released for everyone graded in sections: section 1."
          expect(submissions_posted_messages.order(:id).last.body).to include body_text
        end
      end

      context "when given a Progress" do
        before do
          @progress = @course.progresses.create!(tag: "post_submissions")
        end

        it "sets the assignment id in the results" do
          assignment.post_submissions(progress: @progress, submission_ids: [student1_submission.id])
          expect(@progress.results[:assignment_id]).to eq assignment.id
        end

        it "sets the posted_at in the results" do
          assignment.post_submissions(progress: @progress, submission_ids: [student1_submission.id])
          expect(@progress.results[:posted_at]).to eq student1_submission.reload.posted_at
        end

        it "sets the user ids in the results" do
          assignment.post_submissions(progress: @progress, submission_ids: [student1_submission.id])
          expect(@progress.results[:user_ids]).to match_array [student1.id]
        end
      end

      context "when post policies are enabled" do
        it "unmutes the assignment if all submissions are now posted" do
          assignment.mute!

          assignment.post_submissions
          expect(assignment).not_to be_muted
        end

        it "leaves the assignment muted if some submissions remain unposted" do
          assignment.mute!

          assignment.post_submissions(submission_ids: [student1_submission.id])
          expect(assignment).to be_muted
        end

        it "recomputes grades for the affected students" do
          assignment.mute!

          expect(@course).to receive(:recompute_student_scores).with([student1.id])
          assignment.post_submissions(submission_ids: [student1_submission.id])
        end
      end

      describe "context module progressions" do
        let(:context_module) { @course.context_modules.create! }
        let(:student1) { @course.enroll_user(User.create!, "StudentEnrollment", enrollment_state: "active").user }
        let(:student2) { @course.enroll_user(User.create!, "StudentEnrollment", enrollment_state: "active").user }
        let(:tag) { context_module.add_item({ id: assignment.id, type: "assignment" }) }

        context "min_score requirement" do
          before do
            context_module.update!(completion_requirements: { tag.id => { type: "min_score", min_score: 90 } })
            # Have a manual post policy to stop the evaluation of the requirement
            # until post_submissions is called.
            assignment.ensure_post_policy(post_manually: true)
          end

          it "updates the met requirements" do
            assignment.grade_student(student1, grader: teacher, score: 100)
            assignment.post_submissions
            progression = context_module.context_module_progressions.find_by(user: student1)
            requirement = { id: tag.id, type: "min_score", min_score: 90.0 }
            expect(progression.requirements_met).to include requirement
          end

          it "does not update the met requirements for students that did not meet requirement" do
            assignment.grade_student(student1, grader: teacher, score: 20)
            assignment.post_submissions
            progression = context_module.context_module_progressions.find_by(user: student1)
            requirement = { id: tag.id, type: "min_score", min_score: 90.0, score: 20.0 }
            expect(progression.incomplete_requirements).to include requirement
          end

          it "does not update the met requirements for students not included" do
            assignment.grade_student(student1, grader: teacher, score: 100)
            assignment.grade_student(student2, grader: teacher, score: 100)
            student1_sub = assignment.submissions.find_by(user: student1)
            assignment.post_submissions(submission_ids: [student1_sub])
            progression = context_module.context_module_progressions.find_by(user: student2)
            requirement = { id: tag.id, type: "min_score", min_score: 90.0, score: nil }
            expect(progression.incomplete_requirements).to include requirement
          end
        end

        context "min_percentage requirement" do
          before do
            assignment.update points_possible: 150
            context_module.update!(completion_requirements: { tag.id => { type: "min_percentage", min_percentage: 60 } })
            # Have a manual post policy to stop the evaluation of the requirement
            # until post_submissions is called.
            assignment.ensure_post_policy(post_manually: true)
          end

          it "updates the met requirements" do
            assignment.grade_student(student1, grader: teacher, score: 110)
            assignment.post_submissions
            progression = context_module.context_module_progressions.find_by(user: student1)
            requirement = { id: tag.id, type: "min_percentage", min_percentage: 60 }
            expect(progression.requirements_met).to include requirement
          end

          it "does not update the met requirements for students that did not meet requirement" do
            assignment.grade_student(student1, grader: teacher, score: 20)
            assignment.post_submissions
            progression = context_module.context_module_progressions.find_by(user: student1)
            requirement = { id: tag.id, type: "min_percentage", min_percentage: 60, score: 20.0 }
            expect(progression.incomplete_requirements).to include requirement
          end

          it "does not update the met requirements for students not included" do
            assignment.grade_student(student1, grader: teacher, score: 100)
            assignment.grade_student(student2, grader: teacher, score: 100)
            student1_sub = assignment.submissions.find_by(user: student1)
            assignment.post_submissions(submission_ids: [student1_sub])
            progression = context_module.context_module_progressions.find_by(user: student2)
            requirement = { id: tag.id, type: "min_percentage", min_percentage: 60, score: nil }
            expect(progression.incomplete_requirements).to include requirement
          end
        end
      end
    end

    describe "#hide_submissions" do
      before { assignment.post_submissions }

      it "nullifies the posted_at field of the specified submissions" do
        assignment.hide_submissions
        expect(student1_submission.reload.posted_at).to be_nil
      end

      it "does not nullify the posted_at field of submissions that were not specified" do
        expect do
          assignment.hide_submissions(submission_ids: [student1_submission.id])
        end.not_to change {
          student2_submission.posted_at
        }
      end

      it "hides instructor comments on specified submissions" do
        comment = student1_submission.add_comment(author: teacher, hidden: false, comment: "ok")
        assignment.hide_submissions

        expect(comment.reload).to be_hidden
      end

      it "does not update the posted_at field if skip_updating_timestamp is passed" do
        student1_submission.update!(posted_at: 1.day.ago)

        expect do
          assignment.hide_submissions(skip_updating_timestamp: true)
        end.not_to change {
          assignment.submission_for_student(student1).posted_at
        }
      end

      context "when given a Progress" do
        before do
          @progress = @course.progresses.create!(tag: "hide_submissions")
        end

        it "sets the assignment id in the results" do
          assignment.hide_submissions(progress: @progress, submission_ids: [student1_submission.id])
          expect(@progress.results[:assignment_id]).to eq assignment.id
        end

        it "sets the posted_at to nil in the results" do
          assignment.hide_submissions(progress: @progress, submission_ids: [student1_submission.id])
          expect(@progress.results[:posted_at]).to be_nil
        end

        it "sets the user ids in the results" do
          assignment.hide_submissions(progress: @progress, submission_ids: [student1_submission.id])
          expect(@progress.results[:user_ids]).to match_array [student1.id]
        end
      end

      context "when post policies are enabled" do
        it "mutes the assignment if any submissions are now unposted" do
          assignment.hide_submissions
          expect(assignment).to be_muted
        end

        it "leaves the assignment unmuted if all submissions remain posted" do
          assignment.hide_submissions(submission_ids: [])
          expect(assignment).not_to be_muted
        end

        it "recomputes grades for the affected students" do
          expect(@course).to receive(:recompute_student_scores).with([student1.id])
          assignment.hide_submissions(submission_ids: [student1_submission.id])
        end
      end
    end
  end

  describe "hide_in_gradebook validation" do
    before(:once) do
      assignment_model(course: @course)
    end

    it "allows hide_in_gradebook to be set to true if points_possible is 0 and omit_from_final_grade" do
      @assignment.hide_in_gradebook = true
      @assignment.omit_from_final_grade = true
      @assignment.points_possible = 0

      expect(@assignment).to be_valid
    end

    it "disallows hide_in_gradebook to be set to true if points_possible > 0" do
      @assignment.hide_in_gradebook = true
      @assignment.omit_from_final_grade = true
      @assignment.points_possible = 10

      expect(@assignment).not_to be_valid
    end

    it "disallows hide_in_gradebook to be set to true if omit_from_final_grade is false" do
      @assignment.hide_in_gradebook = true
      @assignment.omit_from_final_grade = false
      @assignment.points_possible = 0

      expect(@assignment).not_to be_valid
    end

    it "disallows hide_in_gradebook to be set to anything other than a boolean" do
      @assignment.hide_in_gradebook = 2
      expect(@assignment).not_to be_valid
      @assignment.hide_in_gradebook = nil
      expect(@assignment).not_to be_valid
    end
  end

  describe "allowed_attempts validation" do
    before(:once) do
      assignment_model(course: @course)
    end

    it "allows -1" do
      @assignment.allowed_attempts = -1
      expect(@assignment).to be_valid
    end

    it "disallows 0" do
      @assignment.allowed_attempts = 0
      expect(@assignment).not_to be_valid
    end

    it "disallows values less than -1" do
      @assignment.allowed_attempts = -2
      expect(@assignment).not_to be_valid
    end

    it "allows values greater than 0" do
      @assignment.allowed_attempts = 2
      expect(@assignment).to be_valid
    end
  end

  describe "allowed attempts when updating submission types" do
    before(:once) do
      @assignment = @course.assignments.create!(submission_types: "online_text_entry", allowed_attempts: 3)
    end

    it "sets allowed_attempts to nil when the submission type is updated to no submission" do
      @assignment.update!(submission_types: "none")
      expect(@assignment.allowed_attempts).to be_nil
    end

    it "sets allowed_attempts is set to nil when the submission type is updated to a on paper submission" do
      @assignment.update!(submission_types: "on_paper")
      expect(@assignment.allowed_attempts).to be_nil
    end

    it "does not change allowed_attempts when the updated submission type allows for multiple submission attempts" do
      @assignment.update!(submission_types: "online_upload")
      expect(@assignment.allowed_attempts).to eq 3
    end
  end

  describe "sis_source_id" do
    it "is unique" do
      Assignment.create!(course: @course, name: "some assignment", sis_source_id: "BLAH")
      expect do
        Assignment.create!(course: @course, name: "some assignment", sis_source_id: "BLAH")
      end.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe "active_rubric_association?" do
    before(:once) do
      @assignment = @course.assignments.create!(assignment_valid_attributes)
      rubric = @course.rubrics.create! { |r| r.user = @teacher }
      rubric_association_params = ActiveSupport::HashWithIndifferentAccess.new({
                                                                                 hide_score_total: "0",
                                                                                 purpose: "grading",
                                                                                 skip_updating_points_possible: false,
                                                                                 update_if_existing: true,
                                                                                 use_for_grading: "1",
                                                                                 association_object: @assignment
                                                                               })
      @association = RubricAssociation.generate(@teacher, rubric, @course, rubric_association_params)
      @assignment.update!(rubric_association: @association)
    end

    it "returns false if there is no rubric association" do
      @association.destroy_permanently!
      expect(@assignment.reload).not_to be_active_rubric_association
    end

    it "returns false if the rubric association is soft-deleted" do
      @association.destroy
      expect(@assignment.reload).not_to be_active_rubric_association
    end

    it "returns true if the rubric association exists and is active" do
      expect(@assignment).to be_active_rubric_association
    end
  end

  describe "#accepts_submission_type?" do
    let(:assignment) { @course.assignments.create! }

    context "when the assignment accepts multiple submission types" do
      it "returns true if the specified type is contained in the assignment's list of accepted types" do
        assignment.update!(submission_types: "on_paper,online_upload")
        expect(assignment).to be_accepts_submission_type("online_upload")
      end

      it "returns false if the specified type is not contained in the assignment's list of accepted types" do
        assignment.update!(submission_types: "on_paper,online_upload")
        expect(assignment).not_to be_accepts_submission_type("online_text_entry")
      end
    end
  end

  def setup_assignment_with_group
    assignment_model(group_category: "Study Groups", course: @course)
    @group = @a.context.groups.create!(name: "Study Group 1", group_category: @a.group_category)
    @u1 = @a.context.enroll_user(User.create(name: "user 1")).user
    @u2 = @a.context.enroll_user(User.create(name: "user 2")).user
    @u3 = @a.context.enroll_user(User.create(name: "user 3")).user
    @group.add_user(@u1)
    @group.add_user(@u2)
    @assignment.reload
  end

  def setup_assignment_without_submission
    assignment_model(course: @course)
    @assignment.reload
  end

  def setup_assignment_with_homework
    setup_assignment_without_submission
    @assignment.submit_homework(@user, { submission_type: "online_text_entry", body: "blah" })
    @assignment.reload
  end

  def setup_assignment_with_students
    @graded_notify = Notification.create!(name: "Submission Graded", category: "TestImmediately")
    @grade_change_notify = Notification.create!(name: "Submission Grade Changed", category: "TestImmediately")
    @stu1 = @student
    communication_channel(@stu1, active_cc: true)
    @course.enroll_student(@stu2 = user_factory(active_user: true, active_cc: true))
    @assignment = @course.assignments.create(title: "a title", points_possible: 10)

    @sub1 = @assignment.grade_student(@stu1, grade: 9, grader: @teacher).first
    @assignment.reload
  end

  def submit_homework(student, filename: "homework.pdf")
    file_context = @assignment.group_category.group_for(student) if @assignment.has_group_category?
    file_context ||= student
    a = Attachment.create! context: file_context,
                           filename:,
                           uploaded_data: StringIO.new("blah blah blah")
    @assignment.submit_homework(student,
                                attachments: [a],
                                submission_type: "online_upload")
    a
  end

  def zip_submissions_legacy
    zip = Attachment.new filename: "submissions.zip"
    zip.user = @teacher
    zip.workflow_state = "to_be_zipped"
    zip.context = @assignment
    zip.save!
    ContentZipper.process_attachment(zip, @teacher)
    raise "zip failed" if zip.workflow_state != "zipped"

    zip
  end

  def setup_differentiated_assignments(opts = {})
    unless opts[:course]
      course_with_teacher(active_all: true)
    end

    @section1 = @course.course_sections.create!(name: "Section One")
    @section2 = @course.course_sections.create!(name: "Section Two")

    if opts[:ta]
      @ta = course_with_ta(course: @course, active_all: true).user
    end

    @student1, @student2, @student3 = create_users(3, return_type: :record)
    student_in_section(@section1, user: @student1)
    student_in_section(@section2, user: @student2)

    @assignment = assignment_model(course: @course, submission_types: "online_url", workflow_state: "published")
    @override_s1 = differentiated_assignment(assignment: @assignment, course_section: @section1)
    @override_s1.due_at = 1.day.from_now
    @override_s1.save!
  end

  describe "restrict_quantitative_data" do
    before do
      @root = Account.default

      @sub_account = Account.create!(parent_account_id: @root.id)
      @sub_course = Course.create!(name: "sub account course", account_id: @sub_account.id)

      @admin = account_admin_user

      @student_1 = user_model
      @student_enrollment = @sub_course.enroll_student(@student_1, enrollment_state: :active)

      @sub_course.reload

      @course_assignment = Assignment.create!(context_id: @sub_course.id, context_type: "Course")
      @course_assignment.reload
    end

    describe "with no user" do
      it "calls restrict_quantitative_data with no user" do
        expect(@course_assignment.restrict_quantitative_data?).to be false
      end
    end

    describe "with feature flag on" do
      before do
        @root.enable_feature!(:restrict_quantitative_data)
      end

      describe "with root account setting on" do
        before do
          @root.settings[:restrict_quantitative_data] = { value: true, locked: true }
          @root.save!
        end

        it "inherits setting to sub account" do
          expect(@sub_account.reload.restrict_quantitative_data?).to be true
        end

        it "does not inherit setting to course" do
          expect(@sub_course.restrict_quantitative_data).to be false
        end

        context "with course setting on" do
          before do
            @sub_course.restrict_quantitative_data = true
            @sub_course.save!
          end

          it "restricts quantitative data by default for students" do
            expect(@course_assignment.restrict_quantitative_data?(@student_1)).to be true
          end

          it "does not restrict quantitative data by default for admins" do
            expect(@course_assignment.restrict_quantitative_data?(@admin)).to be false
          end
        end
      end

      describe "with sub-account setting on" do
        before do
          @sub_account.settings[:restrict_quantitative_data] = { value: true, locked: true }
          @sub_account.save!
        end

        it "does not inherit setting to course" do
          expect(@sub_course.restrict_quantitative_data).to be false
        end

        context "with course setting on" do
          before do
            @sub_course.restrict_quantitative_data = true
            @sub_course.save!
          end

          it "restricts quantitative data by default for students in subaccount setting" do
            expect(@course_assignment.restrict_quantitative_data?(@student_1)).to be true
          end

          it "does not restrict quantitative data by default for admins in subaccount setting" do
            expect(@course_assignment.restrict_quantitative_data?(@admin)).to be false
          end
        end
      end
    end

    describe "with feature flag off" do
      describe "with root account setting on" do
        before do
          @root.settings[:restrict_quantitative_data] = { value: true, locked: true }
          @root.save!
        end

        it "inherits setting to sub account" do
          expect(@sub_account.restrict_quantitative_data?).to be false
        end

        it "does not set quantitative data by default for students" do
          expect(@course_assignment.restrict_quantitative_data?(@student_1)).to be false
        end

        it "does not restrict quantitative data by default for admins" do
          expect(@course_assignment.restrict_quantitative_data?(@admin)).to be false
        end
      end

      describe "with sub-account setting on" do
        before do
          @sub_account.settings[:restrict_quantitative_data] = { value: true, locked: true }
          @sub_account.save!
        end

        it "restricts quantitative data by default for students" do
          expect(@course_assignment.restrict_quantitative_data?(@student_1)).to be false
        end

        it "does not restrict quantitative data by default for admins" do
          expect(@course_assignment.restrict_quantitative_data?(@admin)).to be false
        end
      end

      describe "with course setting on" do
        before do
          @sub_course.settings = @sub_course.settings.merge(restrict_quantitative_data: true)
          @sub_course.save!
        end

        it "restricts quantitative data by default for students" do
          expect(@course_assignment.restrict_quantitative_data?(@student_1)).to be false
        end

        it "does not restrict quantitative data by default for admins" do
          expect(@course_assignment.restrict_quantitative_data?(@admin)).to be false
        end
      end
    end
  end

  describe "rubric_self_assessment_enabled?" do
    before do
      group_category = course.group_categories.create!(name: "Group Category")
      @group = group_category.groups.create!(name: "Group", context: course)
      group_membership_model(group: @group, user: student)
    end

    it "returns rubric_self_assessment_enabled as true when true and not group assignemnt" do
      assignment_model(course: @course)
      @assignment.update!(rubric_self_assessment_enabled: true)

      expect(@assignment.rubric_self_assessment_enabled?).to be_truthy
    end

    it "returns rubric_self_assessment_enabled as false when true and group assignment" do
      assignment_model(course: @course)
      @assignment.update!(rubric_self_assessment_enabled: true, group_category:)

      expect(@assignment.rubric_self_assessment_enabled?).to be_falsey
    end
  end

  it_behaves_like "an accessibility scannable resource" do
    let(:course) { course_model }
    let(:valid_attributes) { { title: "Test Assignment", course: } }
    let(:relevant_attributes_for_scan) { { description: "<p>Lorem ipsum</p>" } }
    let(:irrelevant_attributes_for_scan) { { points_possible: 100 } }
  end

  describe "#excluded_from_accessibility_scan?" do
    let(:course) { course_model }

    context "when assignment is a Classic Quiz" do
      let(:quiz) { course.quizzes.create!(title: "Test Quiz", quiz_type: "assignment") }
      let!(:assignment) { quiz.reload.assignment }

      it "returns true" do
        expect(assignment.send(:excluded_from_accessibility_scan?)).to be true
      end

      it "returns true even when quiz association is not yet set" do
        # This tests the timing fix where submission_types is set before quiz association
        assignment_without_quiz = course.assignments.new(
          title: "Quiz Assignment",
          submission_types: "online_quiz"
        )
        expect(assignment_without_quiz.send(:excluded_from_accessibility_scan?)).to be true
      end

      it "prevents accessibility scan from running" do
        account = course.root_account
        account.enable_feature!(:a11y_checker)
        course.enable_feature!(:a11y_checker_eap)
        Progress.create!(
          tag: Accessibility::CourseScanService::SCAN_TAG,
          context: course,
          workflow_state: "completed"
        )

        expect(Accessibility::ResourceScannerService).not_to receive(:call)
        assignment.update!(description: "<p>Updated description</p>")
      end
    end

    context "when assignment is a regular assignment" do
      let(:assignment) { course.assignments.create!(title: "Regular Assignment") }

      it "returns false" do
        expect(assignment.send(:excluded_from_accessibility_scan?)).to be false
      end
    end
  end

  describe "#post_scheduled_comments" do
    before(:once) do
      course_with_teacher(active_all: true)
      @assignment = @course.assignments.create!(title: "Test Assignment")
      @post_policy = @course.post_policies.create!(post_manually: true)
    end
    let(:run_at) { 10.minutes.ago }

    it "returns early if scheduled_post does not exist" do
      expect(@assignment.post_scheduled_comments(run_at:)).to be_nil
    end

    it "returns early if scheduled_post.post_comments_at does not match run_at" do
      ScheduledPost.create!(
        assignment: @assignment,
        post_policy: @post_policy,
        root_account_id: @course.root_account.id,
        post_comments_at: 15.minutes.ago,
        post_grades_at: 10.minutes.ago
      )

      expect(@assignment.post_scheduled_comments(run_at:)).to be_nil
    end

    it "posts comments when scheduled_post.post_comments_at matches run_at" do
      ScheduledPost.create!(
        assignment: @assignment,
        post_policy: @post_policy,
        root_account_id: @course.root_account.id,
        post_comments_at: run_at,
        post_grades_at: 5.minutes.ago
      )

      student = student_in_course(course: @course, active_all: true).user
      submission = @assignment.submit_homework(student, body: "test")
      submission.add_comment(author: @teacher, comment: "test comment")

      expect(submission.posted_comments_at).to be_nil

      @assignment.post_scheduled_comments(run_at:)

      submission.reload
      expect(submission.posted_comments_at).not_to be_nil
    end
  end

  describe "#post_scheduled_submissions" do
    before(:once) do
      course_with_teacher(active_all: true)
      @course.default_post_policy.update!(post_manually: true)
      @assignment = @course.assignments.create!(title: "Test Assignment")
      @post_policy = @course.post_policies.create!(post_manually: true)
    end

    let(:run_at) { 10.minutes.ago }

    it "returns early if scheduled_post does not exist" do
      expect(@assignment.post_scheduled_submissions(run_at:)).to be_nil
    end

    it "returns early if scheduled_post.post_grades_at does not match run_at" do
      ScheduledPost.create!(
        assignment: @assignment,
        post_policy: @post_policy,
        root_account_id: @course.root_account.id,
        post_comments_at: 10.minutes.ago,
        post_grades_at: 5.minutes.ago
      )

      expect(@assignment.post_scheduled_submissions(run_at:)).to be_nil
    end

    it "posts submissions when scheduled_post.post_grades_at matches run_at" do
      ScheduledPost.create!(
        assignment: @assignment,
        post_policy: @post_policy,
        root_account_id: @course.root_account.id,
        post_comments_at: 15.minutes.ago,
        post_grades_at: run_at
      )

      student = student_in_course(course: @course, active_all: true).user
      submission = @assignment.submit_homework(student, body: "test")
      @assignment.grade_student(student, grader: @teacher, score: 10)

      submission.reload
      expect(submission.posted_at).to be_nil

      @assignment.post_scheduled_submissions(run_at:)

      submission.reload
      expect(submission.posted_at).not_to be_nil
    end
  end

  describe "#can_manage_rubrics?" do
    before :once do
      course_with_teacher(active_all: true)
      @assignment = @course.assignments.create!
    end

    it "returns true for a teacher with manage_assignments_edit" do
      expect(@assignment.can_manage_rubrics?(@teacher, nil)).to be true
    end

    it "returns true when user has manage_assignments_edit but not manage_rubrics" do
      custom_role = custom_teacher_role("NoRubricsTeacher", account: @course.account)
      @course.account.role_overrides.create!(role: custom_role, permission: :manage_rubrics, enabled: false)
      @course.account.role_overrides.create!(role: custom_role, permission: :manage_assignments_edit, enabled: true)
      custom_teacher = course_with_user("TeacherEnrollment", active_all: true, course: @course, role: custom_role).user
      expect(@assignment.can_manage_rubrics?(custom_teacher, nil)).to be true
    end

    it "returns false for a student" do
      student = course_with_student(active_all: true, course: @course).user
      expect(@assignment.can_manage_rubrics?(student, nil)).to be false
    end
  end

end
