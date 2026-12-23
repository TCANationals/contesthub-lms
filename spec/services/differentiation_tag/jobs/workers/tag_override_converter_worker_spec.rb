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

describe DifferentiationTag::Jobs::Workers::TagOverrideConverterWorker do
  let(:course) { course_factory(active_all: true) }
  let(:teacher) { teacher_in_course(active_all: true, course:).user }
  let(:first_student) { student_in_course(active_all: true, course:).user }
  let(:second_student) { student_in_course(active_all: true, course:).user }

  def enable_differentiation_tags_for_context
    course.account.settings[:allow_assign_to_differentiation_tags] = { value: true }
    course.account.save!
  end

  def create_diff_tag_override_for(learning_object, tag, dates = {})
    if dates.empty?
      learning_object.assignment_overrides.create!(set_type: "Group", set: tag)
    else
      learning_object.assignment_overrides.create!(
        set_type: "Group",
        set: tag,
        due_at: dates[:due_at],
        unlock_at: dates[:unlock_at],
        lock_at: dates[:lock_at]
      )
    end
  end

  def get_user_ids_from_adhoc_override(override)
    override.assignment_override_students.pluck(:user_id)
  end

  describe "#perform" do
    before do
      enable_differentiation_tags_for_context

      # Create one type of learning object for course
      @assignment = course.assignments.create!(title: "Test Assignment")
      @quiz = course.quizzes.create!(title: "Test Quiz")
      @wiki_page = course.wiki_pages.create!(title: "Test Wiki Page")

      # Create tags
      @learning_level_category = course.group_categories.create!(name: "Learning Level", non_collaborative: true)
      @honors_tag = course.groups.create!(name: "Honors", group_category: @learning_level_category, non_collaborative: true)
      @regular_tag = course.groups.create!(name: "Regular", group_category: @learning_level_category, non_collaborative: true)

      # Place student 1 in "Honors" tag
      @honors_tag.add_user(first_student, "accepted")

      # Place student 2 in "Regular" tag
      @regular_tag.add_user(second_student, "accepted")

      # Create tag overrides for each learning object
      honors_dates = { due_at: 2.days.from_now, unlock_at: 1.day.from_now, lock_at: 3.days.from_now }
      regular_dates = { due_at: 3.days.from_now, unlock_at: 2.days.from_now, lock_at: 4.days.from_now }
      create_diff_tag_override_for(@assignment, @honors_tag, honors_dates)
      create_diff_tag_override_for(@assignment, @regular_tag, regular_dates)

      create_diff_tag_override_for(@quiz, @honors_tag, honors_dates)
      create_diff_tag_override_for(@quiz, @regular_tag, regular_dates)

      create_diff_tag_override_for(@wiki_page, @honors_tag)
      create_diff_tag_override_for(@wiki_page, @regular_tag)
    end

    it "converts tag overrides for course" do
      job_progress = Progress.create!(context_type: "Course", context_id: course.id, tag: DifferentiationTag::DELAYED_JOB_TAG)

      described_class.perform(course)

      job_progress.reload
      expect(job_progress.workflow_state).to eq("completed")
      expect(job_progress.completion).to eq(100)

      # Check that tag overrides were converted to adhoc overrides
      assignment_adhoc_overrides = @assignment.assignment_overrides.active.adhoc
      expect(assignment_adhoc_overrides.count).to eq(2)
      user_ids = assignment_adhoc_overrides.flat_map { |override| get_user_ids_from_adhoc_override(override) }
      expect(user_ids).to contain_exactly(first_student.id, second_student.id)
      expect(@assignment.assignment_overrides.active.where(set_type: "Group").count).to eq(0)

      quiz_overrides = @quiz.assignment_overrides.active.adhoc
      expect(quiz_overrides.count).to eq(2)
      user_ids = quiz_overrides.flat_map { |override| get_user_ids_from_adhoc_override(override) }
      expect(user_ids).to contain_exactly(first_student.id, second_student.id)
      expect(@quiz.assignment_overrides.active.where(set_type: "Group").count).to eq(0)

      wiki_page_overrides = @wiki_page.assignment_overrides.active.adhoc
      expect(wiki_page_overrides.count).to eq(2)
      user_ids = wiki_page_overrides.flat_map { |override| get_user_ids_from_adhoc_override(override) }
      expect(user_ids).to contain_exactly(first_student.id, second_student.id)
      expect(@wiki_page.assignment_overrides.active.where(set_type: "Group").count).to eq(0)
    end
    it "removes orphaned tag overrides" do
      job_progress = Progress.create!(context_type: "Course", context_id: course.id, tag: DifferentiationTag::DELAYED_JOB_TAG)

      # Delete the assignment to simulate an orphaned tag override
      @assignment.destroy
      expect(@assignment.assignment_overrides.active.count).to eq(2) # Should still have 2 tag overrides

      described_class.perform(course)

      job_progress.reload
      expect(job_progress.workflow_state).to eq("completed")
      expect(job_progress.completion).to eq(100)

      # Check that the orphaned tag overrides were removed
      expect(@assignment.assignment_overrides.active.count).to eq(0)
    end

    it "handles errors correctly" do
      job_progress = Progress.create!(context_type: "Course", context_id: course.id, tag: DifferentiationTag::DELAYED_JOB_TAG)

      # Simulate an error in the conversion process
      allow(DifferentiationTag::OverrideConverterService).to receive(:convert_tags_to_adhoc_overrides_for)
        .and_return(["Simulated conversion error"])

      expect { described_class.perform(course) }.to raise_error(DifferentiationTag::DifferentiationTagServiceError)

      job_progress.reload
      expect(job_progress.workflow_state).to eq("failed")
    end
  end
end
