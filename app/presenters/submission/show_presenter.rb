# frozen_string_literal: true

# Copyright (C) 2019 - present Instructure, Inc.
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

class Submission::ShowPresenter
  include Rails.application.routes.url_helpers
  include ApplicationHelper
  include GradeDisplay

  def initialize(submission:, current_user:, current_host: nil)
    @submission = submission
    @current_user = current_user

    @assignment = @submission.assignment
    @context = @assignment.context
    @current_host = current_host
  end

  def default_url_options
    { protocol: HostUrl.protocol, host: find_host }
  end

  def add_comment_url
    if viewing_as_grader?
      context_url(@context, :update_submission_context_gradebook_url)
    else
      submission_data_url
    end
  end

  def add_comment_method
    if viewing_as_grader?
      "POST"
    else
      "PUT"
    end
  end

  def submission_data_url(**additional_params)
    context_url(@context, :context_assignment_submission_url, @assignment.id, @submission.user_id, **additional_params)
  end

  def submission_preview_frame_url
    submission_data_url(preview: 1, rand: rand(999_999))
  end

  def comment_attachment_download_url(submission_comment:, attachment:)
    location = submission_comment.asset_string if @context.root_account.feature_enabled?(:file_association_access)
    submission_data_url(comment_id: submission_comment.id, download: attachment.id, location:)
  end

  def comment_attachment_template_url
    submission_data_url(comment_id: "{{ comment_id }}", download: "{{ id }}")
  end

  # this is superficial and should be fine, since this is only showing data, not saving data
  def entered_grade
    return "-" if @submission.score.nil?

    if @assignment.restrict_quantitative_data?(@current_user)
      if @assignment.grading_type == "pass_fail"
        return @submission.entered_grade
      end

      grade = @assignment.score_to_grade(@submission.score, force_letter_grade: true) if @submission.score
      replace_dash_with_minus(grade)
    elsif @assignment.grading_type == "letter_grade"
      replace_dash_with_minus(@submission.entered_grade)
    else
      @submission.entered_grade
    end
  end

  private

  def viewing_as_grader?
    @context.grants_right?(@current_user, :manage_grades)
  end

  def find_host
    return HostUrl.context_host(@context.root_account) unless @current_host

    HostUrl.context_host(@context.root_account, @current_host)
  end
end
