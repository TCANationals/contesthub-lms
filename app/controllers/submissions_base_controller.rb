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

class SubmissionsBaseController < ApplicationController
  include GradebookSettingsHelpers
  include AssignmentsHelper
  include SubmissionsHelper

  include Api::V1::Rubric
  include Api::V1::SubmissionComment

  def show
    return unless authorized_action(@submission.context, @current_user, :read)

    @visible_rubric_assessments = @submission.visible_rubric_assessments_for(@current_user)

    if @submission&.user_id == @current_user.id
      @submission&.mark_read(@current_user)
    end

    respond_to do |format|
      @submission.limit_comments(@current_user, session)
      format.html do
        rubric_association = @assignment&.rubric_association
        rubric_association_json = rubric_association&.as_json
        unless rubric_association_json.nil?
          rubric_association_json["rubric_association"]["hide_points"] = rubric_association.hide_points(@current_user)
        end
        rubric = rubric_association&.rubric
        js_env({
                 nonScoringRubrics: @domain_root_account.feature_enabled?(:non_scoring_rubrics),
                 rubric: rubric ? rubric_json(rubric, @current_user, session, style: "full") : nil,
                 rubricAssociation: rubric_association_json ? rubric_association_json["rubric_association"] : nil,
                 media_comment_asset_string: @current_user.asset_string,
                 EMOJIS_ENABLED: @context.feature_enabled?(:submission_comment_emojis),
                 EMOJI_DENY_LIST: @context.root_account.settings[:emoji_deny_list]
               })
        js_bundle :submissions
        css_bundle :submission

        add_crumb(t("crumbs.assignments", "Assignments"), context_url(@context, :context_assignments_url))
        add_crumb(@assignment.title, context_url(@context, :context_assignment_url, @assignment.id))
        add_crumb(user_crumb_name)

        set_active_tab "assignments"

        render "submissions/show",
               stream: can_stream_template?,
               layout: (params[:embed] == "true") ? "mobile_embed" : true
      end

      format.json do
        submission_json_exclusions = []

        if @submission.submission_type == "online_quiz" &&
           @submission.hide_grade_from_student? &&
           !@assignment.grants_right?(@current_user, :grade)
          submission_json_exclusions << :body
        end

        options = Submission.json_serialization_full_parameters(
          except: %i[quiz_submission submission_history submission_comments]
        )
        render json: submission_with_comments_json(**options, except: submission_json_exclusions)
      end
    end
  end

  def update
    permissions = { user: @current_user, session:, include_permissions: false }
    submission_json_exclusions = []

    if @submission.submission_type == "online_quiz" &&
       @submission.hide_grade_from_student? &&
       !@assignment.grants_right?(@current_user, :grade)

      submission_json_exclusions << :body
    end

    if params[:submission][:student_entered_score] && @submission.grants_right?(@current_user, session, :comment)
      update_student_entered_score(params[:submission][:student_entered_score])

      render json: @submission.as_json(except: submission_json_exclusions, permissions:)
      return
    end

    if authorized_action(@submission, @current_user, :comment)
      params[:submission][:commenter] = @current_user
      admin_in_context = !@context_enrollment || @context_enrollment.admin?

      error = nil
      if params[:attachments]
        params[:submission][:comment_attachments] = params[:attachments].keys.map do |idx|
          attachment_json = params[:attachments][idx].permit(Attachment.permitted_attributes)
          attachment_json[:user] = @current_user
          attachment = @assignment.attachments.new(attachment_json.except(:uploaded_data))
          Attachments::Storage.store_for_attachment(attachment, attachment_json[:uploaded_data])
          attachment.save!
          attachment
        end
      end
      unless @submission.grants_right?(@current_user, session, :submit)
        params[:submission] = {
          attempt: params[:submission][:attempt],
          comment: params[:submission][:comment],
          comment_attachments: params[:submission][:comment_attachments],
          media_comment_id: params[:submission][:media_comment_id],
          media_comment_type: params[:submission][:media_comment_type],
          commenter: @current_user,
          group_comment: params[:submission][:group_comment],
          hidden: @submission.hide_grade_from_student? && admin_in_context,
          draft_comment: Canvas::Plugin.value_to_boolean(params[:submission][:draft_comment])
        }
        params[:submission].delete(:attempt) unless @context.feature_enabled?(:assignments_2_student)
      end
      begin
        @submissions = @assignment.update_submission(@user, params[:submission].to_unsafe_h)
      rescue => e
        Canvas::Errors.capture_exception(:submissions, e)
        logger.error(e)
        error = e
      end
      respond_to do |format|
        if @submissions
          @submissions = @submissions.select { |s| s.grants_right?(@current_user, session, :read) }
          @submissions.each do |s|
            s.limit_comments(@current_user, session) unless @submission.grants_right?(@current_user, session, :submit)
          end

          flash[:notice] = t("assignment_submitted", "Assignment submitted.")

          format.html { redirect_to course_assignment_url(@context, @assignment) }

          json_args = Submission.json_serialization_full_parameters({
                                                                      except: [:quiz_submission, :submission_history]
                                                                    }).merge(except: submission_json_exclusions, permissions:)
          json_args[:methods].delete(:submission_comments)

          submissions_json = @submissions.map do |submission|
            submission_json = submission.as_json(json_args)
            submission_json[:submission][:submission_comments] = visible_submission_comments_json(
              assignment: @assignment,
              avatars: service_enabled?(:avatars),
              submission_comments: submission.visible_submission_comments_for(@current_user),
              current_user: @current_user,
              course: @context
            )
            submission_json
          end

          format.json { render json: submissions_json, status: :created, location: course_gradebook_url(@submission.assignment.context) }
          format.text { render json: submissions_json, status: :created, location: course_gradebook_url(@submission.assignment.context) }
        else
          @error_message = t("errors_update_failed", "Update Failed")
          flash[:error] = @error_message

          error_json = { base: @error_message }

          error_json[:error_code] = error.error_code if error.respond_to?(:error_code)
          error_status = (error.respond_to?(:status_code) && error.status_code) || :bad_request

          format.html { render :show, id: @assignment.context.id }
          format.json { render json: { errors: error_json }, status: error_status }
          format.text { render json: { errors: error_json }, status: error_status }
        end
      end
    end
  end

  def redo_submission
    if !(@assignment.can_reassign?(@current_user) && @submission.cached_due_date)
      render_unauthorized_action
    elsif @assignment.locked_for?(@submission.user)
      render json: {
               errors: {
                 message: "Assignment is locked for student.",
                 error_code: "ASSIGNMENT_LOCKED"
               }
             },
             status: :unprocessable_content
    else
      @submission.update!(redo_request: true)
      head :no_content
    end
  end

  private

  def update_student_entered_score(score)
    new_score = sanitize_student_entered_score(score)
    # TODO: fix this by making the callback optional
    # intentionally skipping callbacks here to fix a bug where entering a
    # what-if grade for a quiz can put the submission back in a 'pending review' state
    @submission.update_column(:student_entered_score, new_score)
  end

  protected

  # Nested Active Record serialization does not propagate viewer permissions.
  def submission_with_comments_json(**options)
    permissions = { user: @current_user, session:, include_permissions: false }
    json = @submission.as_json(**options, permissions:)
    json[:submission][:submission_comments] = @submission.visible_submission_comments_for(@current_user).map do |comment|
      { submission_comment: legacy_submission_comment_json(comment, @current_user) }
    end
    json
  end
end
