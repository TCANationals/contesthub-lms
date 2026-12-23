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

module Mutations::AssignmentBase; end

class Mutations::AssignmentBase::AssignmentOverrideCreateOrUpdate < GraphQL::Schema::InputObject
  argument :due_at, Types::DateTimeType, required: false
  argument :id, ID, required: false
  argument :lock_at, Types::DateTimeType, required: false
  argument :unassign_item, Boolean, required: false
  argument :unlock_at, Types::DateTimeType, required: false

  argument :course_id, ID, required: false
  argument :course_section_id, ID, required: false
  argument :group_id, ID, required: false

  argument :student_ids, [ID], required: false
  argument :title, String, required: false
end

class Mutations::AssignmentBase::AssignmentInputBase < GraphQL::Schema::InputObject
  argument :ab_guid, [String], required: false
  argument :assignment_group_id, ID, required: false
  argument :assignment_overrides, [Mutations::AssignmentBase::AssignmentOverrideCreateOrUpdate], required: false
  argument :due_at, Types::DateTimeType, required: false
  argument :grading_standard_id, ID, required: false
  argument :grading_type, Types::AssignmentType::AssignmentGradingType, required: false
  argument :group_category_id, ID, required: false
  argument :important_dates, Boolean, required: false
  argument :lock_at, Types::DateTimeType, required: false
  argument :only_visible_to_overrides, Boolean, required: false
  argument :points_possible, Float, required: false
  argument :suppress_assignment, Boolean, required: false
  argument :unlock_at, Types::DateTimeType, required: false
end

class Mutations::AssignmentBase::AssignmentCreate < Mutations::AssignmentBase::AssignmentInputBase
  argument :course_id, ID, required: true
  argument :name, String, required: true
end

class Mutations::AssignmentBase::AssignmentUpdate < Mutations::AssignmentBase::AssignmentInputBase
  argument :set_assignment, Boolean, required: false
end

