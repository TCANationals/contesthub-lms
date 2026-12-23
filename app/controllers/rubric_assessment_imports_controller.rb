# frozen_string_literal: true

#
# Copyright (C) 2024 - present Instructure, Inc.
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

class RubricAssessmentImportsController < ApplicationController
  before_action :require_context

  def show
    import = RubricAssessmentImport.where(course: @context, assignment_id: params[:assignment_id]).find(params[:id])
    return unless authorized_action(import.assignment.rubric_association, @current_user, :view_rubric_assessments)

    render_import(import)
  end

  def create
    file_obj = params[:attachment]
    if file_obj.nil?
      return render json: { message: I18n.t("No file attached") }, status: :bad_request
    end

    return unless authorized_action(@context, @current_user, :manage_grades)

    assignment = @context.assignments.active.find(params[:assignment_id])
    unless assignment.rubric_association
      return render json: { message: I18n.t("Assignment not found or does not have a rubric association") }, status: :bad_request
    end

    return unless authorized_action(assignment.rubric_association, @current_user, :view_rubric_assessments)

    import = RubricAssessmentImport.create_with_attachment(
      assignment, file_obj, @current_user
    )

    import.schedule
    render_import(import)
  end

  private

  def render_import(import)
    import_response = api_json(import, @current_user, session)
    import_response[:user] = user_json(import.user, @current_user, session) if import.user
    import_response[:attachment] = import.attachment.slice(:id, :filename, :size)
    render json: import_response
  end
end
