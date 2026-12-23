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

module Api::V1::Group
  include Api::V1::Json
  include Api::V1::Context
  include SectionRestrictionsHelper

  GROUP_MEMBER_LIMIT = 1000

  API_GROUP_JSON_OPTS = {
    only: %w[id name description group_category_id max_membership created_at],
    methods: %w[members_count storage_quota_mb],
  }.freeze

  API_GROUP_MEMBERSHIP_JSON_OPTS = {
    only: %w[id group_id user_id workflow_state created_at].freeze
  }.freeze

  def group_json(group, user, session, options = {})
    options.reverse_merge!(include_inactive_users: false)
    includes = options[:include] || []

    hash = api_json(group, user, session, API_GROUP_JSON_OPTS)
    hash.merge!(context_data(group))
    hash["context_name"] = group.context.name
    image = group.avatar_attachment
    hash["avatar_url"] = image && thumbnail_image_url(image)
    hash["role"] = group.group_category.role if group.group_category

    # Apply section restrictions to members_count if applicable
    if user_has_section_restrictions?(group.context, user)
      restricted_member_count = count_visible_group_members(group, user)
      hash["members_count"] = restricted_member_count
    end

    if includes.include?("users")
      users = if group.grants_right?(@current_user, :read_as_admin)
                group.users.order_by_sortable_name.limit(GROUP_MEMBER_LIMIT).distinct
              else
                group.participating_users_in_context(sort: true, include_inactive_users: options[:include_inactive_users]).limit(GROUP_MEMBER_LIMIT).distinct
              end

      # Apply section restrictions to users list if applicable
      if user_has_section_restrictions?(group.context, user)
        student_ids_in_sections = get_visible_student_ids_in_course(group.context, user)
        users = users.where(id: student_ids_in_sections)
      end

      active_user_ids = nil
      if options[:include_inactive_users]
        active_user_ids = group.participating_users_in_context.pluck("id").to_set
      end

      # TODO: this should be switched to user_display_json
      hash["users"] = users.map do |u|
        json = user_json(u, user, session)
        if options[:include_inactive_users] && active_user_ids
          json["active"] = active_user_ids.include?(u.id)
        end
        json
      end
    end

    if includes.include?("group_category")
      hash["group_category"] = group.group_category && group_category_json(group.group_category, user, session)
    end
    if includes.include?("favorites")
      hash["is_favorite"] = group.favorite_for_user?(user)
    end
    hash["sis_group_id"] = group.sis_source_id if group.root_account.grants_any_right?(user, session, :read_sis, :manage_sis)
    hash["has_submission"] = group.submission?
    hash["concluded"] = group.context.concluded? || group.context.deleted?

    if includes.include?("can_access")
      hash["can_access"] = group.grants_right?(@current_user, :read)
    end

    hash["non_collaborative"] = group.non_collaborative?

    hash
  end

  def group_membership_json(membership, user, session, options = {})
    includes = options[:include] || []
    hash = api_json(membership, user, session, API_GROUP_MEMBERSHIP_JSON_OPTS)
    if includes.include?("just_created")
      hash["just_created"] = membership.previously_new_record? || false
    end
    if membership.group.root_account.grants_any_right?(user, session, :read_sis, :manage_sis)
      hash["sis_group_id"] = membership.group.sis_source_id
    end
    hash
  end

  private

  def count_visible_group_members(group, user)
    visible_student_ids = get_visible_student_ids_in_course(group.context, user)
    group.users.where(id: visible_student_ids).count
  end
end