class Mutations::AssignmentBase::Mutation < Mutations::BaseMutation
  # we are required to wrap the update method with a proxy class because
  # we are required to include `Api` for instance methods within the module.
  # the main problem is that including the `Api` module conflicts with the
  # `Mutations::BaseMutation` class. so we have to segregate the two.
  #
  # probably a good idea to segregate anyways so we dont accidentally include
  # processing we dont want.
  class ApiProxy
    include Api
    include Api::V1::Assignment

    def initialize(request, working_assignment, session, current_user, in_app: true)
      @request = request
      @working_assignment = working_assignment
      @session = session
      @current_user = current_user
      @context = working_assignment.context
      @in_app = in_app
    end

    attr_reader :session

    delegate :context, to: :@working_assignment

    def grading_periods?
      @working_assignment.context.try(:grading_periods?)
    end

    def strong_anything
      ArbitraryStrongishParams::ANYTHING
    end

    delegate :value_to_boolean, to: :"Canvas::Plugin"

    def process_incoming_html_content(html)
      Api::Html::Content.process_incoming(html)
    end

    def load_root_account
      @domain_root_account = @request.env["canvas.domain_root_account"] || LoadAccount.default_domain_root_account
    end

    def in_app?
      @in_app
    end
  end

  # input arguments
  argument :allowed_attempts, Int, required: false
  argument :allowed_extensions, [String], required: false
  argument :assignment_group_id, ID, required: false
  argument :assignment_overrides, [Mutations::AssignmentBase::AssignmentOverrideCreateOrUpdate], required: false
  argument :description, String, required: false
  argument :due_at, Types::DateTimeType, required: false
  argument :grade_group_students_individually, Boolean, required: false
  argument :grading_standard_id, ID, required: false
  argument :grading_type, Types::AssignmentType::AssignmentGradingType, required: false
  argument :group_category_id, ID, required: false
  argument :group_set_id, ID, required: false
  argument :lock_at, Types::DateTimeType, required: false
  argument :module_ids, [ID], required: false
  argument :omit_from_final_grade, Boolean, required: false
  argument :only_visible_to_overrides, Boolean, required: false
  argument :points_possible, Float, required: false
  argument :position, Int, required: false
  argument :state, Types::AssignmentType::AssignmentStateType, required: false
  argument :submission_types, [Types::AssignmentSubmissionType], required: false
  argument :suppress_assignment, Boolean, required: false
  argument :unlock_at, Types::DateTimeType, required: false

  # the return data if the update is successful
  field :assignment, Types::AssignmentType, null: true

  def prepare_input_params!(input_hash, api_proxy)
    prepare_overrides!(input_hash, api_proxy)
    prepare_dates!(input_hash)

    # prepare other ids
    if input_hash.key? :assignment_group_id
      input_hash[:assignment_group_id] = GraphQLHelpers.parse_relay_or_legacy_id(input_hash[:assignment_group_id], "AssignmentGroup")
    end
    if input_hash.key? :group_set_id
      input_hash[:group_category_id] = GraphQLHelpers.parse_relay_or_legacy_id(input_hash.delete(:group_set_id), "GroupSet")
    end

    input_hash
  end

  def prepare_module_ids!(input_hash)
    if input_hash.key? :module_ids
      input_hash.delete(:module_ids).map { |id| GraphQLHelpers.parse_relay_or_legacy_id(id, "Module") }.map(&:to_i)
    end
  end

  def prepare_overrides!(input_hash, api_proxy)
    if input_hash.key?(:assignment_overrides) && input_hash[:assignment_overrides].present?
      api_proxy.load_root_account
      input_hash[:assignment_overrides].each do |override|
        if override[:id].blank?
          override.delete :id
        else
          override[:id] = GraphQLHelpers.parse_relay_or_legacy_id(override[:id], "AssignmentOverride")
        end
        override[:course_section_id] = GraphQLHelpers.parse_relay_or_legacy_id(override[:section_id], "Section") if override.key?(:section_id) && override[:section_id].present?
        override[:group_id] = GraphQLHelpers.parse_relay_or_legacy_id(override[:group_id], "Group") if override.key?(:group_id) && override[:group_id].present?
        override[:student_ids] = override[:student_ids].map { |id| GraphQLHelpers.parse_relay_or_legacy_id(id, "User") } if override.key?(:student_ids) && override[:student_ids].present?
      end
    end
  end

  def prepare_dates!(input)
    # graphql gives us back proper date objects but `update_assignment`
    # wants strings
    %i[due_at lock_at unlock_at].each do |date_field|
      if input[date_field]
        input[date_field] = input[date_field].iso8601
      end
    end
  end

  def ensure_modules(required_module_ids)
    content_tags = ContentTag.find(@working_assignment.context_module_tag_ids)
    current_module_ids = content_tags.map(&:context_module_id).uniq

    required_module_ids = required_module_ids.to_set
    current_module_ids = current_module_ids.to_set

    # we dont need to do anything if the current and required are the same.
    return if required_module_ids == current_module_ids

    # first, add all modules that are missing
    module_ids_to_add = (required_module_ids - current_module_ids).to_a
    unless module_ids_to_add.empty?
      ContextModule.find(module_ids_to_add).each do |context_module|
        context_module.add_item(id: @working_assignment.id, type: "assignment")
      end
    end

    # now remove all _tags_ that are not required
    (current_module_ids - required_module_ids).to_set.each do |module_id_to_remove|
      # assignments can be part of multiple modules, so we have to search through all the tags
      # and if context_module_id is the module to remove, then we need to delete the tag
      content_tags.each do |tag|
        if tag.context_module_id == module_id_to_remove
          tag.destroy
        end
      end
    end

    # we need to reload the assignment so things get returned correctly
    @working_assignment.reload
  end

  def ensure_destroyed
    # check for permissions no matter what
    raise GraphQL::ExecutionError, "insufficient permission" unless @working_assignment.grants_right? current_user, :delete

    # if we are already destroyed, then dont do anything
    return if @working_assignment.workflow_state == "deleted"

    # actually destroy now.
    SubmissionLifecycleManager.with_executing_user(@current_user) do
      @working_assignment.destroy
    end
  end

  def ensure_restored
    # if we are already not destroyed, then dont do anything
    return if @working_assignment.workflow_state != "deleted"
    raise GraphQL::ExecutionError, "insufficient permission" unless @working_assignment.grants_right? current_user, :delete

    @working_assignment.restore
  end
end
