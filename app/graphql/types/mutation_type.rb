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

class PostgresTimeoutFieldExtension < GraphQL::Schema::FieldExtension
  def resolve(object:, arguments:, context:, **)
    GraphQLPostgresTimeout.wrap(context.query) do
      yield(object, arguments)
    end
  rescue GraphQLPostgresTimeout::Error
    raise GraphQL::ExecutionError, "operation timed out"
  end
end

class Types::MutationType < Types::ApplicationObjectType
  graphql_name "Mutation"

  ##
  # wraps all mutation fields with necessary
  # extensions (e.g. pg timeout)
  def self.field(*, **)
    super(*, **, extensions: [PostgresTimeoutFieldExtension, AuditLogFieldExtension])
  end

  field :create_group_in_set, mutation: Mutations::CreateGroupInSet
  field :create_group_set, mutation: Mutations::CreateGroupSet
  field :hide_assignment_grades, mutation: Mutations::HideAssignmentGrades
  field :hide_assignment_grades_for_sections, mutation: Mutations::HideAssignmentGradesForSections
  field :post_assignment_grades, mutation: Mutations::PostAssignmentGrades
  field :post_assignment_grades_for_sections, mutation: Mutations::PostAssignmentGradesForSections
  field :set_override_score, <<~MD, mutation: Mutations::SetOverrideScore
    Sets the overridden final score for the associated enrollment, optionally limited to a specific
    grading period. This will supersede the computed final score/grade if present.
  MD
  field :set_assignment_post_policy, <<~MD, mutation: Mutations::SetAssignmentPostPolicy
    Sets the post policy for the assignment.
  MD
  field :set_course_post_policy, <<~MD, mutation: Mutations::SetCoursePostPolicy
    Sets the post policy for the course, with an option to override and delete
    existing assignment post policies.
  MD
  field :accept_enrollment_invitation, mutation: Mutations::AcceptEnrollmentInvitation
  field :create_assignment, mutation: Mutations::CreateAssignment
  field :create_comment_bank_item, mutation: Mutations::CreateCommentBankItem
  field :create_internal_setting, mutation: Mutations::CreateInternalSetting
  field :create_module, mutation: Mutations::CreateModule
  field :create_submission_comment, mutation: Mutations::CreateSubmissionComment
  field :create_submission_draft, mutation: Mutations::CreateSubmissionDraft
  field :delete_comment_bank_item, mutation: Mutations::DeleteCommentBankItem
  field :delete_custom_grade_status, mutation: Mutations::DeleteCustomGradeStatus
  field :delete_internal_setting, mutation: Mutations::DeleteInternalSetting
  field :delete_submission_comment, mutation: Mutations::DeleteSubmissionComment
  field :delete_submission_draft, mutation: Mutations::DeleteSubmissionDraft
  field :mark_submission_comments_read, mutation: Mutations::MarkSubmissionCommentsRead
  field :post_draft_submission_comment, mutation: Mutations::PostDraftSubmissionComment
  field :reject_enrollment_invitation, mutation: Mutations::RejectEnrollmentInvitation
  field :save_rubric_assessment, mutation: Mutations::SaveRubricAssessment
  field :set_module_item_completion, mutation: Mutations::SetModuleItemCompletion
  field :set_override_status, mutation: Mutations::SetOverrideStatus
  field :set_rubric_self_assessment, mutation: Mutations::SetRubricSelfAssessment
  field :update_assignment, mutation: Mutations::UpdateAssignment
  field :update_comment_bank_item, mutation: Mutations::UpdateCommentBankItem
  field :update_gradebook_group_filter, mutation: Mutations::UpdateGradebookGroupFilter
  field :update_internal_setting, mutation: Mutations::UpdateInternalSetting
  field :update_rubric_assessment_read_state, mutation: Mutations::UpdateRubricAssessmentReadState
  field :update_speed_grader_settings, mutation: Mutations::UpdateSpeedGraderSettings
  field :update_split_screen_view_deeply_nested_alert, mutation: Mutations::UpdateSplitScreenViewDeeplyNestedAlert
  field :update_submission_grade, mutation: Mutations::UpdateSubmissionGrade
  field :update_submission_grade_status, mutation: Mutations::UpdateSubmissionGradeStatus
  field :update_submission_sticker, mutation: Mutations::UpdateSubmissionSticker
  field :update_submission_student_entered_score, mutation: Mutations::UpdateSubmissionStudentEnteredScore
  field :update_submissions_read_state, mutation: Mutations::UpdateSubmissionsReadState
  field :upsert_custom_grade_status, mutation: Mutations::UpsertCustomGradeStatus
  field :upsert_standard_grade_status, mutation: Mutations::UpsertStandardGradeStatus

  # TODO: Remove the in active development string from here once this is more
  #       finalized.
  field :create_submission, <<~MD, mutation: Mutations::CreateSubmission
    IN ACTIVE DEVELOPMENT, USE AT YOUR OWN RISK: Submit homework on an assignment.
  MD

  field :reorder_module_items, mutation: Mutations::ReorderModuleItems
  field :update_rubric_archived_state, mutation: Mutations::UpdateRubricArchivedState
end
