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

require "webmock/rspec"

class AssignmentApiHarness
  include Api::V1::Assignment

  delegate :value_to_boolean, to: :"Canvas::Plugin"

  def api_user_content(description, course, user, _, location: nil)
    "api_user_content(#{description}, #{course.id}, #{user.id}, location: #{location})"
  end

  def course_assignment_url(context_id, assignment)
    "assignment/url/#{context_id}/#{assignment.id}"
  end

  def session
    Object.new
  end

  def course_assignment_submissions_url(course, assignment, _options)
    "/course/#{course.id}/assignment/#{assignment.id}/submissions?zip=1"
  end

  def course_quiz_quiz_submissions_url(course, quiz, _options)
    "/course/#{course.id}/quizzes/#{quiz.id}/submissions?zip=1"
  end

  def speed_grader_course_gradebook_url(course, assignment_id:)
    "/course/#{course.id}/gradebook/speed_grader?assignment_id=#{assignment_id}"
  end

  def strong_anything
    ArbitraryStrongishParams::ANYTHING
  end

  def grading_periods?
    false
  end

  def in_app?
    true
  end
end

describe "Api::V1::Assignment" do
  subject(:api) { AssignmentApiHarness.new }

  let(:assignment) { assignment_model }

  describe "#assignment_json" do
    let(:user) { user_model }
    let(:session) { Object.new }

    it "returns json" do
      allow(assignment.context).to receive(:grants_right?).and_return(true)
      json = api.assignment_json(assignment, user, session, { override_dates: false })
      expect(json["needs_grading_count"]).to eq(0)
      expect(json["needs_grading_count_by_section"]).to be_nil
    end

    it "includes section-based counts when grading flag is passed" do
      allow(assignment.context).to receive(:grants_right?).and_return(true)
      json = api.assignment_json(assignment,
                                 user,
                                 session,
                                 { override_dates: false, needs_grading_count_by_section: true })
      expect(json["needs_grading_count"]).to eq(0)
      expect(json["needs_grading_count_by_section"]).to eq []
    end

    it "includes the assignment's post policy" do
      assignment.post_policy.update!(post_manually: true)

      json = api.assignment_json(assignment, user, session)
      expect(json["post_manually"]).to be true
    end

    describe "the allowed_attempts attribute" do
      it "returns -1 if set to nil" do
        assignment.update_attribute(:allowed_attempts, nil)
        json = api.assignment_json(assignment, user, session, { override_dates: false })
        expect(json["allowed_attempts"]).to eq(-1)
      end

      it "returns -1 if set to -1" do
        assignment.update_attribute(:allowed_attempts, -1)
        json = api.assignment_json(assignment, user, session, { override_dates: false })
        expect(json["allowed_attempts"]).to eq(-1)
      end

      it "returns any other values as set in the databse" do
        assignment.update_attribute(:allowed_attempts, 1)
        json = api.assignment_json(assignment, user, session, { override_dates: false })
        expect(json["allowed_attempts"]).to eq(1)

        assignment.update_attribute(:allowed_attempts, 2)
        json = api.assignment_json(assignment, user, session, { override_dates: false })
        expect(json["allowed_attempts"]).to eq(2)
      end
    end

    context "restrict_quantitative_data" do
      context "as teacher" do
        before do
          teacher_in_course(course: @course, active_all: true)
        end

        it "returns false when everything is truthy for a teacher" do
          # truthy feature flag
          Account.default.enable_feature! :restrict_quantitative_data

          # truthy setting
          Account.default.settings[:restrict_quantitative_data] = { value: true, locked: true }
          Account.default.save!

          my_session = user_session @teacher
          json = api.assignment_json(assignment, @teacher, my_session)
          expect(json["restrict_quantitative_data"]).to be_falsey
        end
      end

      context "as student" do
        before do
          student_in_course(course: @course, active_all: true)
        end

        it "returns true when everything is truthy for a student" do
          # truthy feature flag
          Account.default.enable_feature! :restrict_quantitative_data

          # truthy setting
          Account.default.settings[:restrict_quantitative_data] = { value: true, locked: true }
          Account.default.save!

          my_session = user_session @student
          json = api.assignment_json(assignment, @student, my_session)
          expect(json["restrict_quantitative_data"]).to be_truthy
        end

        it "returns false even when only feature flag is falsey for a student" do
          # falsey feature flag
          Account.default.disable_feature! :restrict_quantitative_data

          # truthy setting
          Account.default.settings[:restrict_quantitative_data] = { value: true, locked: true }
          Account.default.save!

          my_session = user_session @student
          json = api.assignment_json(assignment, @student, my_session)
          expect(json["restrict_quantitative_data"]).to be_falsey
        end

        it "returns false even when only setting is falsey" do
          # truthy feature flag
          Account.default.enable_feature! :restrict_quantitative_data

          # falsey setting
          Account.default.settings[:restrict_quantitative_data] = { value: false, locked: true }
          Account.default.save!

          my_session = user_session @student
          json = api.assignment_json(assignment, @student, my_session)
          expect(json["restrict_quantitative_data"]).to be_falsey
        end
      end
    end

    context "for an assignment" do
      it "provides a submissions download URL" do
        json = api.assignment_json(assignment, user, session)

        expect(json["submissions_download_url"]).to eq "/course/#{@course.id}/assignment/#{assignment.id}/submissions?zip=1"
      end
    end

    context "include_all_dates" do
      it "returns empty all_dates array and all_dates_count when there are more than 25 overrides" do
        course = course_model
        teacher = teacher_in_course(course:, active_all: true).user
        assignment = assignment_model(course:)

        # Create 26 sections and one override for each section
        26.times do |i|
          section = course.course_sections.create!(name: "Section #{i + 1}")
          assignment.assignment_overrides.create!(
            set_type: "CourseSection",
            set_id: section.id,
            due_at: (i + 1).days.from_now
          )
        end

        json = api.assignment_json(assignment, teacher, session, { include_all_dates: true })

        expect(json["all_dates"]).to eq([])
        expect(json["all_dates_count"]).to eq(26)
      end
    end

    context "for a quiz" do
      before do
        @assignment = assignment_model
        @assignment.submission_types = "online_quiz"
        @quiz = quiz_model(course: @course)
        @assignment.quiz = @quiz
      end

      it "provides a submissions download URL" do
        json = api.assignment_json(@assignment, user, session)

        expect(json["submissions_download_url"]).to eq "/course/#{@course.id}/quizzes/#{@quiz.id}/submissions?zip=1"
      end
    end

    it "handles include_module_ids gracefully when quiz is nil (CNVS-15477)" do
      orphaned_quiz_assignment = assignment_model
      orphaned_quiz_assignment.update_column(:submission_types, "online_quiz")
      # Intentionally not creating a quiz to simulate orphaned state

      expect(orphaned_quiz_assignment.submission_types).to eq "online_quiz"
      expect(orphaned_quiz_assignment.quiz).to be_nil

      json = api.assignment_json(orphaned_quiz_assignment, user, session, { include_module_ids: true })

      expect(json["module_ids"]).to be_nil
      expect(json["module_positions"]).to be_nil
    end

    context "when file_association_access feature flag is enabled" do
      it "adds location tag to description" do
        attachment = Attachment.create!(context: user, filename: "user_avatar_pic", uploaded_data: StringIO.new("sometextgoeshere"))
        assignment.description = "<img src='/users/#{user.id}/files/#{attachment.id}>"

        json = api.assignment_json(assignment, user, session, { override_dates: false })
        expect(json["description"]).to eq(api.api_user_content(assignment.description, @course, user, {}, location: assignment.asset_string))
      end
    end

    it "includes all assignment overrides fields when an assignment_override exists" do
      assignment.assignment_overrides.create(workflow_state: "active")
      overrides = assignment.assignment_overrides
      json = api.assignment_json(assignment, user, session, { overrides: })
      expect(json).to be_a(Hash)
      expect(json["overrides"].first.keys.sort).to eq %w[assignment_id id title student_ids unassign_item].sort
    end

    it "excludes descriptions when exclude_response_fields flag is passed and includes 'description'" do
      assignment.description = "Foobers"
      json = api.assignment_json(assignment,
                                 user,
                                 session,
                                 { override_dates: false })
      expect(json).to be_a(Hash)
      expect(json).to have_key "description"
      expect(json["description"]).to eq(api.api_user_content("Foobers", @course, user, {}, location: assignment.asset_string))

      json = api.assignment_json(assignment,
                                 user,
                                 session,
                                 { override_dates: false, exclude_response_fields: ["description"] })
      expect(json).to be_a(Hash)
      expect(json).not_to have_key "description"

      json = api.assignment_json(assignment,
                                 user,
                                 session,
                                 { override_dates: false })
      expect(json).to be_a(Hash)
      expect(json).to have_key "description"
      expect(json["description"]).to eq(api.api_user_content("Foobers", @course, user, {}, location: assignment.asset_string))
    end

    it "excludes needs_grading_counts when exclude_response_fields flag is " \
       "passed and includes 'needs_grading_count'" do
      params = { override_dates: false, exclude_response_fields: ["needs_grading_count"] }
      json = api.assignment_json(assignment, user, session, params)
      expect(json).not_to have_key "needs_grading_count"
    end

    describe "include_can_submit" do
      it "includes can_submit when the flag is passed" do
        json = api.assignment_json(assignment, user, session, { include_can_submit: true })
        expect(json).to have_key "can_submit"
      end

      it "returns false when the assignment is in an unpublished module when checking as a student" do
        assignment.update!(submission_types: "online_text_entry", could_be_locked: true)
        course = assignment.course
        student = course.enroll_student(User.create!, enrollment_state: "active").user
        course.update(workflow_state: "available")
        context_module = ContextModule.create!(context: course, workflow_state: "unpublished")
        context_module.content_tags.create!(content: assignment, context: course, tag_type: "context_module")

        expect(context_module.published?).to be false
        expect(assignment.published?).to be true
        json = api.assignment_json(assignment, student, session, { include_can_submit: true })
        expect(json).to have_key "can_submit"
        expect(json[:can_submit]).to be false
      end
    end

    context "rubrics" do
      before do
        rubric_model({
                       context: assignment.course,
                       title: "test rubric",
                       data: [{
                         description: "Some criterion",
                         points: 10,
                         id: "crit1",
                         ignore_for_scoring: true,
                         ratings: [
                           { description: "Good", points: 10, id: "rat1", criterion_id: "crit1" }
                         ]
                       }]
                     })
        @rubric.associate_with(assignment, assignment.course, purpose: "grading")
      end

      it "includes ignore_for_scoring when it is on the rubric" do
        json = api.assignment_json(assignment, user, session)
        expect(json["rubric"][0]["ignore_for_scoring"]).to be true
      end

      it "includes hide_score_total setting in rubric_settings" do
        json = api.assignment_json(assignment, user, session)
        expect(json["rubric_settings"]["hide_score_total"]).to be false
      end

      it "returns true for hide_score_total if set to true on the rubric association" do
        ra = assignment.rubric_association
        ra.hide_score_total = true
        ra.save!
        json = api.assignment_json(assignment, user, session)
        expect(json["rubric_settings"]["hide_score_total"]).to be true
      end

      it "includes hide_points setting in rubric_settings" do
        json = api.assignment_json(assignment, user, session)
        expect(json["rubric_settings"]["hide_points"]).to be false
      end

      it "returns true for hide_points if set to true on the rubric association" do
        ra = assignment.rubric_association
        ra.hide_points = true
        ra.save!
        json = api.assignment_json(assignment, user, session)
        expect(json["rubric_settings"]["hide_points"]).to be true
      end

      it "excludes rubric when exclude_response_fields contains 'rubric'" do
        opts = { exclude_response_fields: ["rubric"] }
        json = api.assignment_json(assignment, user, session, opts)
        expect(json).not_to have_key "rubric"
      end

      it "excludes rubric when rubric association is not active" do
        ra = assignment.rubric_association
        ra.workflow_state = "deleted"
        ra.save!
        json = api.assignment_json(assignment, user, session)
        expect(json).not_to have_key "rubric"
      end
    end

    context "availability_status" do
      it "includes availability_status when assignment is open with future lock date" do
        course = course_model
        teacher = teacher_in_course(course:, active_all: true).user
        assignment = assignment_model(course:, lock_at: 5.days.from_now)

        json = api.assignment_json(assignment, teacher, session, {})

        expect(json).to have_key("availability_status")
        expect(json["availability_status"]["status"]).to eq("open")
        expect(json["availability_status"]["date"]).to eq(assignment.lock_at)
      end

      it "includes availability_status when assignment is pending with future unlock date" do
        course = course_model
        teacher = teacher_in_course(course:, active_all: true).user
        assignment = assignment_model(course:, unlock_at: 5.days.from_now, due_at: 10.days.from_now)

        json = api.assignment_json(assignment, teacher, session, {})

        expect(json).to have_key("availability_status")
        expect(json["availability_status"]["status"]).to eq("pending")
        expect(json["availability_status"]["date"]).to eq(assignment.unlock_at)
      end

      it "includes availability_status when assignment is closed with past lock date" do
        course = course_model
        teacher = teacher_in_course(course:, active_all: true).user
        assignment = assignment_model(course:, lock_at: 5.days.ago, due_at: 10.days.ago)

        json = api.assignment_json(assignment, teacher, session, {})

        expect(json).to have_key("availability_status")
        expect(json["availability_status"]["status"]).to eq("closed")
        expect(json["availability_status"]["date"]).to be_nil
      end

      it "does not include availability_status when assignment has no date restrictions" do
        course = course_model
        teacher = teacher_in_course(course:, active_all: true).user
        assignment = assignment_model(course:, unlock_at: nil, lock_at: nil)

        json = api.assignment_json(assignment, teacher, session, {})

        expect(json).not_to have_key("availability_status")
      end

      it "does not include availability_status when unlock_at is in past and lock_at is nil" do
        course = course_model
        teacher = teacher_in_course(course:, active_all: true).user
        assignment = assignment_model(course:, unlock_at: 5.days.ago, lock_at: nil)

        json = api.assignment_json(assignment, teacher, session, {})

        expect(json).not_to have_key("availability_status")
      end

      context "with all_dates" do
        it "includes availability_status for each date override" do
          course = course_model
          teacher = teacher_in_course(course:, active_all: true).user
          assignment = assignment_model(course:, lock_at: 5.days.from_now)
          section = course.course_sections.create!(name: "Test Section")
          assignment.assignment_overrides.create!(
            set_type: "CourseSection",
            set_id: section.id,
            unlock_at: 2.days.from_now,
            lock_at: 10.days.from_now
          )

          json = api.assignment_json(assignment, teacher, session, { include_all_dates: true })

          expect(json["all_dates"]).to be_present
          open_dates = json["all_dates"].select { |d| d["availability_status"]&.dig("status") == "open" }
          pending_dates = json["all_dates"].select { |d| d["availability_status"]&.dig("status") == "pending" }

          expect(open_dates).not_to be_empty
          expect(pending_dates).not_to be_empty
        end

        it "does not include availability_status for dates with no restrictions" do
          course = course_model
          teacher = teacher_in_course(course:, active_all: true).user
          assignment = assignment_model(course:, unlock_at: nil, lock_at: nil)

          json = api.assignment_json(assignment, teacher, session, { include_all_dates: true })

          expect(json["all_dates"]).to be_present
          json["all_dates"].each do |date|
            expect(date).not_to have_key("availability_status")
          end
        end
      end
    end
  end

  describe "#assignment_editable_fields_valid?" do
    let(:user) { Object.new }
    let(:course) { Course.new }
    let(:assignment) do
      Assignment.new do |a|
        a.title = "foo"
        a.submission_types = "online"
        a.course = course
      end
    end

    context "given a user who is an admin" do
      before do
        expect(course).to receive(:account_membership_allows).and_return(true)
      end

      it "is valid when user is an account admin" do
        expect(subject).to be_assignment_editable_fields_valid(assignment, user)
      end
    end

    context "given a user who is not an admin" do
      before do
        expect(assignment.course).to receive(:account_membership_allows).and_return(false)
      end

      it "is valid when not in a closed grading period" do
        expect(assignment).to receive(:in_closed_grading_period?).and_return(false)
        expect(subject).to be_assignment_editable_fields_valid(assignment, user)
      end

      context "in a closed grading period" do
        let(:course) { Course.create! }
        let(:assignment) do
          course.assignments.create!(title: "First Title", submission_types: "online_quiz")
        end

        before do
          expect(assignment).to receive(:in_closed_grading_period?).and_return(true)
        end

        it "is valid when it was not gradeable and is still not gradeable " \
           "(!gradeable_was? && !gradeable?)" do
          assignment.update!(submission_types: "not_graded")
          assignment.title = "Changed Title"
          expect(api).to be_assignment_editable_fields_valid(assignment, user)
        end

        it "is invalid when it was gradeable and is now not gradeable" do
          assignment.update!(submission_types: "online")
          assignment.title = "Changed Title"
          assignment.submission_types = "not_graded"
          expect(api).not_to be_assignment_editable_fields_valid(assignment, user)
        end

        it "is invalid when it was not gradeable and is now gradeable" do
          assignment.update!(submission_types: "not_gradeable")
          assignment.title = "Changed Title"
          assignment.submission_types = "online_quiz"
          expect(api).not_to be_assignment_editable_fields_valid(assignment, user)
        end

        it "is invalid when it was gradeable and is still gradeable" do
          assignment.update!(submission_types: "on_paper")
          assignment.title = "Changed Title"
          assignment.submission_types = "online_upload"
          expect(api).not_to be_assignment_editable_fields_valid(assignment, user)
        end

        it "detects changes to title and responds with those errors on the name field" do
          assignment.title = "Changed Title"
          expect(api).not_to be_assignment_editable_fields_valid(assignment, user)
          expect(assignment.errors).to include :name
        end

        it "is valid if description changed" do
          assignment.description = "changing the description is allowed!"
          expect(api).to be_assignment_editable_fields_valid(assignment, user)
          expect(assignment.errors).to be_empty
        end

        it "is valid if submission_types changed" do
          assignment.submission_types = "on_paper"
          expect(api).to be_assignment_editable_fields_valid(assignment, user)
        end

        it "is valid if time_zone_edited changed" do
          assignment.time_zone_edited = "Some New Time Zone"
          expect(api).to be_assignment_editable_fields_valid(assignment, user)
        end

        it "is valid if allowed_extensions changed" do
          assignment.allowed_extensions = ["docx"]
          expect(api).to be_assignment_editable_fields_valid(assignment, user)
        end
      end
    end
  end

  describe "Updating submission type" do
    let(:user) { user_model }
    let(:course) { course_factory }
    let(:student) { course.enroll_student(User.create!, enrollment_state: "active").user }
    let(:assignment_update_params) do
      ActionController::Parameters.new(
        name: "Edited name",
        submission_types: ["on_paper"]
      )
    end

    context "when the assignment does not have student submissions" do
      it "allows updating the submission_types field" do
        expect(assignment.submissions.having_submission.count).to eq 0
        expect(assignment.submission_types).to eq "none"

        response = api.update_api_assignment(assignment, assignment_update_params, user)

        expect(response).to eq :ok
        expect(assignment.submission_types).to eq "on_paper"
      end
    end

    context 'when an assignment with submission type other than "online_quiz" has one student submission' do
      before do
        assignment.submit_homework(student, body: "my homework")
      end

      it "allows updating the submission_types field" do
        expect(assignment.submissions.having_submission.count).to eq 1

        response = api.update_api_assignment(assignment, assignment_update_params, user)

        expect(response).to eq :ok
        expect(assignment.submission_types).to eq "on_paper"
      end
    end

    context 'when an assignment with submission type "online - text entry" has one student submission' do
      before do
        assignment.update!(submission_types: "online_text_entry")
        assignment.submit_homework(student, body: "my homework")
      end

      let(:assignment_update_params) do
        ActionController::Parameters.new(
          name: "Edited name",
          submission_types: ["online_url", "online_upload"]
        )
      end

      it "allows updating the submission entry options" do
        expect(assignment.submissions.having_submission.count).to eq 1

        response = api.update_api_assignment(assignment, assignment_update_params, user)

        expect(response).to eq :ok
        expect(assignment.submission_types).to eq "online_url,online_upload"
      end
    end

    context 'when an assignment with submission type "online_quiz" has one student submission' do
      before do
        assignment.update!(submission_types: "online_quiz")
        assignment.submit_homework(student, body: "my homework")
      end

      it "does not allow updating the submission_types field" do
        expect(assignment.submissions.having_submission.count).to eq 1

        response = api.update_api_assignment(assignment, assignment_update_params, user)

        expect(response).to eq :ok
        expect(assignment.submission_types).to eq "online_quiz"
      end

      it "allows updating other fields" do
        expect(assignment.submissions.having_submission.count).to eq 1

        response = api.update_api_assignment(assignment, assignment_update_params, user)

        expect(response).to eq :ok
        expect(assignment.name).to eq "Edited name"
      end
    end
  end

  describe "#update_api_assignment" do
    subject { api.update_api_assignment(assignment, assignment_update_params, user, assignment.context, opts) }

    let(:opts) { {} }
    let(:user) { user_model }

    context "when param[force_updated_at] is true" do
      let(:assignment_update_params) do
        ActionController::Parameters.new(
          force_updated_at: true
        )
      end

      context "and no assignment changes are made" do
        it "sets updated_at" do
          expect { subject }.to change { assignment.updated_at }
        end
      end
    end

    context "when param[force_updated_at] is false" do
      let(:assignment_update_params) do
        ActionController::Parameters.new(
          force_updated_at: false
        )
      end

      context "and no assignment changes are made" do
        it "does not set updated_at" do
          expect { subject }.not_to change { assignment.updated_at }
        end
      end

      context "and assignment changes are made" do
        before do
          assignment_update_params.merge!(name: "new-name62183")
        end

        it "sets updated_at" do
          expect { subject }.to change { assignment.updated_at }
        end
      end
    end

  end
end
