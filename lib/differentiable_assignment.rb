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

module DifferentiableAssignment
  def differentiated_assignments_applies?
    !visible_to_everyone
  end

  def visible_to_user?(user)
    return true unless differentiated_assignments_applies?
    return false if user.nil?

    is_visible = false
    Shard.with_each_shard(user.associated_shards) do
      visible_instances = DifferentiableAssignment.filter([self], user, context) do |_, user_ids|
        conditions = { user_id: user_ids }
        conditions[column_name] = id
        conditions[:course_ids] = [context.id] if context.instance_of?(::Course)
        visible(conditions)
      end
      is_visible = true if visible_instances.any?
    end
    is_visible
  end

  def visible(conditions)
    case class_name
    when "Assignment"
      AssignmentVisibility::AssignmentVisibilityService.assignments_visible_to_students(user_ids: conditions[:user_id], assignment_ids: conditions[:assignment_id], course_ids: conditions[:course_ids])
    when "ContextModule"
      ModuleVisibility::ModuleVisibilityService.modules_visible_to_students(user_ids: conditions[:user_id], context_module_ids: conditions[:context_module_id], course_ids: conditions[:course_ids])
    when "WikiPage"
      WikiPageVisibility::WikiPageVisibilityService.wiki_pages_visible_to_students(user_ids: conditions[:user_id], wiki_page_ids: conditions[:wiki_page_id], course_ids: conditions[:course_ids])
    else
      QuizVisibility::QuizVisibilityService.quizzes_visible_to_students(quiz_ids: conditions[:quiz_id], user_ids: conditions[:user_id], course_ids: conditions[:course_ids])
    end
  end

  def column_name
    case class_name
    when "Assignment"
      :assignment_id
    when "ContextModule"
      :context_module_id
    when "WikiPage"
      :wiki_page_id
    else
      :quiz_id
    end
  end

  def self.filter(collection, user, context, opts = {})
    return collection if teacher_or_public_user?(user, context, opts)

    yield(collection, [user.id])
  end

  # can filter scope of Assignments, Quizzes, or ContentTags
  def self.scope_filter(scope, user, context, opts = {})
    context.shard.activate do
      filter(scope, user, context, opts) do |filtered_scope, user_ids|
        if filtered_scope&.model&.name == "Assignment"
          filtered_scope.visible_to_students_in_course_with_da(user_ids, [context.id], filtered_scope)
        else
          filtered_scope.visible_to_students_in_course_with_da(user_ids, [context.id])
        end
      end
    end
  end

  # private
  def self.teacher_or_public_user?(user, context, opts)
    return true if opts[:is_teacher] == true

    RequestCache.cache("teacher_or_public_user", user, context) do
      Rails.cache.fetch([context, user, "teacher_or_public_user"].cache_key) do
        if context.includes_user?(user)
          permissions_implying_visibility = [:read_as_admin, :manage_grades, *RoleOverride::GRANULAR_MANAGE_ASSIGNMENT_PERMISSIONS]
          permissions_implying_visibility << RoleOverride::GRANULAR_MANAGE_COURSE_CONTENT_PERMISSIONS if context.is_a?(Course)
          context.grants_any_right?(user, *permissions_implying_visibility)
        else
          true
        end
      end
    end
  end
end
