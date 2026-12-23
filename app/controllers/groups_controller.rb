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

# @API Groups
#
# Teachers and account administrators assign users to teams for assignments
# and grading. A user can belong to one team per group category.
#
# @model Group
#     {
#       "id": "Group",
#       "description": "",
#       "properties": {
#         "id": {
#           "description": "The ID of the group.",
#           "example": 17,
#           "type": "integer"
#         },
#         "name": {
#           "description": "The display name of the group.",
#           "example": "Math Group 1",
#           "type": "string"
#         },
#         "description": {
#           "description": "A description of the group. This is plain text.",
#           "type": "string"
#         },
#         "members_count": {
#           "description": "The number of members currently in the group",
#           "example": 0,
#           "type": "integer"
#         },
#         "avatar_url": {
#           "description": "The url of the group's avatar",
#           "example": "https://<canvas>/files/avatar_image.png",
#           "type": "string"
#         },
#         "context_type": {
#           "description": "The course or account that the group belongs to. The pattern here is that whatever the context_type is, there will be an _id field named after that type. So if instead context_type was 'account', the course_id field would be replaced by an account_id field.",
#           "example": "Course",
#           "type": "string"
#         },
#         "context_name": {
#           "description": "The course or account name that the group belongs to.",
#           "example": "Course 101",
#           "type": "string"
#         },
#         "course_id": {
#           "example": 3,
#           "type": "integer"
#         },
#         "role": {
#           "description": "Imported groups have the imported role. Regular groups have a null role.",
#           "type": "string",
#           "allowableValues": {
#             "values": [
#               "imported"
#             ]
#           }
#         },
#         "group_category_id": {
#           "description": "The ID of the group's category.",
#           "example": 4,
#           "type": "integer"
#         },
#         "sis_group_id": {
#           "description": "The SIS ID of the group. Only included if the user has permission to view SIS information.",
#           "example": "group4a",
#           "type": "string"
#         },
#         "storage_quota_mb": {
#           "description": "the storage quota for the group, in megabytes",
#           "example": 50,
#           "type": "integer"
#         },
#         "users": {
#           "description": "optional: A list of users that are members in the group. Returned only if include[]=users. WARNING: this collection's size is capped (if there are an extremely large number of users in the group (thousands) not all of them will be returned). If you need to capture all the users in a group with certainty or experiencing slow response consider using the paginated /api/v1/groups/<group_id>/users endpoint.",
#           "type": "array",
#           "items": { "$ref": "User" }
#         },
#         "non_collaborative": {
#           "description": "Indicates whether this group category is non-collaborative. A value of true means these group categories rely on the manage_tags permissions and do not have collaborative features",
#           "type": "boolean"
#         }
#       }
#     }
#
class GroupsController < ApplicationController
  before_action :get_context
  before_action :check_limited_access_for_students, only: %i[create_file]

  include Api::V1::Attachment
  include Api::V1::Group
  include Api::V1::GroupCategory
  include Context
  include K5Mode
  include SectionRestrictionsHelper

  SETTABLE_GROUP_ATTRIBUTES = %w[
    name
    description
    group_category
    avatar_attachment
    storage_quota_mb
    max_membership
  ].freeze

  include TextHelper

  def context_group_members
    @group = @context
    if authorized_action(@group, @current_user, :read_roster)
      render json: @group.members_json_cached
    end
  end

  def unassigned_members
    category = @context.active_combined_group_and_differentiation_tag_categories.where(id: params[:category_id]).first
    return render json: {}, status: :not_found unless category

    if category.non_collaborative? && !@context.grants_any_right?(@current_user, *RoleOverride::GRANULAR_MANAGE_TAGS_PERMISSIONS)
      return render json: { message: "Not authorized to manage differentiation tag." },
                    status: :unauthorized
    end

    page = (params[:page] || 1).to_i
    per_page = Api.per_page_for(self, default: 15, max: 100)
    users = @context.users_not_in_groups(category.groups.active, order: User.sortable_name_order_by_clause("users"))

    # Apply section restrictions using helper for check and section IDs
    if user_has_section_restrictions?(@context, @current_user)
      user_section_ids = get_user_section_ids(@context, @current_user)
      users = users.where(enrollments: { course_section_id: user_section_ids })
    end

    users = users.paginate(page:, per_page:)

    if authorized_action(@context, @current_user, :manage)
      json = {
        pages: users.total_pages,
        current_page: users.current_page,
        next_page: users.next_page,
        previous_page: users.previous_page,
        total_entries: users.total_entries,
        users: users.map { |u| u.group_member_json(@context) }
      }
      render json:
    end
  end

  # @API List your groups
  #
  # Returns a paginated list of active groups for the current user.
  #
  # @argument context_type [String, "Account"|"Course"]
  #  Only include groups that are in this type of context.
  #
  # @example_request
  #     curl https://<canvas>/api/v1/users/self/groups?context_type=Account \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns [Group]
  def index
    return context_index if @context

    page_has_instui_topnav
    includes = { include: params[:include] }
    groups_scope = @current_user.current_groups

    respond_to do |format|
      format.html do
        groups_scope = groups_scope.where(context_type: params[:context_type]) if params[:context_type]
        groups_scope = groups_scope.preload(:group_category, :context, :root_account)

        groups = groups_scope.shard(@current_user).to_a
        groups.select! { |group| group.context_type != "Course" || group.context.grants_right?(@current_user, :read) }
        groups.sort_by! { |group| Canvas::ICU.collation_key(group&.name) }

        # Split the groups out into those in concluded courses and those not in concluded courses
        @current_groups, @previous_groups = groups.partition do |group|
          group.context_type != "Course" || !group.context.concluded?("StudentEnrollment")
        end
      end

      format.json do
        @groups = ShardedBookmarkedCollection.build(Group::Bookmarker, groups_scope.order(:name, :id)) do |scope|
          scope = scope.where(context_type: params[:context_type]) if params[:context_type]
          scope.preload(:group_category, :context)
        end
        @groups = Api.paginate(@groups, self, api_v1_current_user_groups_url)
        render json: @groups.map { |g| group_json(g, @current_user, session, includes) }
      end
    end
  end

  # @API List the groups available in a context.
  #
  # Returns the paginated list of active groups in the given context that are visible to user.
  #
  # @argument only_own_groups [Boolean]
  #  Will only include groups that the user belongs to if this is set
  #
  # @argument collaboration_state [String]
  #   Filter groups by their collaboration state:
  #   - "all": Return both collaborative and non-collaborative groups
  #   - "collaborative": Return only collaborative groups (default)
  #   - "non_collaborative": Return only non-collaborative groups
  #
  # @example_request
  #     curl https://<canvas>/api/v1/courses/1/groups \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns [Group]
  def context_index
    return unless authorized_action(@context, @current_user, :read_roster)

    page_has_instui_topnav
    @groups = @context.combined_groups_and_differentiation_tags.active
    unless params[:filter].nil?
      @groups = @groups.left_outer_joins(:users).where("groups.name ILIKE :query OR users.name ILIKE :query", query: "%#{ActiveRecord::Base.sanitize_sql_like(params[:filter])}%")
    end
    unless params[:user_id].nil?
      @groups = @groups.left_outer_joins(:users).where({ users: { id: params[:user_id] } })
    end
    collaboration_state = params[:collaboration_state].presence || "collaborative"
    case collaboration_state
    when "collaborative"
      @groups = @groups.where(non_collaborative: false)
    when "non_collaborative"
      return unless authorized_action(@context, @current_user, %i[manage_tags_add manage_tags_manage manage_tags_delete])

      @groups = @groups.where(non_collaborative: true)
    when "all"
      # IF FAIL, EXCLUDE NON-COLLABORATIVE
      unless @context.grants_any_right?(@current_user, *RoleOverride::GRANULAR_MANAGE_TAGS_PERMISSIONS)
        @groups = @groups.where(non_collaborative: false)
      end
    end

    @groups = all_groups = @groups.order(GroupCategory::Bookmarker.order_by, Group::Bookmarker.order_by)
                                  .eager_load(:group_category).preload(:root_account)

    if params[:section_restricted] && @context.is_a?(Course) && @context.user_is_student?(@current_user) && @context.membership_for_user(@current_user)&.limit_privileges_to_course_section
      hidden_ids = Group.ids_hidden_by_section_restriction(all_groups.pluck(:id), @current_user, @context)
      @groups = all_groups = all_groups.where.not(id: hidden_ids)
    end

    unless api_request?
      # The Groups end-point relies on the People's tab configuration since it's a subsection of it.
      return unless tab_enabled?(Course::TAB_PEOPLE)

      if @context.is_a?(Account)
        user_crumb = t("#crumbs.users", "Users")
        set_active_tab "users"
        @group_user_type = "user"
      else
        user_crumb = t("#crumbs.people", "People")
        set_active_tab "people"
        @group_user_type = "student"
        if @context.grants_right? @current_user, session, :read_as_admin
          set_student_context_cards_js_env
        end
      end

      add_crumb user_crumb, named_context_url(@context, :context_users_url)
      add_crumb t("#crumbs.groups", "Groups"), named_context_url(@context, :context_groups_url)
    end

    respond_to do |format|
      format.html do
        @categories = @context.combined_group_and_differentiation_tag_categories.active.order(GroupCategory.best_unicode_collation_key("name")).preload(:root_account)
        case collaboration_state
        when "collaborative"
          @categories = @categories.where(non_collaborative: false)
        when "non_collaborative"
          @categories = @categories.where(non_collaborative: true)
        when "all"
          # IF FAIL, EXCLUDE NON-COLLABORATIVE
          unless @context.grants_any_right?(@current_user, *RoleOverride::GRANULAR_MANAGE_TAGS_PERMISSIONS)
            @categories = @categories.where(non_collaborative: false)
          end
        end

        if @context.grants_any_right?(@current_user, session, *RoleOverride::GRANULAR_MANAGE_GROUPS_PERMISSIONS)
          categories_json = @categories.map { |cat| group_category_json(cat, @current_user, session, include: %w[progress_url unassigned_users_count groups_count]) }
          uncategorized = @context.groups.active.uncategorized.to_a
          if uncategorized.present?
            json = group_category_json(GroupCategory.uncategorized(context: @context), @current_user, session)
            json["groups"] = uncategorized.map { |group| group_json(group, @current_user, session) }
            categories_json << json
          end

          js_permissions = {
            can_add_groups: @context.grants_right?(@current_user, session, :manage_groups_add),
            can_manage_groups: @context.grants_right?(@current_user, session, :manage_groups_manage),
            can_delete_groups: @context.grants_right?(@current_user, session, :manage_groups_delete)
          }

          js_env({
                   group_categories: categories_json,
                   group_user_type: @group_user_type,
                   context_class_name: @context.class.name,
                   permissions: js_permissions
                 })

          if @context.is_a?(Course)
            # get number of sections with students in them so we can enforce a min group size for random assignment on sections
            js_env({
                     student_section_count: @context.enrollments.active_or_pending.where(type: "StudentEnrollment").distinct.count(:course_section_id)
                   })
          end

          # since there are generally lots of users in an account, always do large roster view
          if @context.is_a?(Account)
            js_env({ IS_LARGE_ROSTER: true }, overwrite: true)
          end
          render :context_manage_groups
        else
          return render_unauthorized_action if @context.is_a?(Account)

          @groups = @groups.merge(@current_user.current_groups.shard(@current_user))
          render :context_groups
        end
      end

      format.json do
        path = send(:"api_v1_#{@context.class.to_s.downcase}_user_groups_url")

        if value_to_boolean(params[:only_own_groups]) || !tab_enabled?(Course::TAB_PEOPLE, no_render: true)
          all_groups = all_groups.merge(@current_user.current_groups.shard(@current_user))
        end
        @paginated_groups = Api.paginate(all_groups, self, path)
        render json: @paginated_groups.map { |g|
          include_inactive_users = value_to_boolean(params[:include_inactive_users])
          group_json(g,
                     @current_user,
                     session,
                     include: Array(params[:include]),
                     include_inactive_users:).tap do |json|
            json[:group_category_name] = g.group_category.name if collaboration_state == "non_collaborative" && params[:user_id]
            json[:is_single_tag] = g.group_category.single_tag? if collaboration_state == "non_collaborative" && params[:user_id]
          end
        }
      end
    end
  end

  # @API Bulk fetch user tags for multiple users in a course
  #
  # Returns a mapping of user IDs to arrays of non-collaborative group (tag) IDs for each user in the given course.
  #
  # @argument course_id [Integer]
  #   The ID of the course context (from the route).
  #
  # @argument user_ids[] [Integer]
  #   An array of user IDs to fetch tags for.
  #
  # @example_request
  #     curl "https://<canvas>/api/v1/courses/1/bulk_user_tags?user_ids[]=35&user_ids[]=79" \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns [Hash]
  #   A mapping of user IDs to arrays of tag (group) IDs.
  #   Example:
  #     {
  #       "35": [5],
  #       "79": [3, 4, 5]
  #     }
  def bulk_user_tags
    return unless authorized_action(@context, @current_user, %i[manage_tags_add manage_tags_manage manage_tags_delete])

    course_id = params[:course_id].to_i

    @groups = Group.where(
      non_collaborative: true,
      context_type: "Course",
      context_id: course_id
    )

    user_ids = Array(params[:user_ids]).map(&:to_i)
    result = {}

    user_groups = @groups.left_outer_joins(:users)
                         .where(users: { id: user_ids })
                         .select("groups.id as group_id, users.id as user_id")
                         .distinct

    user_groups_by_user = user_groups.group_by(&:user_id)

    user_ids.each do |user_id|
      result[user_id] = user_groups_by_user[user_id]&.map(&:group_id) || []
    end
    render json: result
  end

  # @API Get a single group
  #
  # Returns the data for a single group, or a 401 if the caller doesn't have
  # the rights to see it.
  #
  # @example_request
  #     curl https://<canvas>/api/v1/groups/<group_id> \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns Group
  def show
    @group = api_find(Group.active, params[:group_id])
    return unless authorized_action(@group, @current_user, :read)

    render json: group_json(@group, @current_user, session, include: Array(params[:include]))
  end

  # @API Create a group
  #
  # Creates a team in a group category.
  #
  # @argument name [String]
  #  The name of the group
  #
  # @argument description [String]
  #  A description of the group
  #
  # @argument storage_quota_mb [Integer]
  #   The allowed file storage for the group, in megabytes. This parameter is
  #   ignored if the caller does not have the manage_storage_quotas permission.
  #
  # @argument sis_group_id [String]
  #   The sis ID of the group. Must have manage_sis permission to set.
  #
  # @example_request
  #     curl https://<canvas>/api/v1/group_categories/<group_category_id>/groups \
  #          -F 'name=Math Teachers' \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns Group
  def create
    group_params = api_request? ? params : params.require(:group)
    attrs = group_params.permit(:name, :description, :storage_quota_mb, :max_membership)
    if api_request?
      group_category = api_find(GroupCategory.active, params.require(:group_category_id))
      @context = group_category.context
    elsif group_params[:group_category_id]
      group_category = @context.active_combined_group_and_differentiation_tag_categories.find_by(id: group_params[:group_category_id])
      return render json: {}, status: :bad_request unless group_category
    end

    attrs.delete :storage_quota_mb unless @context.grants_right?(@current_user, session, :manage_storage_quotas)
    @group = @context.groups.temp_record(attrs)
    if group_category
      @group.group_category = group_category
      @group.non_collaborative = group_category.non_collaborative?
    end

    if authorized_action(@group, @current_user, :create)
      @group.set_default_account
      if (sis_id = params.delete :sis_group_id)
        if @group.root_account.grants_right?(@current_user, :manage_sis)
          @group.sis_source_id = sis_id
        else
          return render json: { message: "You must have manage_sis permission to set sis attributes" }, status: :unauthorized
        end
      end
      respond_to do |format|
        if @group.save
          flash[:notice] = t("notices.create_success", "Group was successfully created.")
          format.html { redirect_to named_context_url(@group.context, :context_groups_url) }
          format.json { render json: group_json(@group, @current_user, session, { include: %w[users group_category] }) }
        else
          format.html { redirect_to named_context_url(@context, :context_groups_url), alert: @group.errors.full_messages.to_sentence }
          format.json { render json: @group.errors, status: :bad_request }
        end
      end
    end
  end

  # @API Edit a group
  #
  # Modifies an existing group.  Note that to set an avatar image for the
  # group, you must first upload the image file to the group, and the use the
  # id in the response as the argument to this function.  See the
  # {file:file.file_uploads.html File Upload Documentation} for details on the file
  # upload workflow.
  #
  # @argument name [String]
  #  The name of the group
  #
  # @argument description [String]
  #  A description of the group
  #
  # @argument avatar_id [Integer]
  #   The id of the attachment previously uploaded to the group that you would
  #   like to use as the avatar image for this group.
  #
  # @argument storage_quota_mb [Integer]
  #   The allowed file storage for the group, in megabytes. This parameter is
  #   ignored if the caller does not have the manage_storage_quotas permission.
  #
  # @argument members[] [String]
  #   An array of user ids for users you would like in the group.
  #   Users omitted from the list are removed from the group.
  #
  # @argument sis_group_id [String]
  #   The sis ID of the group. Must have manage_sis permission to set.
  #
  # @argument override_sis_stickiness [boolean]
  #   Default is true. If false, any fields containing “sticky” changes will not be updated.
  #
  # @example_request
  #     curl https://<canvas>/api/v1/groups/<group_id> \
  #          -X PUT \
  #          -F 'name=Algebra Teachers' \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns Group
  def update
    find_group
    group_params = api_request? ? params : params.require(:group)
    attrs = group_params.permit(:name,
                                :description,
                                :avatar_id,
                                :storage_quota_mb,
                                :max_membership,
                                members: strong_anything)

    if !api_request? && params[:group][:group_category_id]
      group_category_id = params[:group].delete :group_category_id
      group_category = @context.group_categories.where(id: group_category_id).first
      return render json: {}, status: :bad_request unless group_category

      attrs[:group_category] = group_category
    end

    attrs.delete :storage_quota_mb unless @group.context.grants_right? @current_user, session, :manage_storage_quotas

    attrs[:avatar_attachment] = @group.active_images.where(id: attrs[:avatar_id]).first if attrs[:avatar_id]

    if authorized_action(@group, @current_user, :update)
      if (sis_id = params.delete :sis_group_id)
        if @group.root_account.grants_right?(@current_user, :manage_sis)
          @group.sis_source_id = sis_id
        else
          return render json: { message: "You must have manage_sis permission to update sis attributes" }, status: :unauthorized
        end
      end
      respond_to do |format|
        @group.transaction do
          if params[:override_sis_stickiness] && !value_to_boolean(params[:override_sis_stickiness])
            @group.update(attrs.slice(*(SETTABLE_GROUP_ATTRIBUTES - @group.stuck_sis_fields.map(&:to_s))))
          else
            @group.update(attrs.slice(*SETTABLE_GROUP_ATTRIBUTES))
          end
          if attrs[:members]
            user_ids = Api.value_to_array(attrs[:members]).map(&:to_i).uniq
            users = if @group.context
                      @group.context.users.where(id: user_ids)
                    else
                      User.where(id: user_ids)
                    end
            # Capture users being removed before set_users destroys their memberships
            removed_user_ids = @group.group_memberships.where.not(user_id: user_ids).pluck(:user_id)
            @memberships = @group.set_users(users)
            # Invalidate visibility caches for removed users (set_users uses destroy_all which bypasses callbacks)
            GroupMembership.invalidate_visibility_caches_for_group(@group, removed_user_ids) if removed_user_ids.any?
          end
        end

        if @group.errors.none?
          @group.users.touch_all
          flash[:notice] = t("notices.update_success", "Group was successfully updated.")
          format.html { redirect_to clean_return_to(params[:return_to]) || named_context_url(@group.context, :context_groups_url) }
          format.json { render json: group_json(@group, @current_user, session, { include: %w[users group_category] }) }
        else
          format.html { redirect_to named_context_url(@group.context, :context_groups_url), alert: @group.errors.full_messages.to_sentence }
          format.json { render json: @group.errors, status: :bad_request }
        end
      end
    end
  end

  # @API Delete a group
  #
  # Deletes a group and removes all members.
  #
  # @example_request
  #     curl https://<canvas>/api/v1/groups/<group_id> \
  #          -X DELETE \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns Group
  def destroy
    find_group
    if authorized_action(@group, @current_user, :delete)
      if @group.destroy
        flash[:notice] = t("notices.delete_success", "Group successfully deleted")
        respond_to do |format|
          format.html { redirect_to(dashboard_url) }
          format.json { render json: group_json(@group, @current_user, session) }
        end
      else
        respond_to do |format|
          format.html { redirect_to(dashboard_url) }
          format.json { render json: @group.errors, status: :bad_request }
        end
      end
    end
  end

  def add_user
    @group = @context
    if authorized_action(@group, @current_user, :manage)
      SubmissionLifecycleManager.with_executing_user(@current_user) do
        @membership = @group.add_user(User.find(params[:user_id]))
        if @membership.valid?
          @group.touch
          render json: @membership
        else
          render json: @membership.errors, status: :bad_request
        end
      end
    end
  end

  def remove_user
    @group = @context
    if authorized_action(@group, @current_user, :manage)
      @membership = @group.group_memberships.where(user_id: params[:user_id]).first
      @membership.destroy
      render json: @membership
    end
  end

  include Api::V1::User

  # @API List group's users
  #
  # Returns a paginated list of users in the group.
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
  # @example_request
  #     curl https://<canvas>/api/v1/groups/1/users \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns [User]
  def users
    return unless authorized_action(@context, @current_user, :read)

    search_term = params[:search_term].presence
    include_inactive = params[:exclude_inactive].present? ? !value_to_boolean(params[:exclude_inactive]) : true

    users = if search_term
              UserSearch.for_user_in_context(search_term, @context, @current_user, session, { include_inactive_enrollments: include_inactive })
            else
              UserSearch.scope_for(@context, @current_user, { include_inactive_enrollments: include_inactive })
            end

    # Apply section restrictions using helper for check and filtering
    if @context.context_type == "Course" && @context.context.course_sections.active.length > 1 && user_has_section_restrictions?(@context.context, @current_user)
      student_ids_in_sections = get_visible_student_ids_in_course(@context.context, @current_user)
      users = users.where(id: student_ids_in_sections)
    end

    includes = Array(params[:include])
    users = Api.paginate(users, self, api_v1_group_users_url)
    json_users = users_json(users, @current_user, session, includes, @context, nil, Array(params[:exclude]))
    if includes.include?("group_submissions") && @context.context_type == "Course"
      submissions_by_user = @context.group_category.submission_ids_by_user_id(users.map(&:id))
      json_users.each do |user|
        user[:group_submissions] = submissions_by_user[user[:id]]
      end
    end

    if (includes.include? "active_status") && (@context.context.is_a? Course)
      enrollments = Enrollment.active.where(user_id: json_users.pluck(:id), course_id: @context.context_id)

      inactive_students = enrollments.group_by(&:user_id).select { |_id, es| es.all?(&:hard_inactive?) }.map(&:first)
      json_users.each do |user|
        user[:is_inactive] = inactive_students.include?(user[:id])
      end
    end

    render json: json_users
  end

  # @API Upload a file
  #
  # Upload a file to the group.
  #
  # This API endpoint is the first step in uploading a file to a group.
  # See the {file:file.file_uploads.html File Upload Documentation} for details on
  # the file upload workflow.
  #
  # Only those with the "Manage Files" permission on a group can upload files
  # to the group. By default, this is anybody participating in the
  # group, or any admin over the group.
  def create_file
    @attachment = Attachment.new(context: @context)

    if params[:group_id].present?
      group = Group.find_by(id: params[:group_id])
      return render json: { message: "Group not found" }, status: :not_found unless group
      return render json: { message: "Not authorized to upload file to Differentiation Tag" }, status: :unauthorized if group.non_collaborative?
    elsif @context.is_a?(Group) || @context.is_a?(GroupCategory)
      return render json: { message: "Not authorized to upload file to Differentiation Tag" }, status: :unauthorized if @context.non_collaborative?
    end

    if authorized_action(@attachment, @current_user, :create)
      submit_assignment = value_to_boolean(params[:submit_assignment])
      opts = { check_quota: true, submit_assignment: }
      if submit_assignment && @context.respond_to?(:submissions_folder)
        opts[:check_quota] = false
        opts[:folder] = @context.submissions_folder
      end
      api_attachment_preflight(@context, request, opts)
    end
  end

  # @API Permissions
  # Returns permission information for the calling user in the given group.
  # See also the {api:AccountsController#permissions Account} and
  # {api:CoursesController#permissions Course} counterparts.
  #
  # @argument permissions[] [String]
  #   List of permissions to check against the authenticated user.
  #   Permission names are documented in the {api:RoleOverridesController#manageable_permissions List assignable permissions} endpoint.
  #
  # @example_request
  #     curl https://<canvas>/api/v1/groups/<group_id>/permissions \
  #       -H 'Authorization: Bearer <token>' \
  #       -d 'permissions[]=read_roster'
  #       -d 'permissions[]=manage'
  #
  # @example_response
  #   {'read_roster': 'true', 'manage': 'false'}
  def permissions
    get_context
    return unless authorized_action(@context, @current_user, :read)

    permissions = Array(params[:permissions]).map(&:to_sym)
    render json: @context.rights_status(@current_user, session, *permissions)
  end

  protected

  def find_group
    if api_request?
      @group = api_find(Group.active, params[:group_id])
    else
      @group = @context if @context.is_a?(Group)
      @group ||= api_find(@context ? @context.combined_groups_and_differentiation_tags : Group, params[:id])
    end
  end
end
