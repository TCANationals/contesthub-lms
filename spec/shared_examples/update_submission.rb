# frozen_string_literal: true

#
# Copyright (C) 2018 - present Instructure, Inc.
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

RSpec.shared_examples "a submission update action" do
  describe "PUT update" do
    it "requires authorization" do
      course_with_student(active_all: true)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
      @submission = @assignment.submit_homework(@user)
      @resource_pair = { id: @user.id }
      @params = { course_id: @course.id, assignment_id: @assignment.id, submission: { comment: "some comment" } }.merge(@resource_pair)
      put :update, params: @params
      assert_unauthorized
    end

    it "requires the right student" do
      course_with_student_logged_in(active_all: true)
      @user2 = User.create!(name: "some user")
      @course.enroll_user(@user2)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
      @submission = @assignment.submit_homework(@user2)
      @resource_pair = { id: @user2.id }
      @params = { course_id: @course.id, assignment_id: @assignment.id, submission: { comment: "some comment" } }.merge(@resource_pair)
      put :update, params: @params
      assert_unauthorized
    end

    describe "adding a comment" do
      let_once(:course) { Course.create! }
      let_once(:assignment) { course.assignments.create! }
      let_once(:student) { User.create! }
      let_once(:teacher) { User.create! }

      before(:once) do
        course.enroll_student(student)
        course.enroll_teacher(teacher)
      end

      it "allows updating homework to add comments" do
        submission = assignment.submit_homework(student)
        resource_pair = { id: student.id }
        params = { course_id: course.id, assignment_id: assignment.id, submission: { comment: "some comment" } }.merge(resource_pair)
        user_session(student)
        put(:update, params:)
        expect(response).to be_redirect
        expect(assigns[:submission]).to eql(submission)
        expect(assigns[:submission].submission_comments.length).to be 1
        expect(assigns[:submission].submission_comments.first.comment).to eql("some comment")
      end

      it "doesn't 500 when the comment is invalid" do
        submission = assignment.submit_homework(student)
        resource_pair = { id: student.id }
        params = { course_id: course.id, assignment_id: assignment.id, submission: { comment: "some comment", attempt: 99 } }.merge(resource_pair)
        user_session(student)
        put(:update, params:, format: :json)
        expect(response).to be_a_bad_request
        expect(json_parse(response.body).dig("errors", "base")).to eq "Update Failed"
      end

      it "teacher adding a comment posts the submission when assignment posts automatically" do
        assignment.ensure_post_policy(post_manually: false)
        submission = assignment.submit_homework(student)
        resource_pair = { id: student.id }
        params = { course_id: course.id, assignment_id: assignment.id, submission: { comment: "some comment" } }.merge(resource_pair)
        user_session(teacher)
        put(:update, params:)
        expect(submission.reload).to be_posted
      end

      it "teacher adding a comment does not post the submission when assignment posts manually" do
        assignment.ensure_post_policy(post_manually: true)
        submission = assignment.submit_homework(student)
        resource_pair = { id: student.id }
        params = { course_id: course.id, assignment_id: assignment.id, submission: { comment: "some comment" } }.merge(resource_pair)
        user_session(teacher)
        put(:update, params:)
        expect(submission.reload).not_to be_posted
      end

      it "teacher adding a comment to an unposted submission is hidden" do
        assignment.ensure_post_policy(post_manually: true)
        submission = assignment.submit_homework(student)
        resource_pair = { id: student.id }
        params = { course_id: course.id, assignment_id: assignment.id, submission: { comment: "some comment" } }.merge(resource_pair)
        user_session(teacher)
        put(:update, params:)
        expect(submission.reload.submission_comments.first).to be_hidden
      end

      it "teacher adding a comment to a posted submission is not hidden" do
        assignment.ensure_post_policy(post_manually: false)
        submission = assignment.submit_homework(student)
        resource_pair = { id: student.id }
        params = { course_id: course.id, assignment_id: assignment.id, submission: { comment: "some comment" } }.merge(resource_pair)
        user_session(teacher)
        put(:update, params:)
        expect(submission.reload.submission_comments.first).not_to be_hidden
      end
    end

    describe "quiz submissions" do
      let_once(:assignment) { course.assignments.create!(title: "quiz", submission_types: "online_quiz") }
      let_once(:course) { Course.create! }
      let_once(:resource_pair) { { id: student.id } }
      let_once(:student) { course.enroll_student(User.create!, enrollment_state: :active).user }
      let_once(:submission) { assignment.submissions.find_by(user: student) }
      let_once(:teacher) { course.enroll_teacher(User.create!, enrollment_state: :active).user }

      before(:once) do
        quiz = assignment.reload.quiz
        quiz_submission = quiz.generate_submission(student)
        quiz_submission.update!(workflow_state: "complete")
        quiz_submission.update_scores(fudge_points: 10.0, grader_id: teacher.id)
      end

      context "current user is student" do
        let(:current_user) { student }

        before do
          user_session(current_user)
        end

        it "renders the submission body with quiz submission data" do
          params = { assignment_id: assignment.id, course_id: course.id, submission: { comment: "hi" } }.merge(resource_pair)
          put :update, params:, format: :json
          submission_json = JSON.parse(response.body).find { |s| s["submission"]["id"] == submission.id }
          expect(submission_json["submission"]["body"]).to eq submission.reload.body
        end

        it "renders the submission body with quiz submission data, when updating What-If scores" do
          params = { assignment_id: assignment.id, course_id: course.id, submission: { student_entered_score: "2" } }.merge(resource_pair)
          put :update, params:, format: :json
          submission_json = JSON.parse(response.body)
          expect(submission_json["submission"]["body"]).to eq submission.reload.body
        end

        context "when assignment posts manually" do
          before do
            assignment.post_policy.update!(post_manually: true)
          end

          it "does not render the submission body when submission is unposted" do
            assignment.hide_submissions
            params = { assignment_id: assignment.id, course_id: course.id, submission: { comment: "hi" } }.merge(resource_pair)
            put :update, params:, format: :json
            submission_json = JSON.parse(response.body).find { |s| s["submission"]["id"] == submission.id }
            expect(submission_json["submission"]["body"]).to be_nil
          end

          it "does not render the submission body when updating What-If scores and submission is unposted" do
            assignment.hide_submissions
            params = { assignment_id: assignment.id, course_id: course.id, submission: { student_entered_score: "2" } }.merge(resource_pair)
            put :update, params:, format: :json
            submission_json = JSON.parse(response.body)
            expect(submission_json["submission"]["body"]).to be_nil
          end

          it "renders the submission body when submission is posted" do
            assignment.post_submissions
            params = { assignment_id: assignment.id, course_id: course.id, submission: { comment: "hi" } }.merge(resource_pair)
            put :update, params:, format: :json
            submission_json = JSON.parse(response.body).find { |s| s["submission"]["id"] == submission.id }
            expect(submission_json["submission"]["body"]).to be_present
          end

          it "renders the submission body when updating What-If scores and submission is posted" do
            assignment.post_submissions
            params = { assignment_id: assignment.id, course_id: course.id, submission: { student_entered_score: "2" } }.merge(resource_pair)
            put :update, params:, format: :json
            submission_json = JSON.parse(response.body)
            expect(submission_json["submission"]["body"]).to be_present
          end
        end
      end

      context "current user is teacher" do
        let(:current_user) { teacher }

        before do
          user_session(current_user)
        end

        it "renders the submission body with quiz submission data" do
          params = { assignment_id: assignment.id, course_id: course.id, submission: { comment: "hi" } }.merge(resource_pair)
          put :update, params:, format: :json
          submission_json = JSON.parse(response.body).find { |s| s["submission"]["id"] == submission.id }
          expect(submission_json["submission"]["body"]).to eq submission.reload.body
        end

        it "renders the submission body with quiz submission data, when updating What-If scores" do
          params = { assignment_id: assignment.id, course_id: course.id, submission: { student_entered_score: "2" } }.merge(resource_pair)
          put :update, params:, format: :json
          submission_json = JSON.parse(response.body)
          expect(submission_json["submission"]["body"]).to eq submission.reload.body
        end

        context "when assignment posts manually" do
          before do
            assignment.post_policy.update!(post_manually: true)
          end

          it "renders the submission body when submission is unposted" do
            params = { assignment_id: assignment.id, course_id: course.id, submission: { comment: "hi" } }.merge(resource_pair)
            put :update, params:, format: :json
            submission_json = JSON.parse(response.body).find { |s| s["submission"]["id"] == submission.id }
            expect(submission_json["submission"]["body"]).to be_present
          end

          it "renders the submission body when updating What-If scores and submission is unposted" do
            params = { assignment_id: assignment.id, course_id: course.id, submission: { student_entered_score: "2" } }.merge(resource_pair)
            put :update, params:, format: :json
            submission_json = JSON.parse(response.body)
            expect(submission_json["submission"]["body"]).to be_present
          end
        end
      end
    end

    it "allows a non-enrolled admin to add comments" do
      course_with_student_logged_in(active_all: true)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
      @submission = @assignment.submit_homework(@user)
      site_admin_user
      user_session(@user)
      @resource_pair = { id: @student.id }
      @params = { course_id: @course.id, assignment_id: @assignment.id, submission: { comment: "some comment" } }.merge(@resource_pair)
      put :update, params: @params
      expect(response).to be_redirect
      expect(assigns[:submission]).to eql(@submission)
      expect(assigns[:submission].submission_comments.length).to be 1
      expect(assigns[:submission].submission_comments.first.comment).to eql("some comment")
      expect(assigns[:submission].submission_comments.first).not_to be_hidden
    end

    it "allows a non-enrolled admin to add comments on an unposted submission" do
      course_with_student_logged_in(active_all: true)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
      @assignment.ensure_post_policy(post_manually: true)
      @submission = @assignment.submit_homework(@user)
      @assignment.save!
      site_admin_user
      user_session(@user)
      @resource_pair = { id: @student.id }
      @params = { course_id: @course.id, assignment_id: @assignment.id, submission: { comment: "some comment" } }.merge(@resource_pair)
      put :update, params: @params
      expect(response).to be_redirect
      expect(assigns[:submission]).to eql(@submission)
      expect(assigns[:submission].submission_comments.length).to be 1
      expect(assigns[:submission].submission_comments.first.comment).to eql("some comment")
      expect(assigns[:submission].submission_comments.first).to be_hidden
    end

    it "comments as the current user for all submissions in the group" do
      course_with_student_logged_in(active_all: true)
      @u1 = @user
      student_in_course(course: @course)
      @u2 = @user
      @assignment = @course.assignments.create!(
        title: "some assignment",
        submission_types: "online_url,online_upload",
        group_category: GroupCategory.create!(name: "groups", context: @course),
        grade_group_students_individually: true
      )
      @group = @assignment.group_category.groups.create!(name: "g1", context: @course)
      @group.users << @u1
      @group.users << @user
      @submission = @u1.submissions.find_by!(assignment: @assignment)
      @resource_pair = { id: @u1.id }
      @params = { course_id: @course.id, assignment_id: @assignment.id, submission: { comment: "some comment", group_comment: "1" } }.merge(@resource_pair)
      put :update, params: @params
      subs = @assignment.submissions
      expect(subs.size).to eq 2
      subs.each do |s|
        expect(s.submission_comments.size).to eq 1
        expect(s.submission_comments.first.author).to eq @u1
      end
    end

    it "allows attaching files to the comment" do
      course_with_student_logged_in(active_all: true)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
      @submission = @assignment.submit_homework(@user)
      data1 = fixture_file_upload("docs/doc.doc", "application/msword", binary: true)
      data2 = fixture_file_upload("docs/txt.txt", "text/plain", binary: true)
      @resource_pair = { id: @user.id }
      @params = {
        course_id: @course.id,
        assignment_id: @assignment.id,
        submission: { comment: "some comment" },
        attachments: { "0" => { uploaded_data: data1 }, "1" => { uploaded_data: data2 } }
      }.merge(@resource_pair)

      put :update, params: @params
      expect(response).to be_redirect
      expect(assigns[:submission]).to eql(@submission)
      expect(assigns[:submission].submission_comments.length).to be 1
      expect(assigns[:submission].submission_comments.first.comment).to eql("some comment")
      expect(assigns[:submission].submission_comments.first.attachments.length).to be 2
      expect(assigns[:submission].submission_comments.first.attachments.map(&:display_name)).to include("doc.doc")
      expect(assigns[:submission].submission_comments.first.attachments.map(&:display_name)).to include("txt.txt")
    end

    it "stores comment files in instfs if instfs is enabled" do
      uuid = "1234-abcd"
      allow(InstFS).to receive_messages(enabled?: true, direct_upload: uuid)
      course_with_student_logged_in(active_all: true)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
      @submission = @assignment.submit_homework(@user)
      data = fixture_file_upload("docs/txt.txt", "text/plain", binary: true)
      @resource_pair = { id: @user.id }
      @params = {
        course_id: @course.id,
        assignment_id: @assignment.id,
        submission: { comment: "some comment" },
        attachments: { "0" => { uploaded_data: data } }
      }.merge(@resource_pair)

      put :update, params: @params
      expect(assigns[:submission].submission_comments.first.attachments.first.instfs_uuid).to eql(uuid)
    end

    describe "allows a teacher to add draft comments to a submission" do
      before do
        course_with_teacher(active_all: true)
        @student = student_in_course.user
        assignment = @course.assignments.create!(title: "Assignment #1", submission_types: "online_url,online_upload")
        @submission = @student.submissions.find_by!(assignment:)

        user_session(@teacher)
        @resource_pair = { id: @student.id }
        @test_params = {
          course_id: @course.id,
          assignment_id: assignment.id,
          submission: {
            comment: "Comment #1",
          }
        }.merge(@resource_pair)
      end

      it "when draft_comment is true" do
        test_params = @test_params
        test_params[:submission][:draft_comment] = true

        expect { put :update, params: test_params }.to change { SubmissionComment.draft.count }.by(1)
      end

      it "except when draft_comment is nil" do
        test_params = @test_params
        test_params[:submission].delete(:draft_comment)

        expect { put :update, params: test_params }.to change(SubmissionComment, :count).by(1)
        expect { put :update, params: test_params }.not_to change { SubmissionComment.draft.count }
      end

      it "except when draft_comment is false" do
        test_params = @test_params
        test_params[:submission][:draft_comment] = false

        expect { put :update, params: test_params }.to change(SubmissionComment, :count).by(1)
        expect { put :update, params: test_params }.not_to change { SubmissionComment.draft.count }
      end
    end

    describe "renders json" do
      before do
        course_with_student_and_submitted_homework
        @submission.update!(score: 10)
      end

      let(:body) { JSON.parse(response.body)["submission"] }

      it "renders json with scores for teachers" do
        user_session(@teacher)
        @resource_pair = { id: @user.id }
        @params = { course_id: @course.id, assignment_id: @assignment.id, submission: { student_entered_score: "2" } }.merge(@resource_pair)
        put :update, params: @params, format: :json
        expect(body["id"]).to eq @submission.id
        expect(body["score"]).to eq 10
        expect(body["grade"]).to eq "10"
        expect(body["published_grade"]).to eq "10"
        expect(body["published_score"]).to eq 10
      end

      it "renders json with scores for students" do
        user_session(@student)
        @resource_pair = { id: @user.id }
        @params = { course_id: @course.id, assignment_id: @assignment.id, submission: { student_entered_score: "2" } }.merge(@resource_pair)
        put :update, params: @params, format: :json
        expect(body["id"]).to eq @submission.id
        expect(body["score"]).to eq 10
        expect(body["grade"]).to eq "10"
        expect(body["published_grade"]).to eq "10"
        expect(body["published_score"]).to eq 10
      end

      it "renders json with scores for teachers for unposted submissions" do
        @assignment.ensure_post_policy(post_manually: true)
        @resource_pair = { id: @user.id }
        @params = { course_id: @course.id, assignment_id: @assignment.id, submission: { student_entered_score: "2" } }.merge(@resource_pair)
        put :update, params: @params, format: :json
        expect(body["id"]).to eq @submission.id
        expect(body["score"]).to eq 10
        expect(body["grade"]).to eq "10"
        expect(body["published_grade"]).to eq "10"
        expect(body["published_score"]).to eq 10
      end

      it "renders json without scores for students for unposted submissions" do
        user_session(@student)
        @assignment.ensure_post_policy(post_manually: true)
        @resource_pair = { id: @user.id }
        @params = { course_id: @course.id, assignment_id: @assignment.id, submission: { student_entered_score: "2" } }.merge(@resource_pair)
        put :update, params: @params, format: :json
        expect(body["id"]).to eq @submission.id
        expect(body["score"]).to be_nil
        expect(body["grade"]).to be_nil
        expect(body["published_grade"]).to be_nil
        expect(body["published_score"]).to be_nil
      end

    end

    it "allows setting 'student_entered_grade'" do
      course_with_student_logged_in(active_all: true)
      @assignment = @course.assignments.create!(title: "some assignment",
                                                submission_types: "online_url,online_upload")
      @submission = @assignment.submit_homework(@user)
      @resource_pair = { id: @user.id }
      @params = { course_id: @course.id, assignment_id: @assignment.id, submission: { student_entered_score: "2" } }.merge(@resource_pair)
      put :update, params: @params, format: :json
      expect(@submission.reload.student_entered_score).to eq 2.0
    end

    it "rounds 'student_entered_grade'" do
      course_with_student_logged_in(active_all: true)
      @assignment = @course.assignments.create!(title: "some assignment",
                                                submission_types: "online_url,online_upload")
      @submission = @assignment.submit_homework(@user)
      @resource_pair = { id: @user.id }
      @params = { course_id: @course.id, assignment_id: @assignment.id, submission: { student_entered_score: "2.0000000020" } }.merge(@resource_pair)
      put :update, params: @params, format: :json
      expect(@submission.reload.student_entered_score).to eq 2.0
    end

    it "changing student_entered_grade for a quiz does not change the workflow_state of a submission" do
      course_with_student_logged_in(active_all: true)
      assignment = @course.assignments.create!(workflow_state: :published, submission_types: :online_quiz)
      quiz = Quizzes::Quiz.find_by!(assignment_id: assignment)
      quiz_submission = quiz.generate_submission(@user).complete!
      quiz_submission.update_column(:workflow_state, :pending_review)
      @submission = @student.submissions.find_by!(assignment:)
      @resource_pair = { id: @user.id }
      @params = { course_id: @course.id, assignment_id: assignment.id, submission: { student_entered_score: "2" } }.merge(@resource_pair)
      put :update, params: @params, format: :json
      expect(quiz_submission.submission.reload).not_to be_pending_review
    end

  end
end
