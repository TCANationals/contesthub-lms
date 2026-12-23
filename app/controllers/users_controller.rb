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

# @API Users
# API for accessing information on the current and other users.
#
# Throughout this API, the `:user_id` parameter can be replaced with `self` as
# a shortcut for the id of the user accessing the API. For instance,
# `users/:user_id/page_views` can be accessed as `users/self/page_views` to
# access the current user's page views.
#
# @model UserDisplay
#     {
#       "id": "UserDisplay",
#       "description": "This mini-object is used for secondary user responses, when we just want to provide enough information to display a user.",
#       "properties": {
#         "id": {
#           "description": "The ID of the user.",
#           "example": 2,
#           "type": "integer",
#           "format": "int64"
#         },
#         "short_name": {
#           "description": "A short name the user has selected, for use in less formal places through the site.",
#           "example": "Shelly",
#           "type": "string"
#         },
#         "avatar_image_url": {
#           "description": "If avatars are enabled, this field will be included and contain a url to retrieve the user's avatar.",
#           "example": "https://en.gravatar.com/avatar/d8cb8c8cd40ddf0cd05241443a591868?s=80&r=g",
#           "type": "string"
#         },
#         "html_url": {
#           "description": "URL to access user, either nested to a context or directly.",
#           "example": "https://school.instructure.com/courses/:course_id/users/:user_id",
#           "type": "string"
#         }
#       }
#     }
#
#
#
class UsersController < ApplicationController
  include SectionTabHelper
  include I18nUtilities
  include CustomColorHelper
  include DashboardHelper
  include Api::V1::Submission

  skip_before_action :require_user, only: :avatar_image
  before_action :reject_student_view_student, only: %i[user_dashboard masquerade]
  before_action :require_login_management, only: :create
  before_action :check_limited_access_for_students, only: %i[create_file set_custom_color]

  MAX_UUIDS_IN_FILTER = 100

  def grades
    @user = User.where(id: params[:user_id]).first if params[:user_id].present?
    @user ||= @current_user
    if authorized_action(@user, @current_user, :read_grades)
      crumb_url = polymorphic_url([@current_user]) if @user.grants_right?(@current_user, session, :view_statistics)
      add_crumb(@current_user.short_name, crumb_url)
      add_crumb(t("crumbs.grades", "Grades"), grades_path)

      current_active_enrollments = @user
                                   .enrollments
                                   .current
                                   .preload(:course, :enrollment_state, :scores)
                                   .shard(@user)
                                   .to_a

      @presenter = GradesPresenter.new(current_active_enrollments)

      if @presenter.has_single_enrollment?
        redirect_to course_grades_url(@presenter.single_enrollment.course_id)
        return
      end

      @grading_periods = collected_grading_periods_for_presenter(
        @presenter, params[:course_id], params[:grading_period_id]
      )
      @grades = grades_for_presenter(@presenter, @grading_periods)
      js_env({ grades_for_student_url: })

      @page_title = t(:page_title, "Grades")
      js_bundle :user_grades
      css_bundle :user_grades
      render stream: can_stream_template?
    end
  end

  def grades_for_student
    enrollment = Enrollment.active.find(params[:enrollment_id])
    return unless authorized_action(enrollment, @current_user, :read_grades)

    grading_period_id = generate_grading_period_id(params[:grading_period_id])
    opts = { grading_period_id: } if grading_period_id

    grade_data = { hide_final_grades: enrollment.course.hide_final_grades? }

    if enrollment.course.grants_any_right?(@current_user, session, :manage_grades, :view_all_grades)
      grade_data[:unposted_grade] = enrollment.unposted_current_score(opts)
      grade_data[:grade] = enrollment.computed_current_score(opts)
      # since this page is read_only, and enrollment.computed_current_score(opts) is a percentage value,
      # we can convert this into letter-grade
    else
      grade_data[:grade] = enrollment.effective_current_score(opts)
    end
    grading_standard = enrollment.course.grading_standard_or_default
    grade_data[:restrict_quantitative_data] = enrollment.course.restrict_quantitative_data?(@current_user)
    grade_data[:grading_scheme] = grading_standard.data
    grade_data[:points_based_grading_scheme] = grading_standard.points_based?
    grade_data[:scaling_factor] = grading_standard.scaling_factor

    render json: grade_data
  end

  # @API List users in account
  # A paginated list of users associated with this account.
  #
  # @argument search_term [String]
  #   The partial name or full ID of the users to match and return in the
  #   results list. Must be at least 3 characters.
  #
  #   Note that the API will prefer matching on canonical user ID if the ID has
  #   a numeric form. It will only search against other fields if non-numeric
  #   in form, or if the numeric value doesn't yield any matches. Queries by
  #   administrative users will search on SIS ID, Integration ID, login ID,
  #   name, or email address
  #
  # @argument enrollment_type [String]
  #   When set, only return users enrolled with the specified course-level base role.
  #   This can be a base role type of 'student', 'teacher',
  #   'ta', or 'designer'.
  #
  # @argument sort [String, "username"|"email"|"sis_id"|"integration_id"|"last_login"|"id"]
  #   The column to sort results by. For efficiency, use +id+ if you intend to retrieve
  #   many pages of results. In the future, other sort options may be rate-limited
  #   after 50 pages.
  #
  # @argument order [String, "asc"|"desc"]
  #   The order to sort the given column by.
  #
  # @argument include_deleted_users [Boolean]
  #   When set to true and used with an account context, returns users who have deleted
  #   pseudonyms for the context
  #
  # @argument uuids [Array]
  #   When set, only return users with the specified UUIDs. UUIDs after the first 100
  #   are ignored.
  #
  #  @example_request
  #    curl https://<canvas>/api/v1/accounts/self/users?search_term=<search value> \
  #       -X GET \
  #       -H 'Authorization: Bearer <token>'
  #
  # @returns [User]
  def api_index
    get_context
    return unless authorized_action(@context, @current_user, :read_roster)

    includes = (params[:include] || []) & %w[avatar_url email last_login time_zone uuid ui_invoked]
    includes << "last_login" if params[:sort] == "last_login" && !includes.include?("last_login")
    include_deleted_users = value_to_boolean(params[:include_deleted_users])
    includes << "deleted_pseudonyms" if include_deleted_users

    search_term = params[:search_term].presence

    if search_term
      users = UserSearch.for_user_in_context(search_term,
                                             @context,
                                             @current_user,
                                             session,
                                             {
                                               order: params[:order],
                                               sort: params[:sort],
                                               enrollment_role_id: params[:role_filter_id],
                                               enrollment_type: params[:enrollment_type],
                                               include_deleted_users:
                                             })
    else
      users = UserSearch.scope_for(@context,
                                   @current_user,
                                   {
                                     order: params[:order],
                                     sort: params[:sort],
                                     enrollment_role_id: params[:role_filter_id],
                                     enrollment_type: params[:enrollment_type],
                                     include_deleted_users:
                                   })
      users = users.with_last_login if params[:sort] == "last_login"
    end

    if params[:uuids].present? && Array(params[:uuids]).size > MAX_UUIDS_IN_FILTER
      return render json: { error: "Too many UUIDs in filter. Current limit is #{MAX_UUIDS_IN_FILTER}" }, status: :bad_request
    end

    if params[:uuids].present? && (uuids = Array(params[:uuids]).flatten)
      users = users.where(uuid: uuids)
    end

    users.preload(:pseudonyms) if includes.include? "deleted_pseudonyms"

    page_opts = { total_entries: nil }
    if in_app? || includes.include?("ui_invoked")
      page_opts = {} # let Folio calculate total entries
      includes.delete("ui_invoked")
    elsif params[:sort] == "id"
      # for a more efficient way to retrieve many pages in bulk
      users = BookmarkedCollection.wrap(SortableBookmarker.new(User, params[:order] == "desc", :id),
                                        users,
                                        count_total_entries: false)
    end

    GuardRail.activate(:secondary) do
      users = Api.paginate(users, self, api_v1_account_users_url, page_opts)

      preload_profiles = @domain_root_account.enable_profiles?
      user_json_preloads(users, preload_email: includes.include?("email"), profile: preload_profiles)

      if includes.include?("last_login") && params[:sort] != "last_login"
        User.preload_last_login(users, @context.resolved_root_account_id)
      end

      render json: users.map { |u| user_json(u, @current_user, session, includes) }
    end
  end

  before_action :require_password_session, only: [:masquerade]
  def masquerade
    @user = api_find(User, params[:user_id])
    return render_unauthorized_action unless @user.can_masquerade?(@real_current_user || @current_user, @domain_root_account)

    if request.post? || params[:stop_acting_as_user] == "true"
      if @user == @real_current_user
        session.delete(:become_user_id)
        session.delete(:enrollment_uuid)
      else
        session[:become_user_id] = params[:user_id]
      end
      return_url = session[:masquerade_return_to]
      session.delete(:masquerade_return_to)
      @current_user.associate_with_shard(@user.shard, :shadow) if PageView.db?
      if %r{.*/users/#{@user.id}/masquerade}.match?(request.referer)
        return_to(return_url, dashboard_url)
      else
        return_to(return_url, request.referer || dashboard_url)
      end
    else
      css_bundle :act_as_modal

      @page_title = t("Act as %{user_name}", user_name: @user.short_name)
      js_env({
               act_as_user_data: {
                 user: {
                   name: @user.name,
                   pronouns: @user.pronouns,
                   short_name: @user.short_name,
                   id: @user.id,
                   avatar_image_url: @user.avatar_image_url,
                   sortable_name: @user.sortable_name,
                   email: @user.email,
                   pseudonyms: @user.pseudonyms_visible_to(@current_user).map do |pseudonym|
                     { login_id: pseudonym.unique_id,
                       sis_id: pseudonym.sis_user_id,
                       integration_id: pseudonym.integration_id }
                   end
                 }
               }
             })
      render html: '<div id="application"></div><div id="act_as_modal"></div>'.html_safe, layout: "layouts/bare"
    end
  end

  def user_dashboard
    check_incomplete_registration
    get_context

    # dont show crumbs on dashboard because it does not make sense to have a breadcrumb
    # trail back to home if you are already home
    clear_crumbs

    if %r{\A/dashboard\z}.match?(request.path)
      return redirect_to(dashboard_url, status: :moved_permanently)
    end

    disable_page_views if @current_pseudonym && @current_pseudonym.unique_id == "pingdom@instructure.com"

    # Reload user settings so we don't get a stale value for K5_USER when switching dashboards
    @current_user.reload
    k5_disabled = k5_disabled?
    k5_user = k5_user?(check_disabled: false)
    js_env({ K5_USER: k5_user && !k5_disabled }, overwrite: true)

    course_permissions = @current_user.create_courses_permissions(@domain_root_account)
    js_env({
             PREFERENCES: {
               dashboard_view: @current_user.dashboard_view(@domain_root_account),
               hide_dashcard_color_overlays: @current_user.preferences[:hide_dashcard_color_overlays],
               custom_colors: @current_user.custom_colors
             },
             ALLOW_ELEMENTARY_DASHBOARD: k5_disabled && k5_user,
             CREATE_COURSES_PERMISSIONS: {
               PERMISSION: course_permissions[:can_create],
               RESTRICT_TO_MCC_ACCOUNT: course_permissions[:restrict_to_mcc],
               VIEWABLE_ACCOUNT_IDS: course_permissions[:viewable_account_ids],
             }
           })

    if k5_user?
      # things needed only for k5 dashboard
      # hide the grades tab if the user does not have active enrollments or if all enrolled courses have the tab hidden
      active_courses = Course.where(id: @current_user.enrollments.active_by_date.select(:course_id), homeroom_course: false)

      js_env({
               HIDE_K5_DASHBOARD_GRADES_TAB: active_courses.empty? || active_courses.all? { |c| c.tab_hidden?(Course::TAB_GRADES) },
               INITIAL_NUM_K5_CARDS: Rails.cache.read(["last_known_k5_cards_count", @current_user.global_id].cache_key) || 5,
             })

      css_bundle :k5_common, :k5_dashboard, :dashboard_card
      css_bundle :k5_font unless use_classic_font? || @current_user.prefers_dyslexic_font? || mobile_device?
      js_bundle :k5_dashboard
    else
      # things needed only for classic dashboard
      css_bundle :dashboard
      js_bundle :dashboard
    end

    @pending_invitations = @current_user.cached_invitations(include_enrollment_uuid: session[:enrollment_uuid], preload_course: true)

  end

  def dashboard_stream_items
    cancel_cache_buster

    @user = @current_user
    @stream_items = @user.cached_recent_stream_items

    if stale?(etag: @stream_items)
      render partial: "shared/recent_activity", layout: false
    end
  end

  DASHBOARD_CARD_TABS = [
    Course::TAB_ASSIGNMENTS,
    Course::TAB_FILES
  ].freeze

  def dashboard_cards
    opts = {}
    opts[:limit] = 50
    dashboard_courses = map_courses_for_menu(@current_user.menu_courses(nil, opts), tabs: DASHBOARD_CARD_TABS)
    published, unpublished = dashboard_courses.partition { |course| course[:published] }
    Rails.cache.write(["last_known_dashboard_cards_published_count", @current_user.global_id].cache_key, published.count)
    Rails.cache.write(["last_known_dashboard_cards_unpublished_count", @current_user.global_id].cache_key, unpublished.count)
    Rails.cache.write(["last_known_k5_cards_count", @current_user.global_id].cache_key, dashboard_courses.count { |c| !c[:isHomeroom] })
    render json: dashboard_courses
  end

  def cached_upcoming_events(user)
    Rails.cache.fetch(["cached_user_upcoming_events", user].cache_key,
                      expires_in: 3.minutes) do
      user.upcoming_events context_codes: ([user.asset_string] + user.cached_context_codes)
    end
  end

  def cached_submissions(user, upcoming_events)
    Rails.cache.fetch(["cached_user_submissions3", user].cache_key,
                      expires_in: 3.minutes) do
      assignments = upcoming_events.select { |e| e.is_a?(Assignment) }
      Shard.partition_by_shard(assignments) do |shard_assignments|
        Submission.active
                  .select(%i[id assignment_id score grade workflow_state updated_at])
                  .where(assignment_id: shard_assignments, user_id: user)
      end
    end
  end

  def prepare_current_user_dashboard_items
    if @current_user
      @upcoming_events =
        cached_upcoming_events(@current_user)
      @current_user_submissions =
        cached_submissions(@current_user, @upcoming_events)
    else
      @upcoming_events = []
    end
  end

  def dashboard_sidebar
    GuardRail.activate(:secondary) do
      @user = @current_user
      if !@user&.has_student_enrollment? || @user.non_student_enrollment?
        prepare_current_user_dashboard_items
      end

      if (@show_recent_feedback = @user.student_enrollments.active.exists?)
        @recent_feedback = @user.recent_feedback || []
      end
    end

    render formats: :html, layout: false
  end

  def toggle_hide_dashcard_color_overlays
    @current_user.preferences[:hide_dashcard_color_overlays] =
      !@current_user.preferences[:hide_dashcard_color_overlays]
    @current_user.save!
    render json: {}
  end

  def dashboard_view
    if request.get?
      render json: {
        dashboard_view: @current_user.dashboard_view(@context)
      }
    elsif request.put?
      valid_options = %w[activity cards]

      unless valid_options.include?(params[:dashboard_view])
        return render(json: { message: "Invalid Dashboard View Option" }, status: :bad_request)
      end

      @current_user&.dashboard_view = params[:dashboard_view]
      @current_user&.save!
      render json: {}
    end
  end

  include Api::V1::StreamItem

  # @API List the activity stream
  # Returns the current user's global activity stream, paginated.
  #
  # @argument only_active_courses [Boolean]
  #   If true, will only return objects for courses the user is actively participating in
  #
  # There are many types of objects that can be returned in the activity
  # stream. All object types have the same basic set of shared attributes:
  #   !!!javascript
  #   {
  #     'created_at': '2011-07-13T09:12:00Z',
  #     'updated_at': '2011-07-25T08:52:41Z',
  #     'id': 1234,
  #     'title': 'Stream Item Subject',
  #     'message': 'This is the body text of the activity stream item. It is plain-text, and can be multiple paragraphs.',
  #     'type': 'DiscussionTopic|Message|Submission...',
  #     'read_state': false,
  #     'context_type': 'course', // course|group
  #     'course_id': 1,
  #     'group_id': null,
  #     'html_url': "http://..." // URL to the Canvas web UI for this stream item
  #   }
  #
  # In addition, each item type has its own set of attributes available.
  #
  # Message:
  #
  #   !!!javascript
  #   {
  #     'type': 'Message',
  #     'message_id': 1234,
  #     'notification_category': 'Assignment Graded'
  #   }
  #
  # Submission:
  #
  # Returns an {api:Submissions:Submission Submission} with its Course and Assignment data.
  def activity_stream
    if @current_user
      opts = { paginate_url: :api_v1_user_activity_stream_url }
      opts[:asset_type] = params[:asset_type] if params.key?(:asset_type)
      opts[:context] = Context.find_by_asset_string(params[:context_code]) if params[:context_code]
      opts[:submission_user_id] = params[:submission_user_id] if params.key?(:submission_user_id)
      opts[:only_active_courses] = value_to_boolean(params[:only_active_courses]) if params.key?(:only_active_courses)
      opts[:notification_categories] = params[:notification_categories] if params.key?(:notification_categories)
      api_render_stream(opts)
    else
      render_unauthorized_action
    end
  end

  # @API Activity stream summary
  # Returns a summary of the current user's global activity stream.
  # @argument only_active_courses [Boolean]
  #   If true, will only return objects for courses the user is actively participating in
  #
  # @example_response
  #   [
  #     {
  #       "type": "Assignment",
  #       "unread_count": 0,
  #       "count": 3
  #     }
  #   ]
  def activity_stream_summary
    if @current_user
      opts = {}
      opts[:only_active_courses] = value_to_boolean(params[:only_active_courses]) if params.key?(:only_active_courses)
      api_render_stream_summary(opts)
    else
      render_unauthorize_action
    end
  end

  def manageable_courses
    get_context
    return unless authorized_action(@context, @current_user, :manage)

    # include concluded enrollments as well as active ones if requested
    include_concluded = params[:include].try(:include?, "concluded")
    limit = 100
    @query = params[:course].try(:[], :name) || params[:term]
    @courses = []
    Shard.with_each_shard(@context.in_region_associated_shards) do
      scope = if @query.present?
                @context.manageable_courses_by_query(@query, include_concluded:)
              else
                @context.manageable_courses(include_concluded:).limit(limit)
              end
      @courses += scope.select("courses.*,#{Course.best_unicode_collation_key("name")} AS sort_key").order(:sort_key).preload(:enrollment_term).to_a
    end

    @courses = @courses.sort_by do |c|
      [
        c.enrollment_term.default_term? ? CanvasSort::First : CanvasSort::Last, # Default term first
        c.enrollment_term.start_at || CanvasSort::First, # Most recent start_at
        Canvas::ICU.collation_key(c.name) # Alphabetical
      ]
    end[0, limit]

    if params[:enforce_manage_grant_requirement]
      @courses.select! do |c|
        c.grants_any_right?(
          @current_user,
          *RoleOverride::GRANULAR_MANAGE_COURSE_CONTENT_PERMISSIONS
        )
      end
    else
      @courses.select! { |c| c.grants_all_rights?(@current_user, :read_as_admin, :read) }
    end

    current_course = Course.find_by(id: params[:current_course_id]) if params[:current_course_id].present?

    render json: @courses.map { |c|
      {
        label: c.nickname_for(@current_user),
        id: c.id,
        course_code: c.course_code,
        sis_id: c.sis_source_id,
        term: c.enrollment_term.name,
        enrollment_start: c.enrollment_term.start_at,
        account_name: c.enrollment_term.root_account.name,
        account_id: c.enrollment_term.root_account.id,
        start_at: datetime_string(c.start_at, :verbose, nil, shorten_midnight: true),
        end_at: datetime_string(c.conclude_at, :verbose, nil, shorten_midnight: true)
      }.merge(locale_dates_for(c, current_course))
    }
  end

  include Api::V1::Assignment

  # @API List Missing Submissions
  # A paginated list of past-due assignments for which the student does not have a submission.
  # The user sending the request must be the student or an admin.
  #
  # @argument user_id
  #   the student's ID
  #
  # @argument include[] [String, "course"]
  #   "course":: Optionally include the assignments' courses
  #
  # @argument filter[] [String, "submittable"|"current_grading_period"]
  #   "submittable":: Only return assignments that the current user can submit (i.e. filter out locked assignments)
  #   "current_grading_period":: Only return missing assignments that are in the current grading period
  #
  # @argument course_ids[] [String]
  #   Optionally restricts the list of past-due assignments to only those associated with the specified
  #   course IDs.
  #
  # @returns [Assignment]
  def missing_submissions
    GuardRail.activate(:secondary) do
      user = api_find(User, params[:user_id])
      return unless authorized_action(user, @current_user, :read)

      included_course_ids = api_find_all(Course, Array(params[:course_ids])).pluck(:id)

      filter = Array(params[:filter])
      only_submittable = filter.include?("submittable")
      only_current_grading_period = filter.include?("current_grading_period")

      course_ids = user.participating_student_course_ids
      # participating_student_course_ids returns ids relative to user, but included_course_ids are relative to the current shard
      course_ids.map! { |course_id| Shard.relative_id_for(course_id, user.shard, Shard.current) }
      course_ids = course_ids.select { |id| included_course_ids.include?(id) } unless included_course_ids.empty?

      submissions = Shard.partition_by_shard(course_ids) do |shard_course_ids|
        subs = Submission.active.preload(:assignment)
                         .missing
                         .where(user_id: user.id,
                                assignments: { context_id: shard_course_ids })
                         .where("late_policy_status IS NULL OR late_policy_status != ?", "none")
                         .merge(Assignment.published)
        subs = subs.merge(Assignment.not_locked) if only_submittable
        subs = subs.in_current_grading_period_for_courses(shard_course_ids) if only_current_grading_period
        subs.order(:cached_due_date, :id)
      end
      assignments = Api.paginate(submissions, self, api_v1_user_missing_submissions_url).map(&:assignment)

      includes = Array(params[:include])
      include_course = includes.include?("course")
      ActiveRecord::Associations.preload(assignments, :context) if include_course
      DatesOverridable.preload_override_data_for_objects(assignments)

      json = assignments.map do |as|
        assmt_json = assignment_json(as, user, session)
        assmt_json["course"] = course_json(as.context, user, session, [], nil) if include_course
        assmt_json
      end

      render json:
    end
  end

  # @API Hide a stream item
  # Hide the given stream item.
  #
  # @example_request
  #    curl https://<canvas>/api/v1/users/self/activity_stream/<stream_item_id> \
  #       -X DELETE \
  #       -H 'Authorization: Bearer <token>'
  #
  # @example_response
  #     {
  #       "hidden": true
  #     }
  def ignore_stream_item
    @current_user.shard.activate do # can't just pass in the user's shard to relative_id_for, since local ids will be incorrectly scoped to the current shard, not the user's
      if (item = @current_user.stream_item_instances.where(stream_item_id: Shard.relative_id_for(params[:id], Shard.current, Shard.current)).first)
        item.update_attribute(:hidden, true) # observer handles cache invalidation
      end
    end
    render json: { hidden: true }
  end

  # @API Hide all stream items
  # Hide all stream items for the user
  #
  # @example_request
  #    curl https://<canvas>/api/v1/users/self/activity_stream \
  #       -X DELETE \
  #       -H 'Authorization: Bearer <token>'
  #
  # @example_response
  #     {
  #       "hidden": true
  #     }
  def ignore_all_stream_items
    @current_user.shard.activate do # can't just pass in the user's shard to relative_id_for, since local ids will be incorrectly scoped to the current shard, not the user's
      @current_user.stream_item_instances.where(hidden: false).each do |item|
        item.update_attribute(:hidden, true) # observer handles cache invalidation
      end
    end
    render json: { hidden: true }
  end

  # @API Upload a file
  #
  # Upload a file to the user's personal files section.
  #
  # This API endpoint is the first step in uploading a file to a user's files.
  # See the {file:file.file_uploads.html File Upload Documentation} for details on
  # the file upload workflow.
  #
  # Note that typically users will only be able to upload files to their
  # own files section. Passing a user_id of +self+ is an easy shortcut
  # to specify the current user.
  def create_file
    @user = api_find(User, params[:user_id])
    @attachment = @user.attachments.build
    if authorized_action(@attachment, @current_user, :create)
      @context = @user
      api_attachment_preflight(@current_user, request, check_quota: true)
    end
  end

  def show
    GuardRail.activate(:secondary) do
      # we _don't_ want to get context if the user is the context
      # so that for missing user context we can 401, but for others we can 404
      get_context(user_scope: User) if params[:account_id] || params[:course_id] || params[:group_id]

      @context_account = @context.is_a?(Account) ? @context : @domain_root_account
      scope = (value_to_boolean(params[:include_deleted_users]) && @context.is_a?(Account)) ? @context.pseudonym_users : (@context&.all_users || User)
      @user = api_find_all(scope, [params[:id]]).first
      return render_unauthorized_action unless @user&.grants_right?(@current_user, session, :read_full_profile)

      @context ||= @user

      add_crumb(t("crumbs.profile", "%{user}'s profile", user: @user.short_name), (@user == @current_user) ? user_profile_path(@current_user) : user_path(@user))

      @group_memberships = @user.cached_current_group_memberships_by_date

      # restrict group memberships view for other users
      if @user != @current_user
        @group_memberships = @group_memberships.select { |m| m.grants_right?(@current_user, session, :read) }
      end

      # course_section and enrollment term will only be used if the enrollment dates haven't been cached yet;
      # maybe should just look at the first enrollment and check if it's cached to decide if we should include
      # them here
      @enrollments = @user.enrollments
                          .shard(@user)
                          .where("enrollments.workflow_state<>'deleted' AND courses.workflow_state<>'deleted'")
                          .eager_load(:course)
                          .preload(:course_section, :enrollment_state, course: { enrollment_term: :enrollment_dates_overrides }).to_a

      # restrict course enrollments view for other users
      if @user != @current_user
        @enrollments = @enrollments.select { |e| e.grants_right?(@current_user, session, :read) }
      end

      @enrollments = @enrollments.sort_by { |e| [e.state_sortable, e.rank_sortable, e.course.name] }
      # pre-populate the reverse association
      @enrollments.each { |e| e.user = @user }

      @show_page_views = !!(page_views_enabled? && @user.grants_right?(@current_user, session, :view_statistics))

      status = @user.deleted? ? 404 : 200
      respond_to do |format|
        format.html do
          @body_classes << "full-width"

          js_permissions = {
            can_manage_sis_pseudonyms: @context_account.root_account.grants_right?(@current_user, :manage_sis),
            can_manage_user_details: @user.grants_right?(@current_user, :manage_user_details),
            can_manage_dsr_requests: @context_account.grants_right?(@current_user, :manage_dsr_requests)
          }

          timezones = I18nTimeZone.all.map { |tz| { name: tz.name, name_with_hour_offset: tz.to_s } }
          default_timezone_name = @domain_root_account.try(:default_time_zone)&.name || "Mountain Time (US & Canada)"

          js_env({
                   CONTEXT_USER_DISPLAY_NAME: @user.short_name,
                   USER_ID: @user.id,
                   PERMISSIONS: js_permissions,
                   ROOT_ACCOUNT_ID: @context_account.root_account.id,
                   TIMEZONES: timezones,
                   DEFAULT_TIMEZONE_NAME: default_timezone_name,
                   PV5_ENABLED: PageViews::Configuration.configured?,
                 })
          render status:
        end
        format.json do
          includes = %w[locale avatar_url]
          includes << "deleted_pseudonyms" if value_to_boolean(params[:include_deleted_users])
          render json: user_json(@user,
                                 @current_user,
                                 session,
                                 includes,
                                 @current_user.pseudonym.account),
                 status:
        end
      end
    end
  end

  # @API Show user details
  #
  # Shows details for user.
  #
  # Also includes an attribute "permissions", a non-comprehensive list of permissions for the user.
  # Example:
  #   !!!javascript
  #   "permissions": {
  #    "can_update_name": true, // Whether the user can update their name.
  #    "can_update_avatar": false, // Whether the user can update their avatar.
  #    "limit_parent_app_web_access": false // Whether the user can interact with Canvas web from the Canvas Parent app.
  #   }
  #
  # @argument include[] [String, "uuid", "last_login"]
  #   Array of additional information to include on the user record.
  #   "locale", "avatar_url", "permissions", "email", and "effective_locale"
  #   will always be returned
  #
  # @example_request
  #   curl https://<canvas>/api/v1/users/self \
  #       -X GET \
  #       -H 'Authorization: Bearer <token>'
  #
  # @returns Schemas::Docs::User
  def api_show
    @user = api_find(User, params[:id])
    if @user.grants_right?(@current_user, session, :api_show_user)
      includes = api_show_includes
      # would've preferred to pass User.with_last_login as the collection to
      # api_find but the implementation of that scope appears to be incompatible
      # with what api_find does
      if includes.include?("last_login")
        pseudonyms =
          SisPseudonym.for(
            @user,
            @domain_root_account,
            type: :implicit,
            require_sis: false,
            include_all_pseudonyms: true,
            current_user: @current_user
          )
        @user.last_login = pseudonyms&.filter_map(&:current_login_at)&.max
      end

      render json: user_json(@user, @current_user, session, includes, @domain_root_account),
             status: @user.deleted? ? 404 : 200
    else
      raise ActiveRecord::RecordNotFound
    end
  end

  include Api::V1::User
  include Api::V1::Avatar
  include Api::V1::Account

  # @API Create a user
  # Create and return a new user and pseudonym for an account.
  #
  # @argument user[name] [String]
  #   The full name of the user. This name will be used by teacher for grading.
  #
  # @argument user[short_name] [String]
  #   User's name as it will be displayed in messages and comments.
  #
  # @argument user[sortable_name] [String]
  #   User's name as used to sort alphabetically in lists.
  #
  # @argument user[time_zone] [String]
  #   The time zone for the user. Allowed time zones are
  #   {http://www.iana.org/time-zones IANA time zones} or friendlier
  #   {http://api.rubyonrails.org/classes/ActiveSupport/TimeZone.html Ruby on Rails time zones}.
  #
  # @argument user[locale] [String]
  #   The user's preferred language, from the list of languages Canvas supports.
  #   This is in RFC-5646 format.
  #
  # @argument user[terms_of_use] [Boolean]
  #   Whether the user accepts the terms of use.
  #   If this is true, it will mark the user as having accepted the terms of use.
  #
  # @argument user[skip_registration] [Boolean]
  #   Automatically mark the user as registered.
  #
  #
  #   The users communication channel confirmation can be skipped by setting
  #   <tt>"communication_channel[skip_confirmation]"</tt> to true as well.
  #
  # @argument pseudonym[unique_id] [Required, String]
  #   User's login ID.
  #
  # @argument pseudonym[password] [String]
  #   User's password.
  #
  # @argument pseudonym[sis_user_id] [String]
  #   SIS ID for the user's account. To set this parameter, the caller must be
  #   able to manage SIS permissions.
  #
  # @argument pseudonym[integration_id] [String]
  #   Integration ID for the login. To set this parameter, the caller must be able to
  #   manage SIS permissions. The Integration ID is a secondary
  #   identifier useful for more complex SIS integrations.
  #
  # @argument pseudonym[authentication_provider_id] [String]
  #   The authentication provider this login is associated with. Logins
  #   associated with a specific provider can only be used with that provider.
  #   SAML can also match unassociated logins. Specify the integer ID of the
  #   provider, or the type of the provider (in which case, it will find the
  #   first matching provider).
  #
  # @argument communication_channel[type] [String]
  #   The communication channel type, e.g. 'email' or 'sms'.
  #
  # @argument communication_channel[address] [String]
  #   The communication channel address, e.g. the user's email address.
  #
  # @argument communication_channel[confirmation_url] [Boolean]
  #   Only valid for account admins. If true, returns the new user account
  #   confirmation URL in the response.
  #
  # @argument communication_channel[skip_confirmation] [Boolean]
  #   Only valid for site admins and account admins making requests; If true, the channel is
  #   automatically validated and no confirmation email or SMS is sent.
  #   Otherwise, the user must respond to a confirmation message to confirm the
  #   channel.
  #
  #
  # @argument force_validations [Boolean]
  #   If true, validations are performed on the newly created user (and their associated pseudonym)
  #   even if the request is made by a privileged user like an admin. When set to false,
  #   or not included in the request parameters, any newly created users are subject to
  #   validations unless the request is made by a user with a 'manage_user_logins' right.
  #   In which case, certain validations such as 'require_acceptance_of_terms' and
  #   'require_presence_of_name' are not enforced. Use this parameter to return helpful json
  #   errors while building users with an admin request.
  #
  # @argument enable_sis_reactivation [Boolean]
  #   When true, will first try to re-activate a deleted user with matching sis_user_id if possible.
  #   This is commonly done with +user[skip_registration]+ and +communication_channel[skip_confirmation]+
  #   so that the default communication_channel is also restored.
  #
  # @returns User
  def create
    create_user
  end

  BOOLEAN_PREFS = %i[
    collapse_global_nav
    collapse_course_nav
    hide_dashcard_color_overlays
    release_notes_badge_disabled
    comment_library_suggestions_enabled
    elementary_dashboard_disabled
    default_to_block_editor
  ].freeze

  # @API Update user settings.
  # Update an existing user's settings.
  #
  # @argument release_notes_badge_disabled [Boolean]
  #   If true, hide the badge for new release notes.
  #
  # @argument collapse_global_nav [Boolean]
  #   If true, the user's page loads with the global navigation collapsed
  #
  # @argument collapse_course_nav [Boolean]
  #   If true, the user's course pages will load with the course navigation
  #   collapsed.
  #
  # @argument hide_dashcard_color_overlays [Boolean]
  #   If true, images on course cards will be presented without being tinted
  #   to match the course color.
  #
  # @argument comment_library_suggestions_enabled [Boolean]
  #   If true, suggestions within the comment library will be shown.
  #
  # @argument elementary_dashboard_disabled [Boolean]
  #   If true, will display the user's preferred class Canvas dashboard
  #   view instead of the canvas for elementary view.
  #
  # @example_request
  #
  #   curl 'https://<canvas>/api/v1/users/<user_id>/settings \
  #     -X PUT \
  #     -F 'collapse_global_nav=true'
  #     -H 'Authorization: Bearer <token>'
  def settings
    user = api_find(User, params[:id])

    case
    when request.get?
      return unless authorized_action(user, @current_user, :read)

      results = BOOLEAN_PREFS.index_with { |pref| !!user.preferences[pref] }

      render json: results
    when request.put?
      return unless authorized_action(user, @current_user, [:manage, :manage_user_details])

      BOOLEAN_PREFS.each do |pref|
        user.preferences[pref] = value_to_boolean(params[pref]) unless params[pref].nil?
      end

      respond_to do |format|
        format.json do
          if user.save
            render json: BOOLEAN_PREFS.index_with { |pref| !!user.preferences[pref] }
          else
            render(json: user.errors, status: :bad_request)
          end
        end
      end
    end
  end

  def get_new_user_tutorial_statuses
    user = api_find(User, params[:id])
    unless user == @current_user
      return render(json: { message: "This endpoint only works against the current user" }, status: :unauthorized)
    end
    return unless authorized_action(user, @current_user, :manage)

    render_new_user_tutorial_statuses(user)
  end

  def set_new_user_tutorial_status
    user = api_find(User, params[:id])
    unless user == @current_user
      return render(json: { message: "This endpoint only works against the current user" }, status: :unauthorized)
    end

    valid_names = %w[home
                     modules
                     pages
                     assignments
                     quizzes
                     settings
                     files
                     people
                     grades
                     syllabus
                     import]

    # Check if the page_name is valid
    unless valid_names.include?(params[:page_name])
      return render(json: { message: "Invalid Page Name Provided" }, status: :bad_request)
    end

    statuses = user.new_user_tutorial_statuses
    statuses[params[:page_name]] = value_to_boolean(params[:collapsed])
    user.set_preference(:new_user_tutorial_statuses, statuses)

    respond_to do |format|
      format.json do
        if user.save
          render_new_user_tutorial_statuses(user)
        else
          render(json: user.errors, status: :bad_request)
        end
      end
    end
  end

  # @API Get custom colors
  # Returns all custom colors that have been saved for a user.
  #
  # @example_request
  #
  #   curl 'https://<canvas>/api/v1/users/<user_id>/colors/ \
  #     -X GET \
  #     -H 'Authorization: Bearer <token>'
  #
  # @example_response
  #   {
  #     "custom_colors": {
  #       "course_42": "#abc123",
  #       "course_88": "#123abc"
  #     }
  #   }
  #
  def get_custom_colors
    user = api_find(User, params[:id])
    return unless authorized_action(user, @current_user, :read)

    render(json: { custom_colors: user.custom_colors })
  end

  # @API Get custom color
  # Returns the custom colors that have been saved for a user for a given context.
  #
  # The asset_string parameter should be in the format 'context_id', for example
  # 'course_42'.
  #
  # @example_request
  #
  #   curl 'https://<canvas>/api/v1/users/<user_id>/colors/<asset_string> \
  #     -X GET \
  #     -H 'Authorization: Bearer <token>'
  #
  # @example_response
  #   {
  #     "hexcode": "#abc123"
  #   }
  def get_custom_color
    user = api_find(User, params[:id])

    return unless authorized_action(user, @current_user, :read)

    if user.custom_colors[params[:asset_string]].nil?
      raise(ActiveRecord::RecordNotFound, "Asset does not have an associated color.")
    end

    render(json: { hexcode: user.custom_colors[params[:asset_string]] })
  end

  # @API Update custom color
  # Updates a custom color for a user for a given context.  This allows
  # colors to be customized on a user basis.
  #
  # The asset string parameter should be in the format 'context_id', for example
  # 'course_42'
  #
  # @argument hexcode [String]
  #   The hexcode of the color to set for the context, if you choose to pass the
  #   hexcode as a query parameter rather than in the request body you should
  #   NOT include the '#' unless you escape it first.
  #
  # @example_request
  #
  #   curl 'https://<canvas>/api/v1/users/<user_id>/colors/<asset_string> \
  #     -X PUT \
  #     -F 'hexcode=fffeee'
  #     -H 'Authorization: Bearer <token>'
  #
  # @example_response
  #   {
  #     "hexcode": "#abc123"
  #   }
  def set_custom_color
    user = api_find(User, params[:id])

    return unless authorized_action(user, @current_user, [:manage, :manage_user_details])

    raise(ActiveRecord::RecordNotFound, "Asset does not exist") unless (context = Context.find_by_asset_string(params[:asset_string]))

    # Check if the hexcode is valid
    unless valid_hexcode?(params[:hexcode])
      return render(json: { message: "Invalid Hexcode Provided" }, status: :bad_request)
    end

    user.shard.activate do
      colors = user.custom_colors
      # translate asset string to be relative to user's shard
      unless params[:hexcode].nil?
        colors[context.asset_string] = normalize_hexcode(params[:hexcode])
      end

      respond_to do |format|
        format.json do
          if user.set_preference(:custom_colors, colors)
            enrollment_types_tags = user.participating_enrollments.pluck(:type).uniq.map { |type| "enrollment_type:#{type}" }
            InstStatsd::Statsd.distributed_increment("user.set_custom_color", tags: enrollment_types_tags)
            render(json: { hexcode: colors[context.asset_string] })
          else
            render(json: user.errors, status: :bad_request)
          end
        end
      end
    end
  end

  # @API Update text editor preference
  # Updates a user's default choice for text editor.  This allows
  # the Choose an Editor propmts to preload the user's preference.
  #
  #
  # @argument text_editor_preference  [String, "block_editor"|"rce"|""]
  #   The identifier for the editor.
  #
  # @example_request
  #
  #   curl 'https://<canvas>/api/v1/users/<user_id>/prefered_editor \
  #     -X PUT \
  #     -F 'text_editor_preference=rce'
  #     -H 'Authorization: Bearer <token>'
  #
  # @example_response
  #   {
  #     "text_editor_preference": "rce"
  #   }
  def set_text_editor_preference
    user = api_find(User, params[:id])

    return unless authorized_action(user, @current_user, [:manage, :manage_user_details])

    raise ActiveRecord::RecordInvalid if %w[rce block_editor].exclude?(params[:text_editor_preference]) && params[:text_editor_preference] != ""

    params[:text_editor_preference] = nil if params[:text_editor_preference] == ""

    if user.set_preference(:text_editor_preference, params[:text_editor_preference])
      render(json: { text_editor_preference: user.reload.get_preference(:text_editor_preference) })
    else
      render(json: user.errors, status: :bad_request)
    end
  end

  # @API Update files UI version preference
  # Updates a user's default choice for files UI version. This allows
  # the files UI to preload the user's preference.
  #
  # @argument files_ui_version [String, "v1"|"v2"]
  #   The identifier for the files UI version.
  #
  # @example_request
  #
  #   curl 'https://<canvas>/api/v1/users/<user_id>/files_ui_version_preference \
  #     -X PUT \
  #     -F 'files_ui_version=v2'
  #     -H 'Authorization: Bearer <token>'
  #
  # @example_response
  #   {
  #     "files_ui_version": "v2"
  #   }

  def set_files_ui_version_preference
    user = api_find(User, params[:id])

    return unless authorized_action(user, @current_user, [:manage, :manage_user_details])

    if %w[v1 v2].exclude?(params[:files_ui_version])
      return render(json: { message: "Invalid files_ui_version provided" }, status: :bad_request)
    end

    if user.set_preference(:files_ui_version, params[:files_ui_version])
      render(json: { files_ui_version: user.reload.get_preference(:files_ui_version) })
    else
      render(json: user.errors, status: :bad_request)
    end
  end

  # @API Get dashboard positions
  #
  # Returns all dashboard positions that have been saved for a user.
  #
  # @example_request
  #
  #   curl 'https://<canvas>/api/v1/users/<user_id>/dashboard_positions/ \
  #     -X GET \
  #     -H 'Authorization: Bearer <token>'
  #
  # @example_response
  #   {
  #     "dashboard_positions": {
  #       "course_42": 2,
  #       "course_88": 1
  #     }
  #   }
  #
  def get_dashboard_positions
    user = api_find(User, params[:id])
    return unless authorized_action(user, @current_user, :read)

    render(json: { dashboard_positions: user.dashboard_positions })
  end

  # @API Update dashboard positions
  #
  # Updates the dashboard positions for a user for a given context.  This allows
  # positions for the dashboard cards and elsewhere to be customized on a per
  # user basis.
  #
  # The asset string parameter should be in the format 'context_id', for example
  # 'course_42'
  #
  # @example_request
  #
  #   curl 'https://<canvas>/api/v1/users/<user_id>/dashboard_positions/ \
  #     -X PUT \
  #     -F 'dashboard_positions[course_42]=1' \
  #     -F 'dashboard_positions[course_53]=2' \
  #     -F 'dashboard_positions[course_10]=3' \
  #     -H 'Authorization: Bearer <token>'
  #
  # @example_response
  #   {
  #     "dashboard_positions": {
  #       "course_10": 3,
  #       "course_42": 1,
  #       "course_53": 2
  #     }
  #   }
  def set_dashboard_positions
    user = api_find(User, params[:id])

    return unless authorized_action(user, @current_user, [:manage, :manage_user_details])

    params[:dashboard_positions].each do |key, val|
      context = Context.find_by_asset_string(key)
      if context.nil?
        raise(ActiveRecord::RecordNotFound, "Asset #{key} does not exist")
      end
      return unless authorized_action(context, @current_user, :read)

      begin
        position = Integer(val)
        if position.abs > 1_000
          # validate that the value used is less than unreasonable, but without any real effort
          return render(json: { message: "Position #{position} is too high. Your dashboard cards can probably be sorted with numbers 1-5, you could even use a 0." }, status: :bad_request)
        end
      rescue ArgumentError
        render(json: { message: "Invalid position provided" }, status: :bad_request)
      end
      return if performed?
    end

    user.set_dashboard_positions(user.dashboard_positions.merge(params[:dashboard_positions].to_unsafe_h))

    respond_to do |format|
      format.json do
        if user.save
          render(json: { dashboard_positions: user.dashboard_positions })
        else
          render(json: user.errors, status: :bad_request)
        end
      end
    end
  end

  include Pronouns

  # @API Edit a user
  # Modify an existing user. To modify a user's login, see the documentation for logins.
  #
  # @argument user[name] [String]
  #   The full name of the user. This name will be used by teacher for grading.
  #
  # @argument user[short_name] [String]
  #   User's name as it will be displayed in messages and comments.
  #
  # @argument user[sortable_name] [String]
  #   User's name as used to sort alphabetically in lists.
  #
  # @argument user[time_zone] [String]
  #   The time zone for the user. Allowed time zones are
  #   {http://www.iana.org/time-zones IANA time zones} or friendlier
  #   {http://api.rubyonrails.org/classes/ActiveSupport/TimeZone.html Ruby on Rails time zones}.
  #
  # @argument user[email] [String]
  #   The default email address of the user.
  #
  # @argument user[locale] [String]
  #   The user's preferred language, from the list of languages Canvas supports.
  #   This is in RFC-5646 format.
  #
  # @argument user[avatar][token] [String]
  #   A unique representation of the avatar record to assign as the user's
  #   current avatar. This token can be obtained from the user avatars endpoint.
  #   This supersedes the +user[avatar][url]+ argument, and if both are included
  #   the url will be ignored. Note: this is an internal representation and is
  #   subject to change without notice. It should be consumed with this api
  #   endpoint and used in the user update endpoint, and should not be
  #   constructed by the client.
  #
  # @argument user[avatar][url] [String]
  #   To set the user's avatar to point to an external url, do not include a
  #   token and instead pass the url here. Warning: For maximum compatibility,
  #   please use 128 px square images.
  #
  # @argument user[avatar][state] [String, "none", "submitted", "approved", "locked", "reported", "re_reported"]
  #   To set the state of user's avatar. Only valid for account administrator.
  #
  # @argument user[title] [String]
  #   Sets a title on the user profile. (See {api:ProfileController#settings Get user profile}.)
  #   Profiles must be enabled on the root account.
  #
  # @argument user[bio] [String]
  #   Sets a bio on the user profile. (See {api:ProfileController#settings Get user profile}.)
  #   Profiles must be enabled on the root account.
  #
  # @argument user[pronunciation] [String]
  #   Sets name pronunciation on the user profile. (See {api:ProfileController#settings Get user profile}.)
  #   Profiles and name pronunciation must be enabled on the root account.
  #
  # @argument user[pronouns] [String]
  #   Sets pronouns on the user profile.
  #   Passing an empty string will empty the user's pronouns
  #   Only Available Pronouns set on the root account are allowed
  #   Adding and changing pronouns must be enabled on the root account.
  #
  # @argument user[event] [String, "suspend"|"unsuspend"]
  #   Suspends or unsuspends all logins for this user that the calling user
  #   has permission to
  #
  # @argument override_sis_stickiness [boolean]
  #   Default is true. If false, any fields containing “sticky” changes will not be updated.
  #
  # @example_request
  #
  #   curl 'https://<canvas>/api/v1/users/133' \
  #        -X PUT \
  #        -F 'user[name]=Sheldon Cooper' \
  #        -F 'user[short_name]=Shelly' \
  #        -F 'user[time_zone]=Pacific Time (US & Canada)' \
  #        -F 'user[avatar][token]=<opaque_token>' \
  #        -H "Authorization: Bearer <token>"
  #
  # @returns User
  def update
    params[:user] ||= {}
    user_params = params[:user]
    @user = if api_request?
              api_find(User, params[:id])
            else
              params[:id] ? api_find(User, params[:id]) : @current_user
            end

    update_email = @user.grants_right?(@current_user, :manage_user_details) && user_params[:email]
    managed_attributes = []
    managed_attributes.push(:name, :short_name, :sortable_name) if @user.grants_right?(@current_user, :rename)
    managed_attributes << :terms_of_use if @user == (@real_current_user || @current_user)
    managed_attributes << :email if update_email

    # we dropped birthdate from user but this will allow backwards compatability and prevent errors
    user_params.delete("birthdate")

    if @domain_root_account.enable_profiles?
      managed_attributes << :bio if @user.grants_right?(@current_user, :manage_user_details)
      managed_attributes << :title if @user.grants_right?(@current_user, :rename)
      managed_attributes << :pronunciation if @user.can_change_pronunciation?(@domain_root_account) && @user.grants_right?(@current_user, :manage_user_details)
    end

    can_admin_change_pronouns = @domain_root_account.can_add_pronouns? && @user.grants_right?(@current_user, :manage_user_details)
    if can_admin_change_pronouns || (@domain_root_account.can_change_pronouns? && @user.grants_right?(@current_user, :change_pronoun))
      managed_attributes << :pronouns
    end

    if @user.grants_right?(@current_user, :manage_user_details)
      managed_attributes.push(:event)
    end

    if @user.grants_right?(@current_user, :update_profile)
      managed_attributes.push(:time_zone, :locale)
    end

    if @user.grants_right?(@current_user, :update_avatar)
      avatar = user_params.delete(:avatar)

      # delete any avatar_image passed, because we only allow updating avatars
      # based on [:avatar][:token].
      user_params.delete(:avatar_image)

      managed_attributes << :avatar_image
      if (token = avatar.try(:[], :token))
        if (av_json = avatar_for_token(@user, token))
          user_params[:avatar_image] = { type: av_json["type"],
                                         url: av_json["url"] }
        end
      elsif (url = avatar.try(:[], :url))
        user_params[:avatar_image] = { url: }
      end

      if (state = avatar.try(:[], :state))
        user_params[:avatar_image] = { state: }
      end
    end

    if managed_attributes.empty? || !user_params.except(*managed_attributes).empty?
      return render_unauthorized_action
    end

    managed_attributes << { avatar_image: strong_anything } if managed_attributes.delete(:avatar_image)

    if params[:override_sis_stickiness] && !value_to_boolean(params[:override_sis_stickiness])
      managed_attributes -= [*@user.stuck_sis_fields]
    end

    user_params = user_params.permit(*managed_attributes)
    new_email = user_params.delete(:email)
    # admins can update avatar images even if they are locked
    admin_avatar_update = user_params[:avatar_image] &&
                          @user.grants_right?(@current_user, :update_avatar) &&
                          @user.grants_right?(@current_user, :manage_user_details)

    includes = %w[locale avatar_url email time_zone]
    includes << "avatar_state" if @user.grants_right?(@current_user, :manage_user_details)

    if (title = user_params.delete(:title))
      @user.profile.title = title
      includes << "title"
    end

    if (bio = user_params.delete(:bio))
      @user.profile.bio = bio
      includes << "bio"
    end

    if (pronunciation = user_params.delete(:pronunciation))
      @user.profile.pronunciation = pronunciation
      includes << "pronunciation"
    end

    if (pronouns = user_params.delete(:pronouns))
      updated_pronoun = match_pronoun(pronouns, @domain_root_account.pronouns)
      if updated_pronoun || pronouns&.empty?
        @user.pronouns = updated_pronoun
      end
      includes << "pronouns"
    end

    if admin_avatar_update
      old_avatar_state = @user.avatar_state
      @user.avatar_state = "submitted"
    end

    # For api requests we don't set session[:require_terms], but if the user needs terms
    # re-accepted and is trying to do it we should let them (used by the mobile app)
    if session[:require_terms] || (api_request? && user_params[:terms_of_use] && @domain_root_account.require_acceptance_of_terms?(@user))
      @user.require_acceptance_of_terms = true
    end

    @user.sortable_name_explicitly_set = user_params[:sortable_name].present?

    user_updated = false
    begin
      User.transaction do
        if (event = user_params.delete(:event)) && %w[suspend unsuspend].include?(event) &&
           @user != @current_user
          @user.pseudonyms.active.shard(@user).each do |pseudo|
            next unless pseudo.grants_right?(@current_user, :delete)
            next if pseudo.active? && event == "unsuspend"
            next if pseudo.suspended? && event == "suspend"

            pseudo.current_user = @current_user # performing user for audit logging
            if event == "suspend"
              pseudo.suspend!
            else
              pseudo.unsuspend!
            end
          end
        end
        @user.update!(user_params)

        if admin_avatar_update
          avatar_state = (old_avatar_state == :locked) ? old_avatar_state : "approved"
          @user.avatar_state = user_params[:avatar_image][:state] || avatar_state
        end
        @user.profile.save! if @user.profile.changed?
        @user.save! if admin_avatar_update || update_email
        # User.email= causes a reload to the user object. The saves need to
        # happen before the reload happens or we lose all the hard work from
        # above.
        @user.email = new_email if update_email
        user_updated = true
      end
    rescue ActiveRecord::RecordInvalid => e
      @user.errors.merge!(e.record.errors) unless e.record == @user
    end

    respond_to do |format|
      if user_updated
        session.delete(:require_terms)
        flash[:notice] = t("user_updated", "User was successfully updated.")
        unless params[:redirect_to_previous].blank?
          return redirect_back_or_to(user_url(@user))
        end

        format.html { redirect_to user_url(@user) }
        format.json { render json: user_json(@user, @current_user, session, includes, @domain_root_account) }
      else
        format.html { render :edit }
        format.json { render json: @user.errors, status: :bad_request }
      end
    end
  end

  # @API Terminate all user sessions
  #
  # Terminates all sessions for a user. This includes all browser-based
  # sessions and all access tokens, including manually generated ones.
  # The user can immediately re-authenticate to access Canvas again if
  # they have the current credentials. All integrations will need to
  # be re-authorized.
  def terminate_sessions
    user = api_find(User, params[:id])

    return unless authorized_action(user, @current_user, :terminate_sessions)

    now = Time.zone.now
    user.update!(last_logged_out: now)
    user.access_tokens.active.update_all(updated_at: now, permanent_expires_at: now)

    render json: { message: "All sessions terminated" }
  end

  def admin_merge
    @user = User.find(params[:user_id])

    return unless authorized_action(@user, @current_user, :merge)

    title = t("Merge Users")

    @page_title = title
    @show_left_side = true
    @context = @domain_root_account

    add_crumb(@domain_root_account.name, account_url(@domain_root_account))
    add_crumb(title)

    page_has_instui_topnav

    account_options_for_merge_users = @current_user.associated_accounts.shard(Shard.current).to_a
    account_options_for_merge_users.push(@domain_root_account) if @domain_root_account && !account_options_for_merge_users.include?(@domain_root_account)
    account_options_for_merge_users = account_options_for_merge_users.sort_by(&:name).uniq.select { |a| a.grants_any_right?(@current_user, session, :manage_user_logins, :read_roster) }

    js_env({ ADMIN_MERGE_ACCOUNT_OPTIONS: account_options_for_merge_users.map { |a| { id: a.id, name: a.name } } })

    render html: '<div id="admin_merge_mount_point"></div>'.html_safe, layout: true
  end

  def user_for_merge
    @user = User.find(params[:user_id])

    return unless authorized_action(@user, @current_user, :merge)

    includes = %w[email]
    enrollments_for_display = @user.enrollments.current.map { |e| t("%{course_name} (%{enrollment_type})", course_name: e.course.name, enrollment_type: e.readable_type) }
    pseudonyms_for_display = @user.pseudonyms.active.map { |p| t("%{unique_id} (%{account_name})", unique_id: p.unique_id, account_name: p.account.name) }
    communication_channels_for_display = @user.communication_channels.unretired.email.map(&:path).uniq

    render json: {
      **user_json(@user, @current_user, session, includes, @domain_root_account),
      enrollments: enrollments_for_display,
      pseudonyms: pseudonyms_for_display,
      communication_channels: communication_channels_for_display
    }
  end

  def admin_split
    @user = User.find(params[:user_id])
    return unless authorized_action(@user, @current_user, :merge)

    merge_data = UserMergeData.active.splitable.where(user_id: @user).shard(@user).preload(:from_user).to_a
    js_env({
             ADMIN_SPLIT_USER: user_display_json(@user),
             ADMIN_SPLIT_URL: api_v1_split_url(@user),
             ADMIN_SPLIT_USERS: merge_data.map { |md| user_display_json(md.from_user) }
           })
  end

  def mark_avatar_image
    if params[:remove]
      if authorized_action(@user, @current_user, :remove_avatar)
        @user.avatar_image = {}
        @user.save
        render json: @user
      end
    else
      unless session[:"reported_#{@user.id}"]
        @user.report_avatar_image!
      end
      session[:"reports_#{@user.id}"] = true
      render json: { reported: true }
    end
  end

  def report_avatar_image
    @user = User.find(params[:user_id])
    return unless authorized_action(@user, @current_user, :api_show_user)

    key = "reported_#{@user.id}"
    unless session[key]
      session[key] = true
      @user.report_avatar_image!
    end
    render json: { ok: true }
  end

  def update_avatar_image
    @user = User.find(params[:user_id])
    if authorized_action(@user, @current_user, :remove_avatar)
      @user.avatar_state = params[:avatar][:state]
      @user.save
      render json: @user.as_json(include_root: false)
    end
  end

  def teacher_activity
    @teacher = User.find(params[:user_id])

    if @teacher == @current_user || authorized_action(@teacher, @current_user, :read_reports)
      @courses = {}

      if params[:student_id]
        student = User.find(params[:student_id])
        enrollments = student.student_enrollments.active.preload(:course).shard(student).to_a
        enrollments.each do |enrollment|
          should_include = enrollment.course.user_has_been_instructor?(@teacher) &&
                           enrollment.course.grants_all_rights?(@current_user, :read_reports, :view_all_grades) &&
                           enrollment.course.apply_enrollment_visibility(enrollment.course.all_student_enrollments, @teacher).where(id: enrollment).first
          if should_include
            @courses[enrollment.course] = teacher_activity_report(@teacher, enrollment.course, [enrollment])
          end
        end

        if @courses.all? { |_c, e| e.blank? }
          flash[:error] = t("errors.no_teacher_courses", "There are no courses shared between this teacher and student")
          redirect_back_or_to root_url
        end

      else # implied params[:course_id]
        course = Course.find(params[:course_id])
        if !course.user_has_been_instructor?(@teacher)
          flash[:error] = t("errors.user_not_teacher", "That user is not a teacher in this course")
          redirect_back_or_to root_url
        elsif authorized_action(course, @current_user, :read_reports) && authorized_action(course, @current_user, :view_all_grades)
          enrollments = course.apply_enrollment_visibility(course.all_student_enrollments, @teacher)
          @courses[course] = teacher_activity_report(@teacher, course, enrollments)
        end
      end
    end
  end

  def avatar_image
    cancel_cache_buster
    user_id = User.user_id_from_avatar_key(params[:user_id])

    return redirect_to(User.default_avatar_fallback) unless service_enabled?(:avatars) && user_id.present?

    account_avatar_setting = @domain_root_account.settings[:avatars] || "enabled"
    user_id = Shard.global_id_for(user_id)
    user_shard = Shard.shard_for(user_id)
    url = user_shard.activate do
      Rails.cache.fetch(Cacher.avatar_cache_key(user_id, account_avatar_setting)) do
        user = User.where(id: user_id).first
        if user
          user.avatar_url(nil, account_avatar_setting)
        else
          User.default_avatar_fallback
        end
      end
    end

    redirect_to User.avatar_fallback_url(url, request)
  end

  # @API Merge user into another user
  #
  # Merge a user into another user.
  # To merge users, the caller must have permissions to manage both users. This
  # should be considered irreversible. This will delete the user and move all
  # the data into the destination user.
  #
  # User merge details and caveats:
  # The from_user is the user that was deleted in the user_merge process.
  # The destination_user is the user that remains, that is being split.
  #
  # Avatars:
  # When both users have avatars, only the destination_users avatar will remain.
  # When one user has an avatar, it will end up on the destination_user.
  #
  # Terms of Use:
  # If either user has accepted terms of use, it will be be left as accepted.
  #
  # Communication Channels:
  # All unique communication channels moved to the destination_user.
  # All notification preferences are moved to the destination_user.
  #
  # Enrollments:
  # All unique enrollments are moved to the destination_user.
  # Everything that is tied to the from_user at the course level relating to the
  # enrollment is also moved to the destination_user.
  #
  # Submissions:
  # All submissions are moved to the destination_user. If there are enrollments
  # for both users in the same course, we prefer submissions that have grades
  # then submissions that have work in them, and if there are no grades or no
  # work, they are not moved.
  #
  # Other notes:
  # Access Tokens are moved on merge.
  # Favorites are moved on merge.
  # When finding users by SIS ids in different accounts the
  # destination_account_id is required.
  #
  # The account can also be identified by passing the domain in destination_account_id.
  #
  # @example_request
  #     curl https://<canvas>/api/v1/users/<user_id>/merge_into/<destination_user_id> \
  #          -X PUT \
  #          -H 'Authorization: Bearer <token>'
  #
  # @example_request
  #     curl https://<canvas>/api/v1/users/<user_id>/merge_into/accounts/<destination_account_id>/users/<destination_user_id> \
  #          -X PUT \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns User
  def merge_into
    user = api_find(User, params[:id])
    if authorized_action(user, @current_user, :merge)

      if (account_id = params[:destination_account_id])
        destination_account = Account.find_by_domain(account_id)
        destination_account ||= Account.find(account_id)
      else
        destination_account ||= @domain_root_account
      end

      into_user = api_find(User, params[:destination_user_id], account: destination_account)

      if authorized_action(into_user, @current_user, :merge)
        UserMerge.from(user).into(into_user, merger: @current_user)
        render(json: user_json(into_user,
                               @current_user,
                               session,
                               %w[locale],
                               destination_account))
      end
    end
  end

  # @API Split merged users into separate users
  #
  # Merged users cannot be fully restored to their previous state, but this will
  # attempt to split as much as possible to the previous state.
  # To split a merged user, the caller must have permissions to manage all of
  # the users logins. If there are multiple users that have been merged into one
  # user it will split each merge into a separate user.
  # A split can only happen within 180 days of a user merge. A user merge deletes
  # the previous user and may be permanently deleted. In this scenario we create
  # a new user object and proceed to move as much as possible to the new user.
  # The user object will not have preserved the name or settings from the
  # previous user. Some items may have been deleted during a user_merge that
  # cannot be restored, and/or the data has become stale because of other
  # changes to the objects since the time of the user_merge.
  #
  # Split users details and caveats:
  #
  # The from_user is the user that was deleted in the user_merge process.
  # The destination_user is the user that remains, that is being split.
  #
  # Avatars:
  # When both users had avatars, both will be remain.
  # When from_user had an avatar and destination_user did not have an avatar,
  # the destination_user's avatar will be deleted if it still matches what was
  # there are the time of the merge.
  # If the destination_user's avatar was changed at anytime after the merge, it
  # will remain on the destination user.
  # If the from_user had an avatar it will be there after split.
  #
  # Terms of Use:
  # If from_user had not accepted terms of use, they will be prompted again
  # to accept terms of use after the split.
  # If the destination_user had not accepted terms of use, hey will be prompted
  # again to accept terms of use after the split.
  # If neither user had accepted the terms of use, but since the time of the
  # merge had accepted, both will be prompted to accept terms of use.
  # If both had accepted terms of use, this will remain.
  #
  # Communication Channels:
  # All communication channels are restored to what they were prior to the
  # merge. If a communication channel was added after the merge, it will remain
  # on the destination_user.
  # Notification preferences remain with the communication channels.
  #
  # Enrollments:
  # All enrollments from the time of the merge will be moved back to where they
  # were. Enrollments created since the time of the merge that were created by
  # SIS ID will go to the user that owns that sis_id used for the import.
  # Other new enrollments will remain on the destination_user.
  # Everything that is tied to the destination_user at the course level relating
  # to an enrollment is moved to the from_user. When both users are in the same
  # course prior to merge this can cause some unexpected items to move.
  #
  # Submissions:
  # Unlike other items tied to a course, submissions are explicitly recorded to
  # avoid problems with grades.
  # All submissions were moved are restored to the spot prior to merge.
  # All submission that were created in a course that was moved in enrollments
  # are moved over to the from_user.
  #
  # Other notes:
  # Access Tokens are moved back on split.
  # Favorites that existing at the time of merge are moved back on split.
  #
  # @example_request
  #     curl https://<canvas>/api/v1/users/<user_id>/split \
  #          -X POST \
  #          -H 'Authorization: Bearer <token>'
  #
  # @returns [User]
  def split
    user = api_find(User, params[:id])
    unless UserMergeData.active.splitable.where(user_id: user).shard(user).exists?
      return render json: { message: t("Nothing to split off of this user") }, status: :bad_request
    end

    if authorized_action(user, @current_user, :merge)
      users = SplitUsers.split_db_users(user)
      render json: users.sort_by(&:short_name).map { |u| user_json(u, @current_user, session) }
    end
  end

  # maybe I should document this
  # maybe not
  # basically does the same thing as UserList#users
  def invite_users
    # pass into "users" an array of hashes with "email"
    # e.g. [{"email": "email@example.com"}]
    # also can include an optional "name"

    # returns the original list in :invited_users (with ids) if successfully added, or in :errored_users if not
    get_context
    return unless authorized_action(@context, @current_user, %i[manage_students allow_course_admin_actions])

    root_account = context.root_account
    unless root_account.open_registration? || root_account.grants_right?(@current_user, session, :manage_user_logins)
      return render_unauthorized_action
    end

    invited_users = []
    errored_users = []
    Array(params[:users]).each do |user_hash|
      if user_hash[:email].blank?
        errored_users << user_hash.merge(error: "email required")
        next
      end

      email = user_hash[:email]
      user = User.new(name: user_hash[:name] || email)
      cc = user.communication_channels.build(path: email, path_type: "email")
      cc.user = user
      user.root_account_ids = [@context.root_account.id]
      user.workflow_state = "creation_pending"

      # check just in case
      user_scope =
        Pseudonym
        .active
        .where(account_id: @context.root_account)
        .joins(user: :communication_channels)
        .joins(:account)
        .where("communication_channels.path_type='email' AND LOWER(path) = ?", email.downcase)
      existing_rows =
        user_scope
        .where("communication_channels.workflow_state<>'retired'")
        .pluck("communication_channels.path", :user_id, "users.uuid", :account_id, "users.name", "accounts.name")

      if existing_rows.any?
        existing_users = existing_rows.map do |address, user_id, user_uuid, account_id, user_name, account_name|
          { address:, user_id:, user_token: User.token(user_id, user_uuid), user_name:, account_id:, account_name: }
        end
        unconfirmed_email = user_scope.where(communication_channels: { workflow_state: "unconfirmed" })
        errored_users <<
          if unconfirmed_email.exists?
            user_hash.merge(
              errors: [{ message: "The email address provided conflicts with an existing user's email that is awaiting verification. Please add the user by either SIS ID or Login ID." }],
              existing_users:
            )
          else
            user_hash.merge(
              errors: [{ message: "Matching user(s) already exist" }],
              existing_users:
            )
          end
      else
        # I didn't want a long running transaction for all the users so we get a single transaction
        # per user. This call to save creates causes the cc and user to changing triggering to
        # potential syncs, hence the transaction debouncing
        user_saved = User.transaction do
          user.save
        end
        if user_saved
          invited_users << user_hash.merge(id: user.id, user_token: user.token)
        else
          errored_users << user_hash.merge(Api::Errors::Reporter.to_json(user.errors))
        end
      end
    end
    render json: { invited_users:, errored_users: }
  end

  # @API Get a users most recently graded submissions
  # Returns a list of the user's most recently graded submissions.
  # @example_request
  #     curl https://<canvas>/api/v1/users/<user_id>/graded_submissions \
  #          -X POST \
  #          -H 'Authorization: Bearer <token>'
  #
  # @argument include[] [String, "assignment"]
  #   Associations to include with the group
  # @argument only_current_enrollments [boolean]
  #   Returns submissions for only currently active enrollments
  # @argument only_published_assignments [boolean]
  #   Returns submissions for only published assignments
  #
  # @returns [Submission]
  #
  def user_graded_submissions
    @user = api_find(User, params[:id])
    if authorized_action(@user, @current_user, :read_grades)
      collections = []
      only_current_enrollments = value_to_boolean(params[:only_current_enrollments])
      only_published_assignments = value_to_boolean(params[:only_published_assignments])

      # Plannable Bookmarker enables descending order
      bookmarker = SortableBookmarker.new(Submission, true, :graded_at, :id)
      Shard.with_each_shard(@user.associated_shards) do
        submissions = if only_current_enrollments
                        Submission.joins(assignment: { course: :student_enrollments }).merge(Enrollment.current.for_user(@user))
                      else
                        Submission.all
                      end
        if only_published_assignments
          submissions = submissions.joins(:assignment).merge(Assignment.published)
        end
        submissions = submissions.for_user(@user).graded
        collections << [Shard.current.id, BookmarkedCollection.wrap(bookmarker, submissions)]
      end

      scope = BookmarkedCollection.merge(*collections)
      submissions = Api.paginate(scope, self, api_v1_user_submissions_url)

      includes = params[:include] || []
      render(json: submissions.map { |s| submission_json(s, s.assignment, @current_user, session, nil, includes) })
    end
  end

  def clear_cache
    user = api_find(User, params[:id])
    if user && authorized_action(@domain_root_account, @current_user, :manage_site_settings)
      user.clear_caches
      user.update_account_associations
      render json: { status: "ok" }
    end
  end

  def destroy
    @user = api_find(User, params[:id])
    if @user && authorized_action(@domain_root_account, @current_user, :manage_site_settings)
      if @user.destroy
        render json: { deleted: true, status: "ok" }
      else
        render json: { deleted: false, status: :bad_request }
      end
    end
  end

  def show_k5_dashboard
    # reload @current_user to make sure we get a current value for their :elementary_dashboard_disabled preference
    @current_user.reload
    render json: { show_k5_dashboard: k5_user?, use_classic_font: use_classic_font? }
  end

  protected

  def teacher_activity_report(teacher, course, student_enrollments)
    ids = student_enrollments.map(&:user_id)
    data = {}
    student_enrollments.each { |e| data[e.user.id] = { enrollment: e, ungraded: [] } }

    # find last interactions
    last_comment_dates = SubmissionCommentInteraction.in_course_between(course, teacher.id, ids)
    last_comment_dates.each do |(user_id, _author_id), date|
      next unless (student = data[user_id])

      student[:last_interaction] = [student[:last_interaction], date].compact.max
    end

    # find all ungraded submissions in one query
    ungraded_submissions = course.submissions
                                 .where.not(assignments: { workflow_state: "deleted" })
                                 .eager_load(:assignment)
                                 .where("user_id IN (?) AND #{Submission.needs_grading_conditions}", ids)
                                 .except(:order)
                                 .order(:submitted_at).to_a

    ungraded_submissions.each do |submission|
      next unless (student = data[submission.user_id])

      student[:ungraded] << submission
    end

    Canvas::ICU.collate_by(data.values) { |e| e[:enrollment].user.sortable_name }
  end

  def require_login_management
    get_context
    return head :forbidden unless @context.is_a?(Account)

    @context = @context.root_account
    authorized_action(@context, @current_user, :manage_user_logins)
  end

  private

  def generate_grading_period_id(period_id)
    # nil and '' will get converted to 0 in the .to_i call
    id = period_id.to_i
    (id == 0) ? nil : id
  end

  def render_new_user_tutorial_statuses(user)
    render(json: { new_user_tutorial_statuses: { collapsed: user.new_user_tutorial_statuses } })
  end

  def grades_for_presenter(presenter, grading_periods)
    grades = {
      student_enrollments: {}
    }
    presenter.student_enrollments.each do |course, enrollment|
      grading_period_id = generate_grading_period_id(
        grading_periods.dig(course.id, :selected_period_id)
      )
      opts = { grading_period_id: } if grading_period_id
      grades[:student_enrollments][course.id] = if course.grants_any_right?(@user, :manage_grades, :view_all_grades)
                                                  enrollment.computed_current_score(opts)
                                                else
                                                  enrollment.effective_current_score(opts)
                                                end
    end
    grades
  end

  def collected_grading_periods_for_presenter(presenter, course_id, grading_period_id)
    student_courses = presenter.student_enrollments.map(&:first)
    teacher_courses = presenter.teacher_enrollments.map(&:course)
    courses = student_courses | teacher_courses
    grading_periods = {}

    courses.each do |course|
      next unless course.grading_periods?

      course_periods = GradingPeriod.for(course)
      grading_period_specified = grading_period_id &&
                                 course_id && course_id.to_i == course.id

      selected_period_id = if grading_period_specified
                             grading_period_id.to_i
                           else
                             current_period = course_periods.find(&:current?)
                             current_period ? current_period.id : 0
                           end

      grading_periods[course.id] = {
        periods: course_periods,
        selected_period_id:
      }
    end
    grading_periods
  end

  def api_show_includes
    allowed_includes = ["uuid", "last_login"]
    allowed_includes << "avatar_state" if @user.grants_right?(@current_user, :manage_user_details)
    allowed_includes << "confirmation_url" if @domain_root_account.grants_right?(@current_user, :manage_user_logins)
    includes = %w[first_name last_name locale avatar_url permissions email effective_locale]
    includes += Array.wrap(params[:include]) & allowed_includes
    includes
  end

  def create_user
    run_login_hooks
    # Look for an incomplete registration with this pseudonym

    sis_user_id = nil
    integration_id = nil
    params[:pseudonym] ||= {}
    params[:pseudonym][:unique_id].strip! if params[:pseudonym][:unique_id].is_a?(String)

    if @context.grants_right?(@current_user, session, :manage_sis)
      sis_user_id = params[:pseudonym].delete(:sis_user_id)
      integration_id = params[:pseudonym].delete(:integration_id)
    end

    @pseudonym = nil
    @user = nil
    if sis_user_id && value_to_boolean(params[:enable_sis_reactivation])
      perform_sis_reactivation(sis_user_id)
    end

    if @pseudonym.nil?
      @pseudonym = @context.pseudonyms.active_only.by_unique_id(params[:pseudonym][:unique_id]).first
      # Setting it to nil will cause us to try and create a new one, and give user the login already exists error
      @pseudonym = nil if @pseudonym && !["creation_pending", "pending_approval"].include?(@pseudonym.user.workflow_state)
    end

    @user ||= @pseudonym&.user
    @user ||= @context.shard.activate { User.new }

    force_validations = value_to_boolean(params[:force_validations])
    manage_user_logins = @context.grants_right?(@current_user, session, :manage_user_logins)
    allow_non_email_pseudonyms = !force_validations && manage_user_logins

    includes = %w[locale uuid]
    cc_params = params[:communication_channel]

    if cc_params
      cc_type = (cc_params[:type] || CommunicationChannel::TYPE_EMAIL).downcase
      cc_addr = cc_params[:address] || params[:pseudonym][:unique_id]

      cc_addr = nil if cc_type == CommunicationChannel::TYPE_EMAIL && !EmailAddressValidator.valid?(cc_addr)

      can_manage_students = [Account.site_admin, @context].any? do |role|
        role.grants_right?(@current_user, :manage_students)
      end

      if can_manage_students
        skip_confirmation = value_to_boolean(cc_params[:skip_confirmation])
      end

      if can_manage_students && cc_type == CommunicationChannel::TYPE_EMAIL && value_to_boolean(cc_params[:confirmation_url])
        includes << "confirmation_url"
      end

      if CommunicationChannel.trusted_confirmation_redirect?(@domain_root_account, cc_params[:confirmation_redirect])
        cc_confirmation_redirect = cc_params[:confirmation_redirect]
      end
    else
      cc_type = CommunicationChannel::TYPE_EMAIL
      cc_addr = params[:pseudonym].delete(:path) || params[:pseudonym][:unique_id]
      cc_addr = nil unless EmailAddressValidator.valid?(cc_addr)
    end

    if params[:user]
      user_params = params[:user]
                    .permit(:name,
                            :short_name,
                            :sortable_name,
                            :time_zone,
                            :avatar_image,
                            :subscribe_to_emails,
                            :locale,
                            :bio,
                            :terms_of_use)

      @user.attributes = user_params
      accepted_terms = params[:user].delete(:terms_of_use)
      @user.accept_terms if value_to_boolean(accepted_terms)
      includes << "terms_of_use" unless accepted_terms.nil?
    end
    @user.name ||= params[:pseudonym][:unique_id]
    skip_registration = manage_user_logins && value_to_boolean(params[:user].try(:[], :skip_registration))
    unless @user.registered?
      @user.workflow_state = skip_registration ? "registered" : "pre_registered"
      @user.root_account_ids = [@domain_root_account.id]
    end
    if force_validations || !manage_user_logins
      @user.require_acceptance_of_terms = @domain_root_account.terms_required?
      @user.require_presence_of_name = true
      @user.validation_root_account = @domain_root_account
    end

    @pseudonym ||= @user.pseudonyms.build(account: @context)
    @pseudonym.account.email_pseudonyms = !allow_non_email_pseudonyms
    # pre-populate the reverse association
    @pseudonym.user = @user

    pseudonym_params = if params[:pseudonym]
                         params[:pseudonym].permit(:password, :password_confirmation, :unique_id)
                       else
                         {}
                       end
    # don't require password_confirmation on api calls
    pseudonym_params[:password_confirmation] = pseudonym_params[:password] if api_request?
    password_provided = @pseudonym.new_record? && pseudonym_params.key?(:password)
    if password_provided && @user.workflow_state == "pre_registered"
      @user.workflow_state = "registered"
    end
    if params[:pseudonym][:authentication_provider_id]
      @pseudonym.authentication_provider = @context
                                           .authentication_providers.active
                                           .find(params[:pseudonym][:authentication_provider_id])
    end
    @pseudonym.attributes = pseudonym_params
    @pseudonym.sis_user_id = sis_user_id
    @pseudonym.integration_id = integration_id

    @pseudonym.account = @context
    @pseudonym.workflow_state = "active"
    if cc_addr.present?
      @cc =
        @user.communication_channels.where(path_type: cc_type).by_path(cc_addr).first ||
        @user.communication_channels.build(path_type: cc_type, path: cc_addr)
      @cc.user = @user
      @cc.workflow_state = skip_confirmation ? "active" : "unconfirmed" unless @cc.workflow_state == "confirmed"
      @cc.confirmation_redirect = cc_confirmation_redirect
    end

    save_user = @user.valid? && @pseudonym.valid?

    User.transaction do
      if save_user
        @pseudonym.send(:skip_session_maintenance=, true)
        @user.save!
        # Explicitly save communication channel if it exists (especially when reactivating a retired CC)
        # @user.save! only auto-saves new associated records, not existing ones that were found and modified
        @cc.save! if @cc&.changed?

      end
    end

    if save_user
      data = if api_request?
               user_json(@user, @current_user, session, includes)
             else
               { user: @user, pseudonym: @pseudonym, channel: @cc, message_sent: false }
             end

      render(json: data)
    else
      errors = {
        errors: {
          user: ::Api::Errors::Reporter.to_json(@user.errors)[:errors],
          pseudonym: @pseudonym ? ::Api::Errors::Reporter.to_json(@pseudonym.errors)[:errors] : {}
        }
      }
      render json: errors, status: :bad_request
    end
  end

  def perform_sis_reactivation(sis_user_id)
    @pseudonym = @context.pseudonyms.where(sis_user_id:, workflow_state: "deleted").first
    if @pseudonym
      @pseudonym.workflow_state = "active"
      @pseudonym.save!
      @user = @pseudonym.user
      @user.workflow_state = "registered"
      @user.update_account_associations
      if params[:user]&.dig(:skip_registration) && params[:communication_channel]&.dig(:skip_confirmation)
        cc = CommunicationChannel.where(user_id: @user.id, path_type: :email).order(updated_at: :desc).first
        if cc
          cc.pseudonym = @pseudonym
          cc.workflow_state = "active"
          cc.save!
        end
      end
    end
  end

  def locale_dates_for(course, current_course)
    return { start_at_locale: nil, end_at_locale: nil } unless current_course&.locale.present?

    I18n.with_locale(current_course.locale) do
      {
        start_at_locale: datetime_string(course.start_at, :verbose, nil, shorten_midnight: true),
        end_at_locale: datetime_string(course.conclude_at, :verbose, nil, shorten_midnight: true)
      }
    end
  end
end
