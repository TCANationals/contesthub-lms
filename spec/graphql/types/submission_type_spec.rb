# frozen_string_literal: true

#
# Copyright (C) 2017 - present Instructure, Inc.
#
# This file is part of Canvas.
#
# Canvas is free software: you can redistribute it and/or modify it under the
# terms of the GNU Affero General Public License as published by the Free
# Software Foundation, version 3 of the License.
#
# Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
# WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
# A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
# details.
#
# You should have received a copy of the GNU Affero General Public License
# along with this program.  If not, see <http://www.gnu.org/licenses/>.
#

require_relative "../graphql_spec_helper"

describe Types::SubmissionType do
  before(:once) do
    student_in_course(active_all: true)
    @assignment = @course.assignments.create!(name: "asdf", submission_types: "online_text_entry", points_possible: 10)
    @submission = @assignment.grade_student(@student, score: 8, grader: @teacher, student_entered_score: 13).first
  end

  let(:submission_type) { GraphQLTypeTester.new(@submission, current_user: @teacher, request: ActionDispatch::TestRequest.create) }
  let(:submission_type_for_student) { GraphQLTypeTester.new(@submission, current_user: @student, request: ActionDispatch::TestRequest.create) }

  it "works" do
    expect(submission_type.resolve("user { _id }")).to eq @student.id.to_s
    expect(submission_type.resolve("userId")).to eq @student.id.to_s
    expect(submission_type.resolve("excused")).to be false
    expect(submission_type.resolve("assignment { _id }")).to eq @assignment.id.to_s
    expect(submission_type.resolve("assignmentId")).to eq @assignment.id.to_s
    expect(submission_type.resolve("redoRequest")).to eq @submission.redo_request?
    expect(submission_type.resolve("cachedDueDate")).to eq @submission.cached_due_date
    expect(submission_type.resolve("secondsLate")).to eq @submission.seconds_late
    expect(submission_type.resolve("studentEnteredScore")).to eq @submission.student_entered_score
  end

  it "keeps the SpeedGrader setting private" do
    @submission.update!(graded_anonymously: true)
    expect(submission_type.resolve("gradedAnonymously")).to be true
    expect(submission_type_for_student.resolve("gradedAnonymously")).to be_nil
  end

  it "requires read permission" do
    other_student = student_in_course(active_all: true).user
    expect(submission_type.resolve("_id", current_user: other_student)).to be_nil
  end

  describe "last_commented_by_user_at" do
    it "returns the timestamp of the last comment by the current user" do
      now = Time.zone.now
      Timecop.freeze(3.hours.ago(now)) { @submission.submission_comments.create!(comment: "hi from teacher", author: @teacher) }
      Timecop.freeze(2.hours.ago(now)) { @submission.submission_comments.create!(comment: "hi sooner from teacher", author: @teacher) }
      Timecop.freeze(1.hour.ago(now)) { @submission.submission_comments.create!(comment: "hi soonest from student", author: @student) }

      expect(submission_type.resolve("lastCommentedByUserAt")).to eq 2.hours.ago(now).iso8601
    end

    it "returns null if the user has no comments" do
      expect(submission_type.resolve("lastCommentedByUserAt")).to be_nil
    end
  end

  describe "posted" do
    it "returns the posted status of the submission" do
      @submission.update!(posted_at: nil)
      expect(submission_type.resolve("posted")).to be false
      @submission.update!(posted_at: Time.zone.now)
      expect(submission_type.resolve("posted")).to be true
    end
  end

  describe "read state" do
    it "returns unread when user has not read the submission" do
      @submission.change_read_state("unread", @teacher)
      expect(submission_type.resolve("readState")).to eq "unread"
    end

    it "returns read when user has read the submission" do
      @submission.change_read_state("read", @teacher)
      expect(submission_type.resolve("readState")).to eq "read"
    end
  end

  describe "posted_at" do
    it "returns the posted_at of the submission" do
      now = Time.zone.now.change(usec: 0)
      @submission.update!(posted_at: now)
      posted_at = Time.zone.parse(submission_type.resolve("postedAt"))
      expect(posted_at).to eq now
    end
  end

  describe "sticker" do
    let(:sticker) { type.resolve("sticker") }

    before { @submission.update!(sticker: "trophy") }

    context "as a student" do
      let(:type) { submission_type_for_student }

      it "returns the sticker for posted submissions" do
        expect(sticker).to eq "trophy"
      end

      it "does not return the sticker for unposted submissions" do
        @assignment.hide_submissions
        expect(sticker).to be_nil
      end
    end

    context "as a teacher" do
      let(:type) { submission_type }

      it "returns the sticker for posted submissions" do
        expect(sticker).to eq "trophy"
      end

      it "returns the sticker for unposted submissions" do
        @assignment.hide_submissions
        expect(sticker).to eq "trophy"
      end
    end
  end

  describe "hide_grade_from_student" do
    it "returns true for hide_grade_from_student" do
      @assignment.mute!
      expect(submission_type.resolve("hideGradeFromStudent")).to be true
    end

    it "returns false for hide_grade_from_student" do
      expect(submission_type.resolve("hideGradeFromStudent")).to be false
    end
  end

  describe "custom_grade_status" do
    before do
      custom_grade_status = CustomGradeStatus.create!(name: "foo", color: "#FFE8E5", root_account_id: Account.default.id, created_by_id: @teacher.id)
      @submission.update!(custom_grade_status_id: custom_grade_status.id)
    end

    it "returns the custom grade status" do
      expect(submission_type.resolve("customGradeStatus")).to eq "foo"
    end
  end

  describe "status_tag" do
    let(:status_tag) { submission_type.resolve("statusTag") }

    it "returns 'custom' when the submission has a custom grade status" do
      custom_grade_status = @submission.root_account.custom_grade_statuses.create!(
        name: "Potato",
        color: "#FFE8E5",
        created_by: @teacher
      )

      @submission.update!(custom_grade_status:)
      expect(status_tag).to eq "custom"
    end

    it "returns 'excused' when the submission is excused" do
      @submission.update!(excused: true)
      expect(status_tag).to eq "excused"
    end

    it "returns 'late' when the submission is marked late" do
      @submission.update!(late_policy_status: :late)
      expect(status_tag).to eq "late"
    end

    it "returns 'late' when the submission is naturally late" do
      @assignment.update!(due_at: 1.day.ago)
      @assignment.submit_homework(@student, body: "foo")
      expect(status_tag).to eq "late"
    end

    it "returns 'extended' when the submission is extended" do
      @submission.update!(late_policy_status: :extended)
      expect(status_tag).to eq "extended"
    end

    it "returns 'missing' when the submission is marked missing" do
      @submission.update!(late_policy_status: :missing)
      expect(status_tag).to eq "missing"
    end

    it "returns 'missing' when the submission is naturally missing" do
      @assignment.update!(due_at: 1.day.ago)
      # graded submission's aren't considered missing, so we need to ungrade it
      @submission.update!(score: nil, grader: nil)
      expect(status_tag).to eq "missing"
    end

    it "returns 'none' when the submission is marked 'none'" do
      @assignment.update!(due_at: 1.day.ago)
      @assignment.submit_homework(@student, body: "foo")
      # the submission is naturally late, but marked as "none"
      @submission.update!(late_policy_status: :none)
      expect(status_tag).to eq "none"
    end

    it "returns 'none' when the submission has no special status" do
      expect(status_tag).to eq "none"
    end
  end

  describe "status" do
    let(:status) { submission_type.resolve("status") }

    it "returns the custom status name when the submission has a custom grade status" do
      custom_grade_status = @submission.root_account.custom_grade_statuses.create!(
        name: "Potato",
        color: "#FFE8E5",
        created_by: @teacher
      )

      @submission.update!(custom_grade_status:)
      expect(status).to eq "Potato"
    end

    it "returns 'Excused' when the submission is excused" do
      @submission.update!(excused: true)
      expect(status).to eq "Excused"
    end

    it "returns 'Late' when the submission is late" do
      @submission.update!(late_policy_status: :late)
      expect(status).to eq "Late"
    end

    it "returns 'Extended' when the submission is extended" do
      @submission.update!(late_policy_status: :extended)
      expect(status).to eq "Extended"
    end

    it "returns 'Missing' when the submission is missing" do
      @submission.update!(late_policy_status: :missing)
      expect(status).to eq "Missing"
    end

    it "returns 'None' when the submission has no special status" do
      expect(status).to eq "None"
    end
  end

  describe "grading period id" do
    it "returns the grading period id" do
      grading_period_group = GradingPeriodGroup.create!(title: "foo", course_id: @course.id)
      grading_period = GradingPeriod.create!(title: "foo", start_date: 1.day.ago, end_date: 1.day.from_now, grading_period_group_id: grading_period_group.id)
      assignment = @course.assignments.create! name: "asdf", points_possible: 10
      submission = assignment.grade_student(@student, score: 8, grader: @teacher).first
      submission.update!(grading_period_id: grading_period.id)
      submission_type = GraphQLTypeTester.new(submission, current_user: @teacher)

      expect(submission_type.resolve("gradingPeriodId")).to eq grading_period.id.to_s
    end
  end

  describe "unread_comment_count" do
    let(:valid_submission_comment_attributes) { { comment: "some comment" } }

    it "returns 0 if the submission is read" do
      @submission.mark_read(@teacher)
      submission_unread_count = submission_type.resolve("unreadCommentCount")
      expect(submission_unread_count).to eq 0
    end

    it "returns unread count if the submission is unread" do
      @submission.mark_unread(@teacher)
      @submission.submission_comments.create!(valid_submission_comment_attributes)
      @submission.submission_comments.create!(valid_submission_comment_attributes)
      @submission.submission_comments.create!(valid_submission_comment_attributes)
      submission_unread_count = submission_type.resolve("unreadCommentCount")
      expect(submission_unread_count).to eq 3
    end

    it "returns 0 if the submission is unread and all comments are read" do
      comment = @submission.submission_comments.create!(valid_submission_comment_attributes)
      comment.mark_read!(@teacher)
      @submission.mark_unread(@teacher)
      submission_unread_count = submission_type.resolve("unreadCommentCount")
      expect(submission_unread_count).to eq 0
    end

    it "treats submission comments for attempt nil, 0, and 1 as the same" do
      @submission.submission_comments.create!(comment: "foo", attempt: nil)
      @submission.submission_comments.create!(comment: "foo", attempt: 0)
      @submission.submission_comments.create!(comment: "foo", attempt: 1)
      submission_unread_count = submission_type.resolve("unreadCommentCount")
      expect(submission_unread_count).to eq 3
    end

    it "only displays unread count for the given submission attempt" do
      @submission.attempt = 2
      @submission.save!
      @submission.submission_comments.create!(comment: "foo", attempt: nil)
      @submission.submission_comments.create!(comment: "foo", attempt: 0)
      @submission.submission_comments.create!(comment: "foo", attempt: 1)
      @submission.submission_comments.create!(comment: "foo", attempt: 2)
      submission_unread_count = submission_type.resolve("unreadCommentCount")
      expect(submission_unread_count).to eq 1
    end
  end

  describe "score and grade" do
    context "muted assignment" do
      before { @assignment.mute! }

      it "returns score/grade for teachers when assignment is muted" do
        expect(submission_type.resolve("score", current_user: @teacher)).to eq @submission.score
        expect(submission_type.resolve("grade", current_user: @teacher)).to eq @submission.grade
        expect(submission_type.resolve("enteredScore", current_user: @teacher)).to eq @submission.entered_score
        expect(submission_type.resolve("enteredGrade", current_user: @teacher)).to eq @submission.entered_grade
        expect(submission_type.resolve("deductedPoints", current_user: @teacher)).to eq @submission.points_deducted
      end

      it "doesn't return score/grade for students when assignment is muted" do
        expect(submission_type.resolve("score", current_user: @student)).to be_nil
        expect(submission_type.resolve("grade", current_user: @student)).to be_nil
        expect(submission_type.resolve("enteredScore", current_user: @student)).to be_nil
        expect(submission_type.resolve("enteredGrade", current_user: @student)).to be_nil
        expect(submission_type.resolve("deductedPoints", current_user: @student)).to be_nil
      end
    end

    context "regular assignment" do
      it "returns the score and grade for authorized users" do
        expect(submission_type.resolve("score", current_user: @student)).to eq @submission.score
        expect(submission_type.resolve("grade", current_user: @student)).to eq @submission.grade
        expect(submission_type.resolve("enteredScore", current_user: @student)).to eq @submission.entered_score
        expect(submission_type.resolve("enteredGrade", current_user: @student)).to eq @submission.entered_grade
        expect(submission_type.resolve("deductedPoints", current_user: @student)).to eq @submission.points_deducted
      end

      it "returns nil for unauthorized users" do
        @student2 = student_in_course(active_all: true).user
        expect(submission_type.resolve("score", current_user: @student2)).to be_nil
        expect(submission_type.resolve("grade", current_user: @student2)).to be_nil
        expect(submission_type.resolve("enteredScore", current_user: @student)).to be_nil
        expect(submission_type.resolve("enteredGrade", current_user: @student)).to be_nil
        expect(submission_type.resolve("deductedPoints", current_user: @student)).to be_nil
      end
    end
  end

  describe "body" do
    before do
      allow(GraphQLHelpers::UserContent).to receive(:process).and_return("bad")
    end

    context "for a quiz" do
      let(:quiz) do
        quiz_with_submission
        @quiz
      end
      let(:assignment) { quiz.assignment }
      let(:submission) { assignment.submission_for_student(@student) }

      let(:submission_type_for_student) { GraphQLTypeTester.new(submission, current_user: @student) }
      let(:submission_type_for_teacher) { GraphQLTypeTester.new(submission, current_user: @teacher) }

      before do
        assignment.hide_submissions
      end

      context "when the quiz is not posted" do
        it "returns nil for users who cannot read the grade" do
          expect(submission_type_for_student.resolve("body")).to be_nil
        end

        it "returns a value for users who can read the grade" do
          expect(submission_type_for_teacher.resolve("body")).to eq "bad"
        end
      end

      it "returns the value of the body for a posted quiz" do
        assignment.post_submissions
        expect(submission_type_for_student.resolve("body")).to eq "bad"
      end
    end

    it "returns the value of the body for a non-quiz assignment" do
      @submission.update!(body: "bad")
      submission_type = GraphQLTypeTester.new(@submission, current_user: @student)
      expect(submission_type.resolve("body")).to eq "bad"
    end
  end

  describe "submissionStatus" do
    before do
      quiz_with_submission
      @quiz_assignment = @quiz.assignment
      @quiz_submission = @quiz_assignment.submission_for_student(@student)
    end

    let(:submission_type_quiz) { GraphQLTypeTester.new(@quiz_submission, current_user: @teacher) }

    it "contains submissionStatus field" do
      expect(submission_type.resolve("submissionStatus")).to eq "unsubmitted"
    end

    it "preloads quiz type assignments" do
      expect(submission_type_quiz.resolve("submissionStatus")).to eq "submitted"
    end
  end

  describe "late policy" do
    it "shows late policy" do
      @submission.update!(late_policy_status: :missing)
      expect(submission_type.resolve("latePolicyStatus")).to eq "missing"
    end
  end

  describe "#attempt" do
    it "shows the attempt" do
      @submission.update_column(:attempt, 1) # bypass infer_values callback
      expect(submission_type.resolve("attempt")).to eq 1
    end

    it "translates nil in the database to 0 in graphql" do
      @submission.update_column(:attempt, nil) # bypass infer_values callback
      expect(submission_type.resolve("attempt")).to eq 0
    end
  end

  describe "submission comments" do
    before(:once) do
      @submission.update_column(:attempt, 2) # bypass infer_values callback
      @comment1 = @submission.add_comment(author: @teacher, comment: "test1", attempt: 1)
      @comment2 = @submission.add_comment(author: @teacher, comment: "test2", attempt: 2)
    end

    it "will allow comments to be sorted in ascending order" do
      @comment3 = @submission.add_comment(author: @teacher, comment: "test3", attempt: 2)
      expect(
        submission_type.resolve("commentsConnection(sortOrder: asc) { nodes { _id }}")
      ).to eq [@comment2.id.to_s, @comment3.id.to_s]
    end

    it "will allow comments to be sorted in descending order" do
      @comment3 = @submission.add_comment(author: @teacher, comment: "test3", attempt: 2)
      expect(
        submission_type.resolve("commentsConnection(sortOrder: desc) { nodes { _id }}")
      ).to eq [@comment3.id.to_s, @comment2.id.to_s]
    end

    it "will only be shown for the current submission attempt by default" do
      expect(
        submission_type.resolve("commentsConnection { nodes { _id }}")
      ).to eq [@comment2.id.to_s]
    end

    it "will show comments for a given attempt using the target_attempt argument" do
      expect(
        submission_type.resolve("commentsConnection(filter: {forAttempt: 1}) { nodes { _id }}")
      ).to eq [@comment1.id.to_s]
    end

    it "will show all comments for all attempts if all_comments is true" do
      expect(
        submission_type.resolve("commentsConnection(filter: {allComments: true}) { nodes { _id }}")
      ).to eq [@comment1.id.to_s, @comment2.id.to_s]
    end

    it "will combine comments for attempt nil, 0, and 1" do
      @comment0 = @submission.add_comment(author: @teacher, comment: "test1", attempt: 0)
      @commentNil = @submission.add_comment(author: @teacher, comment: "test1", attempt: nil)

      2.times do |i|
        expect(
          submission_type.resolve("commentsConnection(filter: {forAttempt: #{i}}) { nodes { _id }}")
        ).to eq [@comment1.id.to_s, @comment0.id.to_s, @commentNil.id.to_s]
      end
    end

    it "will only return published drafts" do
      @submission.add_comment(author: @teacher, comment: "test3", attempt: 2, draft_comment: true)
      expect(
        submission_type.resolve("commentsConnection { nodes { _id }}")
      ).to eq [@comment2.id.to_s]
    end

    it "requires permission" do
      other_course_student = student_in_course(course: course_factory).user
      expect(
        submission_type.resolve("commentsConnection { nodes { _id }}", current_user: other_course_student)
      ).to be_nil
    end

    context "draft comments" do
      before(:once) do
        @draft_comment = @submission.add_comment(author: @teacher, comment: "draft", draft_comment: true)
      end

      it "returns draft comments for the current user" do
        expect(
          submission_type.resolve("commentsConnection(includeDraftComments: true) { nodes { _id }}")
        ).to eq [@comment2.id.to_s, @draft_comment.id.to_s]
      end

      it "does not return draft comments for other users" do
        other_teacher = teacher_in_course(course: @course).user
        expect(
          submission_type.resolve("commentsConnection { nodes { _id }}", current_user: other_teacher)
        ).to eq [@comment2.id.to_s]
      end

      it "does not return draft comments from other users by default when expecting drafts" do
        other_teacher = teacher_in_course(course: @course).user
        expect(
          submission_type.resolve("commentsConnection(includeDraftComments: true) { nodes { _id }}", current_user: other_teacher)
        ).to eq [@comment2.id.to_s]
      end

      it "returns draft comments from other teachers when includeDraftsFromOthers is true" do
        other_teacher = teacher_in_course(course: @course).user
        expect(
          submission_type.resolve("commentsConnection(includeDraftComments: true, includeDraftsFromOthers: true) { nodes { _id }}", current_user: other_teacher)
        ).to eq [@comment2.id.to_s, @draft_comment.id.to_s]
      end

      it "does not return draft comments from other teachers for students even with includeDraftsFromOthers" do
        expect(
          submission_type.resolve("commentsConnection(includeDraftComments: true, includeDraftsFromOthers: true) { nodes { _id }}", current_user: @student)
        ).to eq [@comment2.id.to_s]
      end
    end

    context "status filter argument" do
      before(:once) do
        @filter_student = student_in_course(course: @course, active_all: true).user
        @teacher2 = teacher_in_course(course: @course, active_all: true).user
        @filter_submission = @assignment.submit_homework(@filter_student, body: "student work")
        @teacher_comment = @filter_submission.add_comment(author: @teacher, comment: "teacher comment")
        @teacher_draft = @filter_submission.add_comment(author: @teacher, comment: "teacher draft", draft_comment: true)
        @teacher2_comment = @filter_submission.add_comment(author: @teacher2, comment: "teacher2 comment")
        @teacher2_draft = @filter_submission.add_comment(author: @teacher2, comment: "teacher2 draft", draft_comment: true)
        @student_comment = @filter_submission.add_comment(author: @filter_student, comment: "student comment")
      end

      it "returns published comments for student with status ALL" do
        result = GraphQLTypeTester.new(@filter_submission, current_user: @filter_student).resolve(
          "commentsConnection(filter: { status: [ALL] }) { nodes { _id } }"
        )

        visible_comments = @filter_submission.visible_submission_comments_for(@filter_student)
        expect(result).to match_array(visible_comments.map { |c| c.id.to_s })
      end

      it "returns published and draft comments for teacher with status ALL" do
        result = GraphQLTypeTester.new(@filter_submission, current_user: @teacher).resolve(
          "commentsConnection(filter: { status: [ALL] }) { nodes { _id } }"
        )

        visible_comments = @filter_submission.visible_submission_comments_for(@teacher)
        expect(result).to match_array(visible_comments.map { |c| c.id.to_s })
      end

      it "delegates to visible_submission_comments_for when status is ALL" do
        expect_any_instance_of(Submission).to receive(:visible_submission_comments_for).with(@teacher).and_call_original

        GraphQLTypeTester.new(@filter_submission, current_user: @teacher).resolve(
          "commentsConnection(filter: { status: [ALL] }) { nodes { _id } }"
        )
      end

      it "falls back to published comments only when status array is empty" do
        result = GraphQLTypeTester.new(@filter_submission, current_user: @teacher).resolve(
          "commentsConnection(filter: { status: [] }) { nodes { _id } }"
        )

        expect(result).to match_array([
                                        @teacher_comment.id.to_s,
                                        @teacher2_comment.id.to_s,
                                        @student_comment.id.to_s
                                      ])
        expect(result).not_to include(@teacher_draft.id.to_s)
        expect(result).not_to include(@teacher2_draft.id.to_s)
      end

      it "falls back to published comments only when status is null" do
        result = GraphQLTypeTester.new(@filter_submission, current_user: @teacher).resolve(
          "commentsConnection(filter: { status: null }) { nodes { _id } }"
        )

        expect(result).to match_array([
                                        @teacher_comment.id.to_s,
                                        @teacher2_comment.id.to_s,
                                        @student_comment.id.to_s
                                      ])
        expect(result).not_to include(@teacher_draft.id.to_s)
        expect(result).not_to include(@teacher2_draft.id.to_s)
      end

      it "overrides includeDraftComments parameter when status is ALL" do
        result_with_false = GraphQLTypeTester.new(@filter_submission, current_user: @teacher).resolve(
          "commentsConnection(filter: { status: [ALL] }, includeDraftComments: false) { nodes { _id } }"
        )
        result_with_true = GraphQLTypeTester.new(@filter_submission, current_user: @teacher).resolve(
          "commentsConnection(filter: { status: [ALL] }, includeDraftComments: true) { nodes { _id } }"
        )

        visible_comments = @filter_submission.visible_submission_comments_for(@teacher)
        expect(result_with_false).to match_array(visible_comments.map { |c| c.id.to_s })
        expect(result_with_true).to match_array(visible_comments.map { |c| c.id.to_s })
      end

      it "filters to specified attempt only when combined with forAttempt" do
        @filter_submission.update!(attempt: 2)
        attempt_1_comment = @filter_submission.add_comment(author: @teacher, comment: "attempt 1 comment", attempt: 1)
        attempt_2_comment = @filter_submission.add_comment(author: @teacher, comment: "attempt 2 comment", attempt: 2)

        result = GraphQLTypeTester.new(@filter_submission, current_user: @teacher).resolve(
          "commentsConnection(filter: { status: [ALL], forAttempt: 2 }) { nodes { _id } }"
        )

        expect(result).to include(attempt_2_comment.id.to_s)
        expect(result).not_to include(attempt_1_comment.id.to_s)
      end

      it "sorts comments newest first when sortOrder is desc" do
        result = GraphQLTypeTester.new(@filter_submission, current_user: @teacher).resolve(
          "commentsConnection(filter: { status: [ALL] }, sortOrder: desc) { nodes { _id } }"
        )

        visible_comments = @filter_submission.visible_submission_comments_for(@teacher)
        expected_order = visible_comments.sort_by { |c| [c.created_at.to_i, c.id] }.reverse.map { |c| c.id.to_s }
        expect(result).to eq(expected_order)
      end

      it "sorts comments oldest first when sortOrder is asc" do
        result = GraphQLTypeTester.new(@filter_submission, current_user: @teacher).resolve(
          "commentsConnection(filter: { status: [ALL] }, sortOrder: asc) { nodes { _id } }"
        )

        visible_comments = @filter_submission.visible_submission_comments_for(@teacher)
        expected_order = visible_comments.sort_by { |c| [c.created_at.to_i, c.id] }.map { |c| c.id.to_s }
        expect(result).to eq(expected_order)
      end

      it "returns comments from all attempts when allComments overrides forAttempt" do
        @filter_submission.update!(attempt: 2)
        attempt_1_comment = @filter_submission.add_comment(author: @teacher, comment: "attempt 1 comment", attempt: 1)
        attempt_2_comment = @filter_submission.add_comment(author: @teacher, comment: "attempt 2 comment", attempt: 2)

        result = GraphQLTypeTester.new(@filter_submission, current_user: @teacher).resolve(
          "commentsConnection(filter: { status: [ALL], allComments: true, forAttempt: 2 }) { nodes { _id } }"
        )

        expect(result).to include(attempt_1_comment.id.to_s)
        expect(result).to include(attempt_2_comment.id.to_s)
      end
    end
  end

  describe "submission_drafts" do
    it "returns the draft for attempt 0 when the submission attempt is nil" do
      @submission.update_columns(attempt: nil) # bypass #infer_details for test
      SubmissionDraft.create!(submission: @submission, submission_attempt: 1)
      expect(
        submission_type.resolve("submissionDraft { submissionAttempt }", current_user: @student)
      ).to eq 1
    end

    it "returns nil for a non current submission history that has a draft" do
      assignment = @course.assignments.create! name: "asdf", points_possible: 10
      @submission1 = assignment.submit_homework(@student, body: "Attempt 1", submitted_at: 2.hours.ago)
      @submission2 = assignment.submit_homework(@student, body: "Attempt 2", submitted_at: 1.hour.ago)
      SubmissionDraft.create!(submission: @submission1, submission_attempt: @submission1.attempt + 1)
      SubmissionDraft.create!(submission: @submission2, submission_attempt: @submission2.attempt + 1)
      resolver = GraphQLTypeTester.new(@submission2, current_user: @student)
      expect(
        resolver.resolve(
          "submissionHistoriesConnection { nodes { submissionDraft { submissionAttempt }}}"
        )
      ).to eq [nil, @submission2.attempt + 1]
    end

    it "hides the entire submission history from another student" do
      other_student = student_in_course(course: @course, active_all: true).user
      @submission.submission_drafts.create!(submission_attempt: 1)
      resolver = GraphQLTypeTester.new(@submission, current_user: other_student)
      expect(
        resolver.resolve(
          "submissionHistoriesConnection { nodes { submissionDraft { _id }}}"
        )
      ).to be_nil
    end
  end

  describe "attachments" do
    before(:once) do
      assignment = @course.assignments.create! name: "asdf", points_possible: 10
      @attachment1 = attachment_model
      @attachment2 = attachment_model
      @submission1 = assignment.submit_homework(@student, body: "Attempt 1", submitted_at: 2.hours.ago)
      @submission1.attachments = [@attachment1]
      @submission1.save!
      @submission2 = assignment.submit_homework(@student, body: "Attempt 2", submitted_at: 1.hour.ago)
      @submission2.attachments = [@attachment2]
      @submission2.save!
    end

    let(:submission_type) { GraphQLTypeTester.new(@submission2, current_user: @teacher) }

    it "works for a submission" do
      expect(submission_type.resolve("attachments { _id }")).to eq [@attachment2.id.to_s]
    end

    it "works for a submission history" do
      expect(
        submission_type.resolve(
          "submissionHistoriesConnection(first: 1) { nodes { attachments { _id }}}"
        )
      ).to eq [[@attachment1.id.to_s]]
    end

    it "has a valid viewedAt" do
      now = Time.zone.now.change(usec: 0)
      @attachment1.update!(viewed_at: now)

      expect(Time.zone.parse(submission_type.resolve(
        "submissionHistoriesConnection(first: 1) { nodes { attachments { viewedAt }}}"
      )[0][0])).to eq now
    end
  end

  describe "submission histories connection" do
    before(:once) do
      assignment = @course.assignments.create! name: "asdf2", points_possible: 10
      @submission1 = assignment.submit_homework(@student, body: "Attempt 1", submitted_at: 2.hours.ago)
      @submission2 = assignment.submit_homework(@student, body: "Attempt 2", submitted_at: 1.hour.ago)
      @submission3 = assignment.submit_homework(@student, body: "Attempt 3")
    end

    let(:submission_history_type) { GraphQLTypeTester.new(@submission3, current_user: @teacher, request: ActionDispatch::TestRequest.create) }

    describe "orderBy" do
      it "allows ordering the histories by attempt, ascending" do
        expect(
          submission_history_type.resolve("submissionHistoriesConnection(orderBy: { field: attempt, direction: ascending }) { nodes { attempt }}")
        ).to eq [1, 2, 3]
      end

      it "allows ordering the histories by attempt, descending" do
        expect(
          submission_history_type.resolve("submissionHistoriesConnection(orderBy: { field: attempt, direction: descending }) { nodes { attempt }}")
        ).to eq [3, 2, 1]
      end

      it "falls back to comparing by version id if two histories have the same attempt" do
        v3 = @submission3.versions.find_by(number: 3)
        model = v3.model
        model.attempt = 1
        model.updated_at = @submission3.versions.find_by(number: 1).model.updated_at
        v3.update!(yaml: model.attributes.to_yaml)

        aggregate_failures do
          expect(
            submission_history_type.resolve("submissionHistoriesConnection(orderBy: { field: attempt, direction: ascending }) { nodes { body }}")
          ).to eq ["Attempt 1", "Attempt 3", "Attempt 2"]

          expect(
            submission_history_type.resolve("submissionHistoriesConnection(orderBy: { field: attempt, direction: descending }) { nodes { body }}")
          ).to eq ["Attempt 2", "Attempt 3", "Attempt 1"]
        end
      end

      it "does not allow ordering by unupported fields" do
        expect do
          submission_history_type.resolve("submissionHistoriesConnection(orderBy: { field: body, direction: ascending }) { nodes { attempt }}")
        end.to raise_error(GraphQLTypeTester::Error)
      end

      it "does not allow ordering by unsupported directions" do
        expect do
          submission_history_type.resolve("submissionHistoriesConnection(orderBy: { field: attempt, direction: asc }) { nodes { attempt }}")
        end.to raise_error(GraphQLTypeTester::Error)
      end

      it "requires field to be specified" do
        expect do
          submission_history_type.resolve("submissionHistoriesConnection(orderBy: { direction: ascending }) { nodes { attempt }}")
        end.to raise_error(GraphQLTypeTester::Error)
      end

      it "requires direction to be specified" do
        expect do
          submission_history_type.resolve("submissionHistoriesConnection(orderBy: { field: attempt }) { nodes { attempt }}")
        end.to raise_error(GraphQLTypeTester::Error)
      end
    end

    it "returns the submission histories" do
      expect(
        submission_history_type.resolve("submissionHistoriesConnection { nodes { attempt }}")
      ).to eq [1, 2, 3]
    end

    it "allows fetching anonymousId on histories" do
      anon_id = @submission3.anonymous_id
      expect(
        submission_history_type.resolve("submissionHistoriesConnection { nodes { anonymousId }}")
      ).to eq [anon_id, anon_id, anon_id]
    end

    it "properly handles cursors for submission histories" do
      expect(
        submission_history_type.resolve("submissionHistoriesConnection { edges { cursor }}")
      ).to eq %w[MQ Mg Mw]
    end

    it "can include up to 100 items" do
      assignment = @course.assignments.create! name: "pagination test", points_possible: 10
      100.times do |i|
        assignment.submit_homework(@student, body: "Attempt #{i + 1}", submitted_at: (100 - i).hours.ago)
      end

      submissions = @student.submissions.find_by(assignment:)
      submission_type = GraphQLTypeTester.new(submissions, current_user: @teacher, request: ActionDispatch::TestRequest.create)
      result = submission_type.resolve("submissionHistoriesConnection(first: 100) { nodes { attempt } }")
      expect(result.length).to eq(100)
    end

    context "filter" do
      describe "states" do
        before(:once) do
          # Cannot use .first here, because versionable changes .first to .last :knife:
          history_version = @submission3.versions[0]
          history = YAML.load(history_version.yaml)
          history["workflow_state"] = "unsubmitted"
          history_version.update!(yaml: history.to_yaml)
        end

        it "does not filter by states by default" do
          expect(
            submission_history_type.resolve("submissionHistoriesConnection { nodes { attempt }}")
          ).to eq [1, 2, 3]
        end

        it "can be used to filter by workflow state" do
          expect(
            submission_history_type.resolve(
              "submissionHistoriesConnection(filter: {states: [submitted]}) { nodes { attempt }}"
            )
          ).to eq [1, 2]
        end
      end

      describe "include_current_submission" do
        it "includes the current submission history by default" do
          expect(
            submission_history_type.resolve("submissionHistoriesConnection { nodes { attempt }}")
          ).to eq [1, 2, 3]
        end

        it "includes the current submission history when true" do
          expect(
            submission_history_type.resolve(
              "submissionHistoriesConnection(filter: {includeCurrentSubmission: true}) { nodes { attempt }}"
            )
          ).to eq [1, 2, 3]
        end

        it "does not includes the current submission history when false" do
          expect(
            submission_history_type.resolve(
              "submissionHistoriesConnection(filter: {includeCurrentSubmission: false}) { nodes { attempt }}"
            )
          ).to eq [1, 2]
        end
      end
    end

    context "previewUrl with legacy version missing course_id" do
      let(:legacy_student) { student_in_course(course: @course, active_all: true).user }
      let(:legacy_submission) { legacy_student.submissions.find_by!(assignment: legacy_assignment) }
      let(:legacy_resolver) { GraphQLTypeTester.new(legacy_submission, current_user: @teacher, request: ActionDispatch::TestRequest.create) }

      before do
        legacy_assignment.submit_homework(legacy_student, submitted_at: 3.hours.ago, **legacy_homework_opts)
        legacy_assignment.submit_homework(legacy_student, submitted_at: 2.hours.ago, **legacy_homework_opts)
        legacy_assignment.submit_homework(legacy_student, **legacy_homework_opts)
        legacy_submission.versions.each do |version|
          model = version.model
          model.course_id = nil
          version.model = model
          version.save!
        end
      end

      context "regular submission" do
        let(:legacy_assignment) { @course.assignments.create!(name: "legacy regular", submission_types: "online_text_entry", points_possible: 10) }
        let(:legacy_homework_opts) { { body: "An attempt" } }

        it "returns preview URLs for all submission histories" do
          expect(legacy_submission.versions.map { |v| v.model.course_id }).to all(be_nil)
          expect(
            legacy_resolver.resolve("submissionHistoriesConnection { nodes { previewUrl }}")
          ).to all(include("http://test.host/courses/#{@course.id}/assignments/#{legacy_assignment.id}/submissions/#{legacy_student.id}"))
        end
      end
    end
  end

  describe "late" do
    before(:once) do
      assignment = @course.assignments.create!(name: "late assignment", points_possible: 10, due_at: 2.hours.ago)
      @submission1 = assignment.submit_homework(@student, body: "late", submitted_at: 1.hour.ago)
    end

    let(:submission_type) { GraphQLTypeTester.new(@submission1, current_user: @teacher) }

    it "returns late" do
      expect(submission_type.resolve("late")).to be true
    end
  end

  describe "missing" do
    before(:once) do
      assignment = @course.assignments.create!(
        name: "missing assignment",
        points_possible: 10,
        due_at: 1.hour.ago,
        submission_types: ["online_text_entry"]
      )
      @submission1 = Submission.where(assignment_id: assignment.id, user_id: @student.id).first
    end

    let(:submission_type) { GraphQLTypeTester.new(@submission1, current_user: @teacher) }

    it "returns missing" do
      expect(submission_type.resolve("missing")).to be true
    end
  end

  describe "customGradeStatus" do
    before(:once) do
      Account.site_admin.enable_feature!(:custom_gradebook_statuses)
      assignment = @course.assignments.create!(
        name: "custom status assignment",
        points_possible: 10,
        due_at: 1.hour.ago,
        submission_types: ["online_text_entry"]
      )
      @submission1 = Submission.where(assignment_id: assignment.id, user_id: @student.id).first
      @custom_status = CustomGradeStatus.create(name: "Test Status", color: "#000000", root_account: @course.root_account, created_by: @teacher)
    end

    let(:submission_type) { GraphQLTypeTester.new(@submission1, current_user: @teacher) }

    it "returns customGradeStatus" do
      @submission1.update!(custom_grade_status: @custom_status)
      expect(submission_type.resolve("customGradeStatus")).to eq @custom_status.name
    end
  end

  describe "gradeMatchesCurrentSubmission" do
    before(:once) do
      assignment = @course.assignments.create!(name: "assignment", points_possible: 10)
      assignment.submit_homework(@student, body: "asdf")
      assignment.grade_student(@student, score: 8, grader: @teacher)
      @submission1 = assignment.submit_homework(@student, body: "asdf")
    end

    let(:submission_type) { GraphQLTypeTester.new(@submission1, current_user: @teacher) }

    it "returns gradeMatchesCurrentSubmission" do
      expect(submission_type.resolve("gradeMatchesCurrentSubmission")).to be false
    end
  end

  describe "rubric_Assessments_connection" do
    before(:once) do
      rubric_for_course
      rubric_association_model(
        context: @course,
        rubric: @rubric,
        association_object: @assignment,
        purpose: "grading"
      )

      @assignment.submit_homework(@student, body: "foo", submitted_at: 2.hours.ago)

      rubric_assessment_model(
        user: @student,
        assessor: @teacher,
        rubric_association: @rubric_association,
        assessment_type: "grading"
      )
    end

    it "works" do
      expect(
        submission_type.resolve("rubricAssessmentsConnection { nodes { _id } }")
      ).to eq [@rubric_assessment.id.to_s]
    end

    it "requires permission" do
      expect(
        submission_type.resolve("rubricAssessmentsConnection { nodes { _id } }", current_user: @student)
      ).to eq [@rubric_assessment.id.to_s]
    end

    it "grabs the assessment for the current submission attempt by default" do
      @submission2 = @assignment.submit_homework(@student, body: "Attempt 2", submitted_at: 1.hour.ago)
      expect(
        submission_type.resolve("rubricAssessmentsConnection { nodes { _id } }")
      ).to eq []
    end

    it "grabs the assessment for the given submission attempt when using the for_attempt filter" do
      @assignment.submit_homework(@student, body: "bar", submitted_at: 1.hour.since)
      expect(
        submission_type.resolve("rubricAssessmentsConnection(filter: {forAttempt: 2}) { nodes { _id } }")
      ).to eq [@rubric_assessment.id.to_s]
    end

    it "works with submission histories" do
      @assignment.submit_homework(@student, body: "bar", submitted_at: 1.hour.since)
      expect(
        submission_type.resolve(
          "submissionHistoriesConnection { nodes { rubricAssessmentsConnection { nodes { _id } } } }"
        )
      ).to eq [[], [@rubric_assessment.id.to_s], []]
    end

    it "returns empty assessments if there is not a matching rubric assessment for the latest attempt" do
      @assignment.submit_homework(@student, body: "bar", submitted_at: 1.hour.since)
      @assignment.submit_homework(@student, body: "bar2", submitted_at: 1.hour.since)
      expect(
        submission_type.resolve("rubricAssessmentsConnection { nodes { _id } }")
      ).to eq []
    end

    it "returns all assessment if for_all_attempts is true" do
      @assignment.submit_homework(@student, body: "bar", submitted_at: 1.hour.since)
      @assignment.submit_homework(@student, body: "bar2", submitted_at: 1.hour.since)
      expect(
        submission_type.resolve("rubricAssessmentsConnection(filter: {forAllAttempts: true}) { nodes { _id } }")
      ).to eq [@rubric_assessment.id.to_s]
    end
  end

  describe "submissionType" do
    before(:once) do
      @assignment.submit_homework(@student, body: "bar", submission_type: "online_text_entry")
    end

    it "returns the submissionType" do
      expect(
        submission_type.resolve("submissionType")
      ).to eq "online_text_entry"
    end
  end

  describe "groupId" do
    before(:once) do
      @first_student = @student
      @second_student = student_in_course(course: @course, active_all: true).user
      group_category = @course.group_categories.create!(name: "My Category")
      @course.groups.create!(name: "Group A", group_category:)
      @group_b = @course.groups.create!(name: "Group B", group_category:)
      @group_b.add_user(@first_student)
      @group_b.save!
      @assignment.update!(group_category:)
    end

    it "returns the group id associated with the submission" do
      @assignment.submit_homework(@first_student, body: "help my legs are stuck under my desk!")
      aggregate_failures do
        expect(@assignment.submissions.find_by(user: @first_student).group_id).to eq @group_b.id
        expect(submission_type.resolve("groupId")).to eq @group_b.id.to_s
      end
    end

    it "works even when the submission's group_id is set to nil (which is the case before the group has submitted)" do
      aggregate_failures do
        expect(@assignment.submissions.find_by(user: @first_student).group_id).to be_nil
        expect(submission_type.resolve("groupId")).to eq @group_b.id.to_s
      end
    end

    it "returns nil for students not in groups" do
      expect(submission_type.resolve("groupId", current_user: @second_student)).to be_nil
    end

    it "returns nil for non-group assignments" do
      @assignment.update!(group_category: nil)
      expect(submission_type.resolve("groupId")).to be_nil
    end
  end

  describe "previewUrl" do
    let(:preview_url) { submission_type.resolve("previewUrl") }

    let(:quiz) do
      quiz_with_submission
      @quiz
    end

    it "returns the preview URL when a student has submitted" do
      @assignment.submit_homework(@student, body: "test")
      expected_url = "http://test.host/courses/#{@course.id}/assignments/#{@assignment.id}/submissions/#{@student.id}?preview=1&version=0"
      expect(preview_url).to eq expected_url
    end

    it "returns nil when the student has not submitted and has not been graded" do
      expect(preview_url).to be_nil
    end

    it "returns nil when the student has not submitted but has been graded" do
      @assignment.grade_student(@student, score: 8, grader: @teacher)
      expect(preview_url).to be_nil
    end

    it "includes a 'version' query param that corresponds to the attempt number - 1 (and NOT the associated submission version number)" do
      @assignment.submit_homework(@student, body: "My first attempt")
      @assignment.update!(points_possible: 5) # this causes a new submission version to get created
      expected_url = "http://test.host/courses/#{@course.id}/assignments/#{@assignment.id}/submissions/#{@student.id}?preview=1&version=0"
      @submission.reload
      aggregate_failures do
        expect(@submission.attempt).to eq 1
        expect(@submission.versions.maximum(:number)).to eq 2
        expect(submission_type.resolve("previewUrl")).to eq expected_url
      end
    end

    it "includes a 'version' query param that corresponds to the submission version number when it's an old quiz" do
      @quiz_assignment = quiz.assignment
      @quiz_submission = @quiz_assignment.submission_for_student(@student)
      quiz_submission_type_for_teacher = GraphQLTypeTester.new(@quiz_submission, current_user: @teacher, request: ActionDispatch::TestRequest.create)
      expected_url = "http://test.host/courses/#{@course.id}/assignments/#{@quiz_assignment.id}/submissions/#{@student.id}?preview=1&version=1"
      aggregate_failures do
        expect(@quiz_submission.attempt).to eq 1
        expect(quiz_submission_type_for_teacher.resolve("previewUrl")).to eq expected_url
      end
    end
  end

  describe "wordCount" do
    it "returns the word count" do
      @submission.update!(body: "word " * 100)
      run_jobs
      expect(submission_type.resolve("wordCount")).to eq 100
    end
  end

  it "returns the anonymous id" do
    expect(submission_type.resolve("anonymousId")).to eq @submission.anonymous_id
  end

  describe "enrollments" do
    let(:other_section) { @course.course_sections.create! name: "other section" }
    let(:other_teacher) do
      @course.enroll_teacher(user_factory, section: other_section, limit_privileges_to_course_section: true).user
    end

    it "works" do
      expect(
        submission_type.resolve(
          "enrollmentsConnection { nodes { _id } }",
          current_user: @teacher
        )
      ).to match_array @course.enrollments.where(user_id: @submission.user_id).map(&:to_param)
    end

    it "doesn't return users not visible to current_user" do
      expect(
        submission_type.resolve(
          "enrollmentsConnection { nodes { _id } }",
          current_user: other_teacher
        )
      ).to be_empty
    end

    it "filters out soft-deleted enrollments" do
      @course.enrollments.where(user: @submission.user).destroy_all
      expect(
        submission_type.resolve(
          "enrollmentsConnection { nodes { _id } }",
          current_user: @teacher
        )
      ).to be_empty
    end
  end

  describe "submission_quiz_histories_connection" do
    before(:once) do
      quiz_with_submission
      @quiz_assignment = @quiz.assignment
      @quiz_submission = @quiz_assignment.submission_for_student(@student)
    end

    let(:quiz_submission_type) { GraphQLTypeTester.new(@quiz_submission, current_user: @teacher) }

    it "returns nil for non-quiz submissions" do
      expect(submission_type.resolve("submissionQuizHistoriesConnection { nodes { _id } }")).to be_nil
    end

    it "returns quiz submission versions" do
      result = quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { _id } }")
      expect(result).not_to be_nil
      expect(result).not_to be_empty
    end

    it "returns quiz submission with attempt number" do
      attempt_result = quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { attempt } }")
      expect(attempt_result.flatten).to include(@quiz.quiz_submissions.first.attempt)
    end

    it "returns quiz submission with score" do
      score_result = quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { score } }")
      expect(score_result.flatten).to include(@quiz.quiz_submissions.first.score)
    end

    it "returns quiz submission with workflow_state" do
      state_result = quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { workflowState } }")
      expect(state_result.flatten).to include(@quiz.quiz_submissions.first.workflow_state)
    end

    it "requires permission to view quiz submissions" do
      other_student = student_in_course(active_all: true).user
      expect(
        quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { _id } }", current_user: other_student)
      ).to be_nil
    end

    context "with multiple quiz attempts" do
      before(:once) do
        @quiz.update!(allowed_attempts: 3)
        # Take quiz again
        @quiz_submission_2 = @quiz.generate_submission(@student)
        @quiz_submission_2.complete!
      end

      it "returns one entry per attempt across all attempts" do
        @quiz_submission.reload
        result = quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { attempt } }")
        attempts = result.flatten
        expect(attempts.length).to be > 1
      end

      it "returns exactly one entry per unique attempt" do
        @quiz_submission.reload
        result = quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { attempt } }")
        attempts = result.flatten
        expect(attempts.uniq.length).to eq(attempts.length), "expected one entry per attempt but got duplicates: #{attempts.inspect}"
      end

      it "returns the same attempt count as old SpeedGrader submitted_attempts" do
        @quiz_submission.reload
        result = quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { attempt } }")
        graphql_attempt_count = result.flatten.length
        classic_quiz_sub = @quiz_submission.quiz_submission
        old_sg_attempt_count = classic_quiz_sub.submitted_attempts.length
        expect(graphql_attempt_count).to eq(old_sg_attempt_count)
      end

      it "returns a non-nil versionNumber for each completed attempt" do
        @quiz_submission.reload
        version_numbers = quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { versionNumber } }").flatten
        expect(version_numbers).to all(be_present),
                                   "expected all versionNumbers to be non-nil but got: #{version_numbers.inspect}"
      end

      it "returns results ordered most-recent attempt first" do
        @quiz_submission.reload
        result = quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { attempt } }")
        attempts = result.flatten
        expect(attempts).to eq(attempts.sort.reverse), "expected descending attempt order but got: #{attempts.inspect}"
      end

      it "paginates without duplicating entries across pages" do
        @quiz_submission.reload
        quiz_submission_type.extract_result = false

        # Fetch page 1 (1 item) and capture the cursor
        page1 = quiz_submission_type.resolve(<<~GQL)
          submissionQuizHistoriesConnection(first: 1) {
            pageInfo { endCursor hasNextPage }
            nodes { attempt }
          }
        GQL
        connection1 = page1["submissionQuizHistoriesConnection"]
        page1_attempts = connection1["nodes"].pluck("attempt")
        end_cursor = connection1["pageInfo"]["endCursor"]
        expect(connection1["pageInfo"]["hasNextPage"]).to be true

        # Fetch page 2 using the cursor from page 1
        page2 = quiz_submission_type.resolve(<<~GQL)
          submissionQuizHistoriesConnection(first: 1, after: "#{end_cursor}") {
            nodes { attempt }
          }
        GQL
        page2_attempts = page2["submissionQuizHistoriesConnection"]["nodes"].pluck("attempt")

        expect(page2_attempts).not_to be_empty
        expect(page1_attempts & page2_attempts).to be_empty,
                                                   "page 2 should not repeat attempts from page 1 but got page1=#{page1_attempts.inspect} page2=#{page2_attempts.inspect}"
      end

      it "deduplicates attempts when one has been regraded (multiple versions, same attempt number)" do
        @quiz_submission.reload
        classic_quiz_sub = @quiz_submission.quiz_submission
        # Simulate a regrade by saving the quiz submission with versioning again,
        # creating a second simply_versioned version for the current attempt
        classic_quiz_sub.with_versioning { classic_quiz_sub.save! }

        result = quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { attempt } }")
        attempts = result.flatten
        expect(attempts.uniq.length).to eq(attempts.length),
                                        "expected one entry per attempt after regrade but got duplicates: #{attempts.inspect}"
        expect(attempts.length).to eq(2)
      end

      it "returns a versionNumber that differs from attempt number after a regrade" do
        @quiz_submission.reload
        classic_quiz_sub = @quiz_submission.quiz_submission
        # A regrade creates a new simply_versioned version for the same attempt,
        # making version_number > attempt. SpeedGrader uses version_number (not
        # attempt) for the ?version= preview URL param, so this must be correct.
        classic_quiz_sub.with_versioning { classic_quiz_sub.save! }

        # Results are ordered newest-first; index 0 is the current (regraded) attempt
        version_numbers = quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { versionNumber } }").flatten
        attempts = quiz_submission_type.resolve("submissionQuizHistoriesConnection { nodes { attempt } }").flatten
        current_idx = attempts.index(classic_quiz_sub.attempt)
        expect(current_idx).not_to be_nil
        expect(version_numbers[current_idx]).not_to be_nil
        expect(version_numbers[current_idx]).not_to eq(attempts[current_idx]),
                                                    "expected versionNumber (#{version_numbers[current_idx]}) to differ from attempt (#{attempts[current_idx]}) after regrade"
      end
    end
  end

end
