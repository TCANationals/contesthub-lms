# frozen_string_literal: true

#
# Copyright (C) 2025 - present Instructure, Inc.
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

RSpec.describe Loaders::AssignmentLoaders::GradedSubmissionsExistLoader do
  before :once do
    @student1 = user_with_pseudonym(username: "student@example.com", active_all: 1)
    student_in_course(user: @student1, active_all: 1)
    @student2 = user_with_pseudonym(username: "student2@example.com", active_all: 1)
    student_in_course(user: @student2, active_all: 1)

    @grader = user_with_pseudonym(name: "Grader", username: "grader@example.com", active_all: 1)

    @regular_assignment = @course.assignments.create!(
      title: "Regular Assignment",
      points_possible: 10,
      submission_types: "online_text_entry"
    )

    @other_assignment = @course.assignments.create!(
      title: "Other Assignment",
      points_possible: 10,
      submission_types: "online_text_entry"
    )

    @not_graded_assignment = @course.assignments.create!(
      title: "Not Graded Assignment",
      submission_types: "not_graded"
    )
  end

  describe "#perform" do
    it "returns false for assignments without any submissions" do
      assignment_ids = [@regular_assignment.id, @other_assignment.id]

      result = GraphQL::Batch.batch do
        Promise.all(assignment_ids.map do |id|
          Loaders::AssignmentLoaders::GradedSubmissionsExistLoader.load(id)
        end)
      end

      expect(result).to all(be false)
    end

    it "returns false for assignments with ungraded submissions" do
      @regular_assignment.submit_homework(@student1, body: "submission 1")
      @regular_assignment.submit_homework(@student2, body: "submission 2")

      result = GraphQL::Batch.batch do
        Loaders::AssignmentLoaders::GradedSubmissionsExistLoader.load(@regular_assignment.id)
      end

      expect(result).to be false
    end

    it "returns true for assignments with graded submissions" do
      submission1 = @regular_assignment.submit_homework(@student1, body: "submission 1")
      submission1.update!(
        score: 8.5,
        workflow_state: "graded",
        graded_at: Time.current,
        grader_id: @grader.id
      )

      submission2 = @regular_assignment.submit_homework(@student2, body: "submission 2")
      submission2.update!(
        score: 9.0,
        workflow_state: "graded",
        graded_at: Time.current,
        grader_id: @grader.id
      )

      result = GraphQL::Batch.batch do
        Loaders::AssignmentLoaders::GradedSubmissionsExistLoader.load(@regular_assignment.id)
      end

      expect(result).to be true
    end

    it "returns true if at least one submission is graded" do
      submission1 = @regular_assignment.submit_homework(@student1, body: "submission 1")
      submission1.update!(
        score: 8.5,
        workflow_state: "graded",
        graded_at: Time.current,
        grader_id: @grader.id
      )

      @regular_assignment.submit_homework(@student2, body: "submission 2")
      # submission2 remains ungraded

      result = GraphQL::Batch.batch do
        Loaders::AssignmentLoaders::GradedSubmissionsExistLoader.load(@regular_assignment.id)
      end

      expect(result).to be true
    end

    it "returns false for non-gradeable assignment types (not_graded)" do
      result = GraphQL::Batch.batch do
        Loaders::AssignmentLoaders::GradedSubmissionsExistLoader.load(@not_graded_assignment.id)
      end

      expect(result).to be false
    end

    it "can handle multiple assignments in a batch" do
      submission1 = @regular_assignment.submit_homework(@student1, body: "submission 1")
      submission1.update!(
        score: 8.5,
        workflow_state: "graded",
        graded_at: Time.current,
        grader_id: @grader.id
      )

      @other_assignment.submit_homework(@student2, body: "submission 2")

      assignment_ids = [@regular_assignment.id, @other_assignment.id, @not_graded_assignment.id]

      results = GraphQL::Batch.batch do
        Promise.all(assignment_ids.map do |id|
          Loaders::AssignmentLoaders::GradedSubmissionsExistLoader.load(id)
        end)
      end

      expect(results[0]).to be true  # regular_assignment has graded submission
      expect(results[1]).to be false # other_assignment has no graded submissions
      expect(results[2]).to be false # not_graded_assignment is not gradeable
    end

    it "returns false for non-existent assignment IDs" do
      non_existent_id = Assignment.maximum(:id).to_i + 1000

      result = GraphQL::Batch.batch do
        Loaders::AssignmentLoaders::GradedSubmissionsExistLoader.load(non_existent_id)
      end

      expect(result).to be false
    end

    it "handles mixed batch with existing and non-existing assignment IDs" do
      non_existent_id = Assignment.maximum(:id).to_i + 1000

      submission = @regular_assignment.submit_homework(@student1, body: "submission 1")
      submission.update!(
        score: 8.5,
        workflow_state: "graded",
        graded_at: Time.current,
        grader_id: @grader.id
      )

      assignment_ids = [@regular_assignment.id, non_existent_id, @other_assignment.id]

      results = GraphQL::Batch.batch do
        Promise.all(assignment_ids.map do |id|
          Loaders::AssignmentLoaders::GradedSubmissionsExistLoader.load(id)
        end)
      end

      expect(results[0]).to be true  # regular_assignment has graded submission
      expect(results[1]).to be false # non-existent assignment
      expect(results[2]).to be false # other_assignment has no graded submissions
    end
  end
end
