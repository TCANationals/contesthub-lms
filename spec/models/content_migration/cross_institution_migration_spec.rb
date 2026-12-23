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

require_relative "course_copy_helper"

describe ContentMigration do
  context "cross-institution migration" do
    include_context "course copy"

    before do
      @account = @copy_from.account
      account_admin_user user: @cm.user, account: @account

      # account rubric in assignment
      create_rubric_asmnt(@account)

      # account grading standard in assignment
      @assignment.grading_standard = grading_standard_for(@account)
      @assignment.save!

      # account question bank in course quiz
      @bank = @account.assessment_question_banks.create!(title: "account bank")
      @bank.assessment_questions.create!(question_data:         { "question_name" => "test question 1", "question_type" => "essay_question", "question_text" => "blah" })
      @quiz = @copy_from.quizzes.create!
      @quiz.quiz_groups.create! pick_count: 1, assessment_question_bank_id: @bank.id

      @export = run_export
    end

    it "retains external references when importing into the same root account" do
      run_import(@export.attachment_id)

      to_assignment = @copy_to.assignments.where(migration_id: mig_id(@assignment)).first
      expect(to_assignment.rubric.context).to eq @copy_to
      expect(to_assignment.grading_standard).to eq @standard
      expect(@copy_to.quizzes.first.quiz_groups.first.assessment_question_bank).to eq @bank
    end

    it "discards external references when importing into a different root account" do
      @copy_to.root_account.update_attribute(:uuid, "more_different_uuid")
      run_import(@export.attachment_id)

      to_assignment = @copy_to.assignments.where(migration_id: mig_id(@assignment)).first
      expect(to_assignment.rubric.context).to eq @copy_to
      expect(to_assignment.grading_standard).to be_nil
      expect(@copy_to.quizzes.first.quiz_groups.first.assessment_question_bank).to be_nil

      expect(@cm.warnings.detect { |w| w.include?("Couldn't find the question bank") }).not_to be_nil
      expect(@cm.warnings.detect { |w| w.include?("referenced a grading scheme that was not found") }).not_to be_nil
    end
  end
end
