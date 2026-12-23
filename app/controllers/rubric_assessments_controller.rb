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

# @API Rubrics
# @subtopic RubricAssessments
#

class RubricAssessmentsController < ApplicationController
  before_action :require_context
  include Api::V1::SubmissionComment
  include GradingRevisionGuard

  # @API Create a single rubric assessment
  #
  # Returns the rubric assessment with the given id.
  # The returned object also provides the information of
  #   :ratings, :assessor_name, :related_group_submissions_and_assessments, :artifact
  #
  #
  # @argument course_id [Integer]
  #   The id of the course
  # @argument rubric_association_id [Integer]
  #   The id of the object with which this rubric assessment is associated
  # @argument graded_anonymously [Boolean]
  #   (optional) Defaults to false
  # @argument rubric_assessment [Hash]
  #   A Hash of data to complement the rubric assessment:
  #   The user id that refers to the person being assessed
  #     rubric_assessment[user_id]
  #   Assessment type. Valid types: 'grading' or 'self_assessment'
  #     rubric_assessment[assessment_type]
  #   The points awarded for this row.
  #     rubric_assessment[criterion_id][points]
  #   Comments to add for this row.
  #     rubric_assessment[criterion_id][comments]
  #   For each criterion_id, change the id by the criterion number, ex: criterion_123
  #   If the criterion_id is not specified it defaults to false, and nothing is updated.
  def create
    update
  end

  # @API Update a single rubric assessment
  #
  # Returns the rubric assessment with the given id.
  # The returned object also provides the information of
  #   :ratings, :assessor_name, :related_group_submissions_and_assessments, :artifact
  #
  #
  # @argument id [Integer]
  #   The id of the rubric assessment
  # @argument course_id [Integer]
  #   The id of the course
  # @argument rubric_association_id [Integer]
  #   The id of the object with which this rubric assessment is associated
  # @argument graded_anonymously [Boolean]
  #   (optional) Defaults to false
  # @argument rubric_assessment [Hash]
  #   A Hash of data to complement the rubric assessment:
  #   The user id that refers to the person being assessed
  #     rubric_assessment[user_id]
  #   Assessment type. Valid types: 'grading' or 'self_assessment'
  #     rubric_assessment[assessment_type]
  #   The points awarded for this row.
  #     rubric_assessment[criterion_id][points]
  #   Comments to add for this row.
  #     rubric_assessment[criterion_id][comments]
  #   For each criterion_id, change the id by the criterion number, ex: criterion_123
  #   If the criterion_id is not specified it defaults to false, and nothing is updated.
  def update
    @association = @context.rubric_associations.find(params[:rubric_association_id])
    @assessment = @association.rubric_assessments.where(id: params[:id]).first
    @association_object = @association.association_object

    # only check if there's no @assessment object, since that's the only time
    # this param matters (find_asset_for_assessment)
    user_id = @assessment.present? ? @assessment.user_id : resolve_user_id
    raise ActiveRecord::RecordNotFound if user_id.blank?

    # Funky flow to avoid a double-render, re-work it if you like
    if @assessment && !authorized_action(@assessment, @current_user, :update)
      nil
    else
      assessment_type = params.dig(:rubric_assessment, :assessment_type)
      unless %w[grading self_assessment].include?(assessment_type)
        return render json: { message: I18n.t("Invalid assessment type") }, status: :bad_request
      end

      begin
        @asset, @user = @association_object.find_asset_for_assessment(@association, user_id)
        unless @association.user_can_assess_for?(assessor: @current_user, assessee: @user, assessment_type:)
          return render_unauthorized_action
        end

        @assessment = @association.assess(
          assessor: @current_user,
          user: @user,
          artifact: @asset,
          assessment: params[:rubric_assessment],
          grading_revision: expected_grading_revision,
          graded_anonymously: value_to_boolean(params[:graded_anonymously])
        )
        if @asset.is_a?(Submission) && @association.assessments_unique_per_asset?(assessment_type)
          response.set_header("X-Grading-Revision", @asset.grading_revision)
        else
          @asset.reload
        end

        staff = @association_object.user_can_read_grades?(@current_user, session)
        assessment_methods = %i[ratings assessor_name]
        assessment_methods << :related_group_submissions_and_assessments if staff
        artifact_includes =
          case @asset
          when Submission
            excluded = [:submission_comments]
            excluded << :submission_history unless staff
            { artifact: Submission.json_serialization_full_parameters(except: excluded), rubric_association: {} }
          else
            [:artifact, :rubric_association]
          end
        json = @assessment.as_json(
          methods: assessment_methods,
          include: artifact_includes,
          include_root: false
        )

        if @asset.is_a?(Submission)
          submission = @asset
          submission.filter_attributes_for_user(json[:artifact], @current_user, session)
          json[:artifact][:grading_revision] = submission.grading_revision if assessment_type == "grading"
          json[:artifact][:submission_comments] = visible_submission_comments_json(
            assignment: submission.assignment,
            course: submission.assignment.course,
            current_user: @current_user,
            avatars: service_enabled?(:avatars),
            submission_comments: submission.visible_submission_comments_for(@current_user),
          )
        end

        render json:
      rescue Assignment::GradeError => e
        json = { errors: { base: e.to_s, error_code: e.error_code } }
        render json:, status: e.status_code || :bad_request
      end
    end
  end

  # @API Delete a single rubric assessment
  #
  # Deletes a rubric assessment
  #
  # @returns RubricAssessment
  def destroy
    @association = @context.rubric_associations.find(params[:rubric_association_id])
    @rubric = @association.rubric
    @assessment = @rubric.rubric_assessments.find(params[:id])
    if authorized_action(@assessment, @current_user, :delete)
      if @assessment.destroy
        render json: @assessment
      else
        render json: @assessment.errors, status: :bad_request
      end
    end
  end

  def export
    return unless authorized_action(@context, @current_user, [:manage_grades, :view_all_grades])

    assignment = @context.assignments.find(params[:assignment_id])

    if !assignment || !assignment.rubric_association
      return render json: { message: I18n.t("Assignment not found or does not have a rubric association") }, status: :bad_request
    end

    options = { filter: params[:filter] }

    send_data(
      RubricAssessmentExport.new(rubric_association: assignment.rubric_association, user: @current_user, options:).generate_file,
      type: "text/csv",
      filename: "export_rubric_assessments.csv",
      disposition: "attachment"
    )
  end

  private

  def resolve_user_id
    user_id = params[:rubric_assessment][:user_id]
    if user_id
      Api::ID_REGEX.match?(user_id) ? user_id.to_i : nil
    end
  end
end
