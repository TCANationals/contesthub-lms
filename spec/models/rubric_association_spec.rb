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
#

describe RubricAssociation do
  def rubric_association_params_for_assignment(assign, override = {})
    ActiveSupport::HashWithIndifferentAccess.new({
      hide_score_total: "0",
      purpose: "grading",
      skip_updating_points_possible: false,
      update_if_existing: true,
      use_for_grading: "1",
      association_object: assign
    }.merge(override))
  end

  context "assignment rubrics" do
    before :once do
      # Create a course, 2 students and enroll them
      course_with_teacher(active_course: true, active_user: true)
      @student_1 = student_in_course(active_user: true).user
      @student_2 = student_in_course(active_user: true).user

      # Create the assignment
      @assignment = @course.assignments.create!(
        title: "Test Assignment",
        submission_types: "online_text_entry"
      )
    end

    it "disable use_for_grading if hide_points enabled" do
      # Create the rubric
      @rubric = @course.rubrics.create! { |r| r.user = @teacher }

      ra_params = rubric_association_params_for_assignment(@assignment, use_for_grading: "1")
      rubric_assoc = RubricAssociation.generate(@teacher, @rubric, @course, ra_params)
      expect(rubric_assoc.use_for_grading).to be true

      ra_params = rubric_association_params_for_assignment(@assignment, hide_points: "1")
      rubric_assoc = RubricAssociation.generate(@teacher, @rubric, @course, ra_params)

      expect(rubric_assoc.use_for_grading).to be false
    end

    it "disable hide_score_total if hide_points enabled" do
      # Create the rubric
      @rubric = @course.rubrics.create! { |r| r.user = @teacher }

      ra_params = rubric_association_params_for_assignment(@assignment, hide_score_total: "1")
      rubric_assoc = RubricAssociation.generate(@teacher, @rubric, @course, ra_params)
      expect(rubric_assoc.hide_score_total).to be true

      ra_params = rubric_association_params_for_assignment(@assignment, hide_points: "1")
      rubric_assoc = RubricAssociation.generate(@teacher, @rubric, @course, ra_params)

      expect(rubric_assoc.hide_score_total).to be false
    end

    it "does not delete assessments when an association is destroyed" do
      assignment = @course.assignments.create!(
        title: "Test Assignment",
        submission_types: "online_text_entry"
      )
      rubric_model(context: @course, points_possible: 10)
      ra = @rubric.rubric_associations.create!(
        association_object: assignment,
        context: @course,
        purpose: "grading"
      )
      assess = ra.assess({
                           user: @student_1,
                           assessor: @teacher,
                           artifact: assignment.find_or_create_submission(@student_1),
                           assessment: {
                             assessment_type: "grading",
                             criterion_crit1: {
                               points: 5
                             }
                           }
                         })

      expect(assess).not_to be_nil
      ra.destroy
      expect(assess.reload.data.first).to include(criterion_id: "crit1", points: 5)
    end

    it "lets account admins without manage_courses_admin do things" do
      @rubric = @course.rubrics.create! { |r| r.user = @teacher }
      ra_params = rubric_association_params_for_assignment(@assignment)
      ra = RubricAssociation.generate(@teacher, @rubric, @course, ra_params)

      admin =
        account_admin_user_with_role_changes(
          active_all: true,
          role_changes: {
            manage_courses_admin: false
          }
        )

      %i[manage delete].each do |permission|
        expect(ra.grants_right?(admin, permission)).to be_truthy
      end
    end
  end

  context "when a rubric is associated with an account" do
    it "does not try to link to assessments" do
      site_admin_user
      user_session(@user)
      @account = @user.account
      @rubric = @account.rubrics.build
      rubric_params = ActiveSupport::HashWithIndifferentAccess.new({ "title" => "Some Rubric", "criteria" => { "0" => { "ratings" => { "0" => { "points" => "5", "id" => "blank", "description" => "Full Marks" }, "1" => { "points" => "0", "id" => "blank_2", "description" => "No Marks" } }, "points" => "5", "long_description" => "", "id" => "", "description" => "Description of criterion" } }, "points_possible" => "5", "free_form_criterion_comments" => "0" })
      rubric_association_params = ActiveSupport::HashWithIndifferentAccess.new({ association_object: @account, hide_score_total: "0", use_for_grading: "0", purpose: "bookmark" })
      # 8864: the below raised a MethodNotFound error by trying to call @account.submissions
      expect { @rubric.update_with_association(@user, rubric_params, @account, rubric_association_params) }.not_to raise_error
    end
  end

  context "when a rubric is associated with a course" do
    it "does not try to link to assessments" do
      course_with_teacher(active_all: true)
      @rubric = @course.rubrics.build
      rubric_params = ActiveSupport::HashWithIndifferentAccess.new({ "title" => "Some Rubric", "criteria" => { "0" => { "ratings" => { "0" => { "points" => "5", "id" => "blank", "description" => "Full Marks" }, "1" => { "points" => "0", "id" => "blank_2", "description" => "No Marks" } }, "points" => "5", "long_description" => "", "id" => "", "description" => "Description of criterion" } }, "points_possible" => "5", "free_form_criterion_comments" => "0" })
      rubric_association_params = ActiveSupport::HashWithIndifferentAccess.new({ association_object: @course, hide_score_total: "0", use_for_grading: "0", purpose: "bookmark" })
      expect_any_instantiation_of(@course).not_to receive(:submissions)
      @rubric.update_with_association(@user, rubric_params, @course, rubric_association_params)
    end
  end

  describe "standalone reference ratings" do
    before :once do
      course_with_teacher(active_all: true)
      @student = student_in_course(course: @course, active_all: true).user
      @assignment = @course.assignments.create!(title: "Contest", points_possible: 20)
    end

    let(:reference) do
      { id: "ref", description: "Checklist", ignore_for_scoring: "1",
        ratings: { "0" => { id: "ready", description: "Ready", points: 10 } } }
    end

    def attach_rubric(criteria)
      rubric = @course.rubrics.build(user: @teacher)
      rubric.update_with_association(@teacher,
                                     { title: "Contest rubric", criteria: },
                                     @course,
                                     rubric_association_params_for_assignment(@assignment))
    end

    def assess(association, ratings)
      association.assess(user: @student,
                         assessor: @teacher,
                         artifact: @assignment.find_or_create_submission(@student),
                         assessment: ratings.merge(assessment_type: "grading")).reload
    end

    it "keeps the assignment maximum and manual grade when saving and reopening a reference rating" do
      @assignment.grade_student(@student, score: 17, grader: @teacher)
      association = attach_rubric("0" => reference)
      expect(association.reload.use_for_grading).to be true
      expect(association.rubric.points_possible).to eq 0
      expect(@assignment.reload.points_possible).to eq 20

      assessment = assess(association, criterion_ref: { rating_id: "ready", points: 10, comments: "Checked" })
      expect(assessment.data.first).to include(id: "ready", points: 10, comments: "Checked", ignore_for_scoring: true)
      expect(assessment.score).to be_nil
      expect(assessment.artifact.score).to eq 17
    end

    it "keeps a manual grade until scored input is supplied, including an explicit zero" do
      scored = { id: "work", description: "Accuracy", ignore_for_scoring: "0",
                 ratings: { "0" => { id: "correct", description: "Correct", points: 5 } } }
      association = attach_rubric("0" => reference, "1" => scored)
      expect(@assignment.reload.points_possible).to eq 5
      @assignment.grade_student(@student, score: 4, grader: @teacher)
      ratings = { criterion_ref: { rating_id: "ready", points: 10 } }
      assessment = assess(association, ratings)
      expect(assessment.artifact.score).to eq 4

      [3, 0].each do |points|
        updated = assess(association, ratings.merge(criterion_work: { points: }))
        expect(updated.id).to eq assessment.id
        expect(updated.score).to eq points
        expect(updated.artifact.score).to eq points
        expect(updated.data.first[:id]).to eq "ready"
      end
    end
  end

  describe "#assess" do
    let(:course) { Course.create! }
    let!(:first_teacher) { course_with_teacher(course:, active_all: true).user }
    let!(:second_teacher) { course_with_teacher(course:, active_all: true).user }
    let(:student) { student_in_course(course:, active_all: true).user }
    let(:assignment) { course.assignments.create!(submission_types: "online_text_entry") }
    let(:rubric) do
      course.rubrics.create! do |r|
        r.title = "rubric"
        r.user = first_teacher
        r.data = [{
          id: "stuff",
          description: "stuff",
          long_description: "",
          points: 1.0,
          ratings: [
            { description: "Full Marks", points: 1.0, id: "blank" },
            { description: "No Marks", points: 0.0, id: "blank_2" }
          ]
        }]
      end
    end
    let!(:rubric_association) do
      params = rubric_association_params_for_assignment(assignment)
      RubricAssociation.generate(first_teacher, rubric, course, params)
    end
    let(:submission) { assignment.submit_homework(student) }
    let(:assessment_params) { { assessment_type: "grading", criterion_stuff: { points: 1 } } }

    it "keeps a self assessment private to the submitter on a team assignment" do
      teammate = student_in_course(course:, active_all: true).user
      category = course.group_categories.create!(name: "Teams")
      team = category.groups.create!(context: course, name: "Team")
      team.add_user(student)
      team.add_user(teammate)
      assignment.update!(group_category: category, grade_group_students_individually: false)
      own_submission = assignment.find_or_create_submission(student)
      assessment = rubric_association.assess(user: student, assessor: student, artifact: own_submission,
                                             assessment: assessment_params.merge(assessment_type: "self_assessment"))

      expect(assessment).to be_persisted
      expect(rubric_association.rubric_assessments.pluck(:user_id)).to eq([student.id])
      expect(own_submission.reload.score).to be_nil
    end

    it "prevents a stale manual override from replacing a new rubric grade" do
      initial = submission.grading_revision
      rubric_association.assess(user: student, assessor: first_teacher, artifact: submission,
                                grading_revision: initial, assessment: assessment_params)
      expect do
        assignment.grade_student(student, grader: second_teacher, score: 0, grading_revision: initial)
      end.to raise_error(Submission::StaleGradingRevision)
      expect(submission.reload.score).to eq(1)
      assignment.grade_student(student, grader: second_teacher, score: 0, grading_revision: submission.grading_revision)
      expect(submission.reload.score).to eq(0)
    end

    it "checks a judge's preloaded submission against a concurrent manual override" do
      draft = Submission.find(submission.id)
      initial = draft.grading_revision
      assignment.grade_student(student, score: 0, grader: first_teacher)
      expect do
        rubric_association.assess(user: student, assessor: second_teacher, artifact: draft,
                                  grading_revision: initial, assessment: assessment_params)
      end.to raise_error(Submission::StaleGradingRevision)
      expect(submission.reload.score).to eq(0)
      expect(rubric_association.rubric_assessments).to be_empty
    end

    it "updates the assessor/grader if the second assessor is different than the first" do
      rubric_association.assess(user: student,
                                assessor: first_teacher,
                                artifact: submission,
                                assessment: assessment_params)

      assessment_params[:criterion_stuff][:points] = 0
      assessment = rubric_association.assess(user: student,
                                             assessor: second_teacher,
                                             artifact: submission,
                                             assessment: assessment_params)
      submission.reload

      expect(assessment.assessor).to eq(second_teacher)
      expect(submission.grader).to eq(second_teacher)
    end

    it "propagated hide_points value" do
      rubric_association.update!(hide_points: true)
      assessment = rubric_association.assess(user: student,
                                             assessor: first_teacher,
                                             artifact: submission,
                                             assessment: assessment_params)
      expect(assessment.hide_points).to be true
    end

    it "updates the rating description and id if not present in passed params" do
      assessment = rubric_association.assess(user: student,
                                             assessor: first_teacher,
                                             artifact: submission,
                                             assessment: assessment_params)
      expect(assessment.data[0][:id]).to eq "blank"
      expect(assessment.data[0][:description]).to eq "Full Marks"
    end
  end

  describe "create" do
    let(:root_account) { Account.default }

    it "sets the root_account_id using course context" do
      rubric_association_model
      expect(@rubric_association.root_account_id).to eq @course.root_account_id
    end

    it "sets the root_account_id using root account" do
      rubric_association_model({ context: root_account })
      expect(@rubric_association.root_account_id).to eq root_account.id
    end

    it "sets the root_account_id using sub account" do
      sub_account = root_account.sub_accounts.create!
      rubric_association_model({ context: sub_account })
      expect(@rubric_association.root_account_id).to eq sub_account.root_account_id
    end
  end

  describe "workflow_state" do
    before(:once) do
      @course = Course.create!
      @rubric = @course.rubrics.create!
      @association = RubricAssociation.create!(
        rubric: @rubric,
        association_object: @course,
        context: @course,
        purpose: "bookmark"
      )
    end

    it "is set to 'active' by default" do
      expect(@association).to be_active
    end

    it "gets set to 'deleted' when soft-deleted" do
      expect { @association.destroy }.to change {
        @association.workflow_state
      }.from("active").to("deleted")
    end
  end

  describe "#restore" do
    it "sets the workflow_state to 'active'" do
      course = Course.create!
      rubric = course.rubrics.create!
      association = RubricAssociation.create!(
        rubric:,
        association_object: course,
        context: course,
        purpose: "bookmark"
      )
      association.destroy
      expect { association.restore }.to change { association.workflow_state }.from("deleted").to("active")
    end
  end

  describe "restrict_quantitative_data" do
    before do
      course_with_teacher(active_course: true, active_user: true)
      @student = student_in_course(active_user: true).user

      assignment = @course.assignments.create!(
        title: "Test Assignment",
        submission_types: "online_text_entry"
      )

      rubric = @course.rubrics.create!
      @course_rubric_association = RubricAssociation.create!(
        rubric:,
        association_object: @course,
        context: @course,
        purpose: "bookmark"
      )
      @assignment_rubric_association = RubricAssociation.generate(@teacher, rubric, @course, rubric_association_params_for_assignment(assignment))
    end

    describe "is off" do
      it "with course_rubric_association to be false" do
        expect(@course_rubric_association.restrict_quantitative_data?(@teacher)).to be false
        expect(@course_rubric_association.restrict_quantitative_data?(@student)).to be false
        expect(@course_rubric_association.restrict_quantitative_data?).to be false
      end

      it "with assignment_rubric_association to be false" do
        expect(@assignment_rubric_association.restrict_quantitative_data?(@teacher)).to be false
        expect(@assignment_rubric_association.restrict_quantitative_data?(@student)).to be false
        expect(@assignment_rubric_association.restrict_quantitative_data?).to be false
      end
    end

    describe "is on" do
      before do
        @course.root_account.enable_feature!(:restrict_quantitative_data)
        @course.settings = @course.settings.merge(restrict_quantitative_data: true)
        @course.save!
      end

      it "with course_rubric_association to be false" do
        expect(@course_rubric_association.restrict_quantitative_data?(@teacher)).to be false
        expect(@course_rubric_association.restrict_quantitative_data?(@student)).to be false
        expect(@course_rubric_association.restrict_quantitative_data?).to be false
      end

      it "with assignment_rubric_association to be true" do
        expect(@assignment_rubric_association.restrict_quantitative_data?(@teacher)).to be true
        expect(@assignment_rubric_association.restrict_quantitative_data?(@student)).to be true
      end
    end
  end
end
