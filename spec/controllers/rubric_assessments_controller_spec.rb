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

describe RubricAssessmentsController do
  describe "POST 'create'" do
    it "rejects stale rubric comments even when the rubric does not set the grade" do
      course_with_teacher(active_all: true)
      second_judge = @course.enroll_teacher(User.create!, enrollment_state: "active").user
      student = @course.enroll_student(User.create!, enrollment_state: "active").user
      assignment = @course.assignments.create!(title: "Final")
      association = rubric_association_model(context: @course, association_object: assignment, purpose: "grading")
      association.update!(use_for_grading: false)
      submission = assignment.find_or_create_submission(student)
      initial = submission.grading_revision
      save = lambda do |judge, revision, comment|
        user_session(judge)
        post :create, params: {
          course_id: @course.id, rubric_association_id: association.id,
          originator: "speed_grader", grading_revision: revision,
          rubric_assessment: {
            user_id: student.id, assessment_type: "grading",
            criterion_crit1: { points: 5, comments: comment }
          }
        }
      end

      save.call(@teacher, initial, "First")
      expect(response).to be_successful
      current = response.headers.fetch("X-Grading-Revision")
      expect(json_parse(response.body).dig("artifact", "grading_revision")).to eq(current)
      save.call(second_judge, initial, "Stale")
      expect(response).to have_http_status(:conflict)
      assessment = association.rubric_assessments.sole
      expect(assessment.data.first[:comments]).to eq("First")

      save.call(second_judge, current, "Revised")
      expect(response).to be_successful
      expect(assessment.reload.assessor).to eq(second_judge)
      expect(assessment.data.first[:comments]).to eq("Revised")
      expect(submission.reload.score).to be_nil
    end

    it "requires authorization" do
      course_with_teacher(active_all: true)
      rubric_assessment_model(user: @user, context: @course)
      post "create", params: { course_id: @course.id, rubric_association_id: @rubric_association.id, rubric_assessment: { user_id: @user.to_param } }
      assert_unauthorized
    end

    it "assigns variables" do
      course_with_teacher_logged_in(active_all: true)
      rubric_assessment_model(user: @user, context: @course, purpose: "grading")
      post "create", params: { course_id: @course.id, rubric_association_id: @rubric_association.id, rubric_assessment: { user_id: @user.to_param, assessment_type: "grading" } }
      expect(response).to be_successful
    end

    it "does not pass invalid ids through to the database" do
      course_with_teacher_logged_in(active_all: true)
      assert_page_not_found do
        rubric_assessment_model(user: @user, context: @course, purpose: "grading")
        post "create", params: { course_id: @course.id,
                                 rubric_association_id: @rubric_association.id,
                                 rubric_assessment: { user_id: "garbage", assessment_type: "grading" } }
      end
    end
  end

  describe "GET 'export'" do
    it "downloads a file" do
      course_with_teacher_logged_in(active_all: true)
      rubric_assessment_model(user: @user, context: @course, purpose: "grading")
      get :export, params: {
        course_id: @course.id,
        assignment_id: @rubric_association.association_object.id,
        format: :json
      }

      expect(response).to be_successful
      expect(response.headers["Content-Type"]).to include("text/csv")
      expect(response.headers["Content-Disposition"]).to include("attachment")
      expect(response.headers["Content-Disposition"]).to include("export_rubric_assessments.csv")
    end
  end

  describe "PUT 'update'" do
    it "requires authorization" do
      course_with_teacher(active_all: true)
      rubric_assessment_model(user: @user, context: @course)
      put "update", params: { course_id: @course.id, rubric_association_id: @rubric_association.id, id: @rubric_assessment.id, rubric_assessment: { user_id: @user.to_param } }
      assert_unauthorized
    end

    it "assigns variables" do
      course_with_teacher_logged_in(active_all: true)
      rubric_assessment_model(user: @user, context: @course, purpose: "grading")
      put "update", params: { course_id: @course.id, rubric_association_id: @rubric_association.id, id: @rubric_assessment.id, rubric_assessment: { user_id: @user.to_param, assessment_type: "grading" } }
      expect(response).to be_successful
    end

    context "when submitting an assessment for a non-assignment" do
      let(:course) { Course.create! }
      let(:teacher) { User.create! }

      let(:rubric) do
        Rubric.create!(
          context: course,
          data: [
            {
              description: "Some criterion",
              points: 10,
              id: "crit1",
              ratings: [
                { description: "Good", points: 10, id: "rat1", criterion_id: "crit1" },
                { description: "Bad", points: 0, id: "rat2", criterion_id: "crit1" }
              ]
            }
          ]
        )
      end

      let(:rubric_association) do
        association_params = { association_object: course, use_for_grading: "1", purpose: "grading" }
        RubricAssociation.generate(teacher, rubric, course, association_params)
      end

      # This test is meant to provide some sort of blanket coverage for what
      # happens when we call the endpoint with a non-assignment association
      # object; namely, it crashes (and doesn't handle the error) because it
      # tries to call a method that only exists on Assignment.
      it "fails with an unhandled error" do
        user_session(teacher)

        params = {
          course_id: course.id.to_s,
          id: "",
          rubric_assessment: { user_id: teacher.id.to_s, assessment_type: "grading" },
          rubric_association_id: rubric_association.id.to_s
        }

        put(:update, params:)
        expect(response).not_to be_successful
      end
    end
  end

  describe "DELETE 'destroy'" do
    it "requires authorization" do
      course_with_teacher(active_all: true)
      rubric_assessment_model(user: @user, context: @course)
      delete "destroy", params: { course_id: @course.id, rubric_association_id: @rubric_association.id, id: @rubric_assessment.id }
      assert_unauthorized
    end

    it "deletes the assessment" do
      course_with_teacher_logged_in(active_all: true)
      rubric_assessment_model(user: @user, context: @course)
      delete "destroy", params: { course_id: @course.id, rubric_association_id: @rubric_association.id, id: @rubric_assessment.id }
      expect(response).to be_successful
      expect(assigns[:assessment]).to be_frozen
    end
  end

  describe "Assignment assessments" do
    it "follow:s actions from two teachers should only create one assessment" do
      setup_course_assessment
      post "create", params: { course_id: @course.id, rubric_association_id: @rubric_association.id, rubric_assessment: { user_id: @student1.to_param, assessment_type: "grading" } }
      expect(response).to be_successful
      @assessment = assigns[:assessment]
      expect(@assessment).not_to be_nil
      user_session(@teacher2)
      post "create", params: { course_id: @course.id, rubric_association_id: @rubric_association.id, rubric_assessment: { user_id: @student1.to_param, assessment_type: "grading" } }
      expect(response).to be_successful
      expect(assigns[:assessment]).to eql(@assessment)
    end

    it "does not allow assessing fellow students for a submission" do
      setup_course_assessment
      user_session(@student1)
      post "create", params: { course_id: @course.id, rubric_association_id: @rubric_association.id, rubric_assessment: { user_id: @student2.to_param, assessment_type: "grading" } }
      assert_unauthorized
    end
  end

  describe "user ID handling" do
    before do
      setup_course_assessment
    end

    let(:base_request_params) { { course_id: @course.id, rubric_association_id: @rubric_association.id } }

    context "when updating an existing assessment" do
      it "looks up the assessment by the passed-in ID" do
        request_params = base_request_params.merge(
          id: @rubric_assessment.id,
          rubric_assessment: { assessment_type: "grading" }
        )
        put "update", params: request_params
        expect(response).to be_successful
      end
    end

    context "when creating a new assessment" do
      it "accepts user IDs in the user_id field" do
        assessment_params = { user_id: @student1.id, assessment_type: "grading" }
        post "create", params: base_request_params.merge(rubric_assessment: assessment_params)
        expect(response).to be_successful
      end

      it "does not accept non-numerical IDs in the user_id field" do
        invalid_assessment_params = { user_id: "abcde", assessment_type: "grading" }
        post "create", params: base_request_params.merge(rubric_assessment: invalid_assessment_params)
        expect(response).to be_not_found
      end
    end
  end

  describe "student self assessments" do
    before do
      setup_assignment_self_assessment
      @assignment.update(rubric_self_assessment_enabled: true)
    end

    let(:base_request_params) { { course_id: @course.id, rubric_association_id: @rubric_association.id } }

    it "does not allow students to self assess other students" do
      user_session(@student2)
      assessment_params = { user_id: @student1.id, assessment_type: "self_assessment" }
      post "create", params: base_request_params.merge(rubric_assessment: assessment_params)
      assert_status(401)
    end

    it "does not allow a student to modify their own self assessment" do
      user_session(@student1)
      rubric_assessment_model(user: @student1, context: @course, association_object: @assignment, assessment_type: "self_assessment")
      assessment_params = { user_id: @student1.id, assessment_type: "self_assessment" }
      post "create", params: base_request_params.merge(rubric_assessment: assessment_params)
      assert_status(401)
    end

    it "does not allow a student to self assess if the assignment is not set up as a self assessment" do
      user_session(@student1)
      @assignment.update(rubric_self_assessment_enabled: false)
      assessment_params = { user_id: @student1.id, assessment_type: "self_assessment" }
      post "create", params: base_request_params.merge(rubric_assessment: assessment_params)
      assert_status(401)
    end

    it "does not allow a student to self assess if the assessment_type param is not 'self_assessment'" do
      user_session(@student1)
      assessment_params = { user_id: @student1.id, assessment_type: "grading" }
      post "create", params: base_request_params.merge(rubric_assessment: assessment_params)
      assert_status(401)
    end

    it "allows a student to create a self assessment" do
      user_session(@student1)
      assessment_params = { user_id: @student1.id, assessment_type: "self_assessment" }
      post "create", params: base_request_params.merge(rubric_assessment: assessment_params)
      expect(response).to be_successful
    end

    it "allows for multiple students to submit a self assessment" do
      user_session(@student1)
      assessment_params = { user_id: @student1.id, assessment_type: "self_assessment" }
      post "create", params: base_request_params.merge(rubric_assessment: assessment_params)
      expect(response).to be_successful

      user_session(@student2)
      assessment_params = { user_id: @student2.id, assessment_type: "self_assessment" }
      post "create", params: base_request_params.merge(rubric_assessment: assessment_params)
      expect(response).to be_successful
    end
  end

  def setup_course_assessment
    course_with_teacher_logged_in(active_all: true)
    @student1 = User.create!(name: "student 1", workflow_state: "registered")
    @student2 = User.create!(name: "student 2", workflow_state: "registered")
    @teacher2 = User.create!(name: "teacher 2", workflow_state: "registered")
    @course.enroll_student(@student1).accept!
    @course.enroll_student(@student2).accept!
    @course.enroll_teacher(@teacher2).accept!
    @assignment = @course.assignments.create!(title: "Some Assignment")
    rubric_assessment_model(user: @user, context: @course, association_object: @assignment, purpose: "grading")
  end

  def setup_assignment_self_assessment
    course_with_teacher_logged_in(active_all: true)
    @student1 = User.create!(name: "student 1", workflow_state: "registered")
    @student2 = User.create!(name: "student 2", workflow_state: "registered")
    @course.enroll_student(@student1).accept!
    @course.enroll_student(@student2).accept!
    @assignment = @course.assignments.create!(title: "Some Assignment", rubric_self_assessment_enabled: true)
    rubric_assessment_model(user: @user, context: @course, association_object: @assignment, purpose: "grading")
  end
end
