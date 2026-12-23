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

# @API Sections
#
# API for accessing section information.
#
# @model Section
#     {
#       "id": "Section",
#       "description": "",
#       "properties": {
#         "id": {
#           "description": "The unique identifier for the section.",
#           "example": 1,
#           "type": "integer"
#         },
#         "name": {
#           "description": "The name of the section.",
#           "example": "Section A",
#           "type": "string"
#         },
#         "sis_section_id": {
#           "description": "The sis id of the section. This field is only included if the user has permission to view SIS information.",
#           "example": "s34643",
#           "type": "string"
#         },
#         "integration_id": {
#           "description": "Optional: The integration ID of the section. This field is only included if the user has permission to view SIS information.",
#           "example": "3452342345",
#           "type": "string"
#         },
#         "course_id": {
#           "description": "The unique Canvas identifier for the course in which the section belongs",
#           "example": 7,
#           "type": "integer"
#         },
#         "sis_course_id": {
#           "description": "The unique SIS identifier for the course in which the section belongs. This field is only included if the user has permission to view SIS information.",
#           "example": 7,
#           "type": "string"
#         },
#         "start_at": {
#           "description": "the start date for the section, if applicable",
#           "example": "2012-06-01T00:00:00-06:00",
#           "type": "datetime"
#         },
#         "end_at": {
#           "description": "the end date for the section, if applicable",
#           "type": "datetime"
#         },
#         "restrict_enrollments_to_section_dates": {
#           "description": "Restrict user enrollments to the start and end dates of the section",
#           "type": "boolean"
#         },
#         "nonxlist_course_id": {
#           "description": "The unique identifier of the original course of a cross-listed section",
#           "type": "integer"
#         },
#         "total_students": {
#           "description": "optional: the total number of active and invited students in the section",
#           "example": 13,
#           "type": "integer"
#         },
#         "students": {
#           "description": "optional: A list of students that are included in the section. Returned only if include[]=students. WARNING: this collection's size is capped (if there are an extremely large number of users in the section (thousands) not all of them will be returned). If you need to capture all the users in a section with certainty or experiencing slow response consider using the paginated /api/v1/sections/<section_id>/users endpoint.",
#           "type": "array",
#           "items": { "$ref": "User" }
#         }
#       }
#     }
#
class SectionsController < ApplicationController
  before_action :require_context
  before_action :require_section, except: %i[index user_count]

  include Api::V1::Section
  include AvatarHelper

  # @API List course sections
  # A paginated list of the list of sections for this course.
  #
  # @argument include[] [String, "students"|"avatar_url"|"enrollments"|"total_students"]
  #   - "students": Associations to include with the group. Note: this is only
  #     available if you have permission to view users or grades in the course
  #   - "avatar_url": Include the avatar URLs for students returned.
  #   - "enrollments": If 'students' is also included, return the section
  #     enrollment for each student
  #   - "total_students": Returns the total amount of active and invited students
  #     for the course section
  #     to the caller
  #
  # @argument search_term [Optional, String]
  #   When included, searches course sections for the term. Returns only matching
  #   results. Term must be at least 2 characters.
  #
  # @returns [Section]
  def index
    if authorized_action(@context, @current_user, %i[read read_roster view_all_grades manage_grades])
      if params[:include].present? && !@context.grants_any_right?(@current_user, session, :read_roster, :view_all_grades, :manage_grades)
        params[:include] = nil
      end

      includes = Array(params[:include])
      search_term = params[:search_term]

      sections = @context.active_course_sections.order(CourseSection.best_unicode_collation_key("name"), :id)
      sections = CourseSection.search_by_attribute(sections, :name, search_term) if search_term.present?

      unless params[:all].present?
        sections = Api.paginate(sections, self, api_v1_course_sections_url)
      end

      render json: sections_json(sections, @current_user, session, includes)
    end
  end

  def user_count
    GuardRail.activate(:secondary) do
      # Limit 100 to avoid killing the servers, ppl should use search anyway with this amount of sections
      sections = @context.course_sections.active.order(CourseSection.best_unicode_collation_key("name")).limit(100)
      sections = sections.where("name ILIKE ?", "%#{params[:search]}%") if params[:search].present?

      if params[:exclude].present?
        exclude_ids = params[:exclude].map { |id| id.gsub("section_", "") }
        sections = sections.where.not(id: exclude_ids)
      end

      # This prevents N+1 queries without lots of added complexity, as we cant preload association scopes
      section_counts_by_section_id = Enrollment
                                     .select("course_section_id, count(*) as count")
                                     .not_fake.where.not(workflow_state: "rejected")
                                     .where(course_section_id: sections.select(:id))
                                     .active
                                     .group(:course_section_id)

      response = sections.map do |section|
        {
          id: section.id,
          name: section.name,
          user_count: section_counts_by_section_id.find { |count| count.course_section_id == section.id }&.count || 0,
          avatar_url: avatar_url_for_group,
          type: "context",
        }
      end
      render json: { sections: response }
    end
  end

  def require_section
    case @context
    when Course
      section_id = params[:section_id] || params[:id]
      @section = api_find(@context.active_course_sections, section_id)
    when CourseSection
      @section = @context
      raise ActiveRecord::RecordNotFound if @section.deleted? || @section.course.try(:deleted?)
    else
      raise ActiveRecord::RecordNotFound
    end
  end

  # @API Get section information
  # Gets details about a specific section
  #
  # @argument include[] [String, "students"|"avatar_url"|"enrollments"|"total_students"]
  #   - "students": Associations to include with the group. Note: this is only
  #     available if you have permission to view users or grades in the course
  #   - "avatar_url": Include the avatar URLs for students returned.
  #   - "enrollments": If 'students' is also included, return the section
  #     enrollment for each student
  #   - "total_students": Returns the total amount of active and invited students
  #     for the course section
  #     to the caller
  #
  # @returns Section
  def show
    if authorized_action(@section, @current_user, :read)
      render json: section_json(@section, @current_user, session, Array(params[:include]))
    end
  end

  # @API List section's users
  #
  # Returns a paginated list of users in the section.
  #
  # @argument search_term [String]
  #   The partial name or full ID of the users to match and return in the
  #   results list. Must be at least 2 characters.
  #
  # @argument include[] [String, "avatar_url"]
  #   "avatar_url": Include users' avatar_urls.
  #
  # @argument exclude_inactive [Boolean]
  #   Whether to filter out inactive users from the results. Defaults to
  #   false unless explicitly provided.
  #
  # @argument enrollment_type [String, "teacher"|"student"|"ta"|"designer"]
  #   When set, only return users with the specified enrollment type for the given section.
  #
  # @example_request
  #     curl https://<canvas>/api/v1/sections/1/users \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns [User]
  def users
    return unless authorized_action(@context, @current_user, :read)
    return unless authorized_action(@context.course, @current_user, :read_roster)

    user_can_interact_with_the_section = @context.course.sections_visible_to(@current_user).where(id: @context.id).exists?

    return render json: { error: "section is not visible to the current user" }, status: :forbidden unless user_can_interact_with_the_section

    search_params = {}
    search_params[:include_inactive_enrollments] = params[:exclude_inactive].present? ? !value_to_boolean(params[:exclude_inactive]) : true
    search_params[:enrollment_type] = params[:enrollment_type] if params[:enrollment_type].present?
    search_term = params[:search_term].presence

    users = if search_term
              UserSearch.for_user_in_context(search_term, @context, @current_user, session, search_params)
            else
              UserSearch.scope_for(@context, @current_user, search_params)
            end

    includes = Array(params[:include])
    users = Api.paginate(users, self, api_v1_section_users_url)
    json_users = users_json(users, @current_user, session, includes, @context, nil, Array(params[:exclude]))
    render json: json_users
  end
end
