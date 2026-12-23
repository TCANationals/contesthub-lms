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

# @API Assignments
class AssignmentsController < ApplicationController
  include Api::V1::Section
  include Api::V1::Assignment
  include Api::V1::AssignmentOverride
  include Api::V1::AssignmentGroup
  include Api::V1::GroupCategory
  include Api::V1::ContextModule
  include Api::V1::Rubric
  include Api::V1::RubricAssociation

  include SyllabusHelper

  before_action :require_context


  skip_before_action :require_user, only: %i[index show syllabus]

  include K5Mode

  add_crumb(
    proc { t "#crumbs.assignments", "Assignments" },
    except: %i[destroy syllabus index new edit]
  ) { |c| c.send :course_assignments_path, c.instance_variable_get(:@context) }
  before_action { |c| c.active_tab = "assignments" }
  before_action :normalize_title_param, only: [:new, :edit]

  def index
    GuardRail.activate(:secondary) do
      return redirect_to(dashboard_url) if @context == @current_user

      if authorized_action(@context, @current_user, :read)
        return unless tab_enabled?(@context.class::TAB_ASSIGNMENTS)

        log_asset_access(["assignments", @context], "assignments", "other")

        add_crumb(t("#crumbs.assignments", "Assignments"), named_context_url(@context, :context_assignments_url))

        # It'd be nice to do this as an after_create, but it's not that simple
        # because of course import/copy.
        @context.require_assignment_group

        set_js_assignment_data
        set_tutorial_js_env
        set_section_list_js_env
        grading_standard = @context.grading_standard_or_default
        assign_to_tags = @context.account.allow_assign_to_differentiation_tags?
        hash = {
          ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS: assign_to_tags,
          CAN_MANAGE_DIFFERENTIATION_TAGS: @context.grants_any_right?(@current_user, *RoleOverride::GRANULAR_MANAGE_TAGS_PERMISSIONS),
          WEIGHT_FINAL_GRADES: @context.apply_group_weights?,
          SHOW_SPEED_GRADER_LINK: @current_user.present? && context.allows_speed_grader? && context.grants_any_right?(@current_user, :manage_grades, :view_all_grades),
          FLAGS: {
            show_additional_speed_grader_link: Account.site_admin.feature_enabled?(:additional_speedgrader_links),
          },
          grading_scheme: grading_standard.data,
          points_based: grading_standard.points_based?,
          scaling_factor: grading_standard.scaling_factor
        }

        append_default_due_time_js_env(@context, hash)

        js_env(hash)

        respond_to do |format|
          format.html do
            @padless = true
            render :new_index
          end
        end
      end
    end
  end

  def render_a2_student_view?
    @current_user.present? && @assignment.a2_enabled? && !can_do(@context, @current_user, :read_as_admin) &&
      (!params.key?(:assignments_2) || value_to_boolean(params[:assignments_2]))
  end

  def render_a2_student_view(student:)
    submission = @assignment.submissions.find_by(user: student)
    grading_standard = @context.grading_standard_or_default
    js_env({
             a2_student_view: render_a2_student_view?,
             restrict_quantitative_data: @assignment.restrict_quantitative_data?(@current_user),
             grading_scheme: grading_standard.data,
             points_based: grading_standard.points_based?,
             scaling_factor: grading_standard.scaling_factor,
             enhanced_rubrics_enabled: @context.feature_enabled?(:enhanced_rubrics),
           })

    graphql_submission_id = nil
    if submission
      graphql_submission_id = CanvasSchema.id_from_object(
        submission,
        CanvasSchema.resolve_type(nil, submission, nil)[0],
        nil
      )
    end

    assignment_prereqs = if @locked && @locked[:unlock_at]
                           @locked
                         elsif @locked && !@locked[:can_view]
                           context_module_sequence_items_by_asset_id(@assignment.id, "Assignment")
                         else
                           {}
                         end

    js_env({
             belongs_to_unpublished_module: @locked && !@locked[:can_view] && @locked.dig(:context_module, "workflow_state") == "unpublished"
           })

    mark_done_presenter = MarkDonePresenter.new(self, @context, params["module_item_id"], student, @assignment)
    if mark_done_presenter.has_requirement?
      js_env({
               CONTEXT_MODULE_ITEM: {
                 done: mark_done_presenter.checked?,
                 id: mark_done_presenter.item.id,
                 module_id: mark_done_presenter.module.id
               }
             })
    end

    js_env({
             ASSIGNMENT_ID: params[:id],
             CONFETTI_ENABLED: @domain_root_account&.feature_enabled?(:confetti_for_assignments),
             EMOJIS_ENABLED: @context.feature_enabled?(:submission_comment_emojis),
             EMOJI_DENY_LIST: @context.root_account.settings[:emoji_deny_list],
             COURSE_ID: @context.id,
             PREREQS: assignment_prereqs,
             SUBMISSION_ID: graphql_submission_id,
           })
    css_bundle :assignments_2_student
    js_bundle :assignments_show_student
    render html: "", layout: true
  end

  def show
    unless request.format.html?
      return render body: "endpoint does not support #{request.format.symbol}", status: :bad_request
    end

    GuardRail.activate(:secondary) do
      @assignment ||= @context.assignments.find(params[:id])

      js_env({ ASSIGNMENT_POINTS_POSSIBLE: nil })

      if @assignment.deleted?
        flash[:notice] = t "notices.assignment_delete", "This assignment has been deleted"
        redirect_to named_context_url(@context, :context_assignments_url)
        return
      end

      if authorized_action(@assignment, @current_user, :read)
        if @current_user && @assignment && !@assignment.visible_to_user?(@current_user)
          flash[:error] = t "notices.assignment_not_available", "The assignment you requested is not available to your course section."
          redirect_to named_context_url(@context, :context_assignments_url)
          return
        end

        flash.now[:notice] = t("assignment_submit_success", "Assignment successfully submitted.") if params[:submitted]

        # override media comment context: in the show action, these will be submissions
        js_env({ media_comment_asset_string: @current_user.asset_string }) if @current_user

        @assignment = AssignmentOverrideApplicator.assignment_overridden_for(@assignment, @current_user)
        @assignment.ensure_assignment_group

        @locked = @assignment.locked_for?(@current_user, check_policies: true, deep_check_if_needed: true)
        unless @assignment.new_record? || (@locked && !@locked[:can_view])
          GuardRail.activate(:primary) do
            @assignment.context_module_action(@current_user, :read)
          end
        end

        can_read_submissions = @assignment.grants_right?(@current_user, session, :read_own_submission) && @context.grants_right?(@current_user, session, :read_grades)
        if can_read_submissions
          @current_user_submission = @assignment.submissions.where(user_id: @current_user).first if @current_user
          @current_user_submission = nil if @current_user_submission &&
                                            !@current_user_submission.graded? &&
                                            !@current_user_submission.submission_type
          if @current_user_submission
            GuardRail.activate(:primary) do
              @current_user_submission.delay.context_module_action
            end
          end
        end

        log_asset_access(@assignment, "assignments", @assignment.assignment_group)

        add_crumb(@assignment.title, polymorphic_url([@context, @assignment]))

        if render_a2_student_view? && params[:display] != "borderless"
          js_env({
                   enrollment_state: @context_enrollment&.state_based_on_date,
                   can_submit_assignment_from_section: @assignment.enrollment_active_for_assignment?(@current_user),
                   stickers_enabled: @context.feature_enabled?(:submission_stickers)
                 })
          rce_js_env

          render_a2_student_view(student: @current_user)
          return
        end

        assign_to_tags = @context.account.allow_assign_to_differentiation_tags?
        env = js_env({
                       COURSE_ID: @context.id,
                       MODULE_ITEM_ID: params[:module_item_id],
                       HAS_GRADING_PERIODS: @context.grading_periods?,
                       VALID_DATE_RANGE: CourseDateRange.new(@context),
                       ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS: assign_to_tags,
                       CAN_MANAGE_DIFFERENTIATION_TAGS: @context.grants_any_right?(@current_user, session, *RoleOverride::GRANULAR_MANAGE_TAGS_PERMISSIONS),
                       CAN_EDIT_ASSIGNMENTS: @context.grants_right?(@current_user, session, :manage_assignments_edit)
                     })
        set_section_list_js_env
        submission = @assignment.submissions.find_by(user: @current_user)
        if submission
          js_env({ SUBMISSION_ID: submission.id })
        end

        @first_annotation_submission = !submission&.has_submission? && @assignment.annotated_document?
        js_env({ FIRST_ANNOTATION_SUBMISSION: @first_annotation_submission })
        env[:SETTINGS][:filter_speed_grader_by_student_group] = filter_speed_grader_by_student_group?

        if env[:SETTINGS][:filter_speed_grader_by_student_group]
          can_view_tags = @context.grants_any_right?(
            @current_user,
            session,
            *RoleOverride::GRANULAR_MANAGE_TAGS_PERMISSIONS
          )

          eligible_categories = can_view_tags ? @context.active_combined_group_and_differentiation_tag_categories : @context.group_categories.active
          eligible_categories = eligible_categories.where(id: @assignment.group_category) if @assignment.group_category.present?
          env[:group_categories] = group_categories_json(eligible_categories, @current_user, session, { include: ["groups"] })

          selected_group_id = @current_user&.get_preference(:gradebook_settings, @context.global_id)&.dig("filter_rows_by", "student_group_id")
          # If this is a group assignment and we had previously filtered by a
          # group that isn't part of this assignment's group set, behave as if
          # no group is selected.
          if selected_group_id.present? && Group.active.where(group_category_id: eligible_categories.pluck(:id), id: selected_group_id).exists?
            env[:selected_student_group_id] = selected_group_id
          end
        end

        @assignment_presenter = AssignmentPresenter.new(@assignment)
        if @assignment_presenter.can_view_speed_grader_link?(@current_user) && !@assignment.unpublished?
          env[:speed_grader_url] = context_url(@context, :speed_grader_context_gradebook_url, assignment_id: @assignment.id)
        end

        if @assignment.quiz?
          return redirect_to named_context_url(@context, :context_quiz_url, @assignment.quiz.id)

        end

        @page_title = if @assignment.new_record?
                        t(:new_assignment, "New Assignment")
                      else
                        @assignment.title
                      end

        rce_js_env
        assignment_prereqs = {}
        if @locked && !@locked[:can_view]
          assignment_prereqs = context_module_sequence_items_by_asset_id(@assignment.id, "Assignment")
        end
        js_env({
                 ASSIGNMENT_ID: @assignment.id,
                 PREREQS: assignment_prereqs
               })

        if @context.feature_enabled?(:assignments_2_teacher) &&
           (!params.key?(:assignments_2) || value_to_boolean(params[:assignments_2])) &&
           can_do(@context, @current_user, :read_as_admin)
          css_bundle :assignments_2_teacher
          js_bundle :assignments_show_teacher_deprecated
          render html: "", layout: true
          return
        end

        if @context.feature_enabled?(:assignment_enhancements_teacher_view) &&
           can_do(@context, @current_user, :read_as_admin)
          css_bundle :assignment_enhancements_teacher_view
          js_bundle :assignments_show_teacher
          render html: "", layout: true
          return
        end

        # everything else here is only for the old assignment page and can be
        # deleted once the :assignments_2 feature flag is deleted
        @locked.delete(:lock_at) if @locked.is_a?(Hash) && @locked.key?(:unlock_at) # removed to allow proper translation on show page

        context_rights = @context.rights_status(@current_user, session, :read_as_admin, :manage_assignments_edit)
        permissions = {
          context: context_rights,
          assignment: @assignment.rights_status(@current_user, session, :update, :submit),
          can_manage_groups: can_do(@context.groups.temp_record, @current_user, :create),
          manage_rubrics: @assignment.can_manage_rubrics?(@current_user, session)
        }

        hash = {
          PERMISSIONS: permissions,
          CONFETTI_ENABLED: @domain_root_account&.feature_enabled?(:confetti_for_assignments),
          EMOJIS_ENABLED: @context.feature_enabled?(:submission_comment_emojis),
          EMOJI_DENY_LIST: @context.root_account.settings[:emoji_deny_list],
          USER_ASSET_STRING: @current_user&.asset_string,
        }

        append_default_due_time_js_env(@context, hash)
        js_env(hash)
        enhanced_rubrics_assignments_js_env(@assignment) if Rubric.enhanced_rubrics_assignments_enabled?(@context)


        @can_view_grades = @context.grants_right?(@current_user, session, :view_all_grades)
        @downloadable_submissions = downloadable_submissions?(@current_user, @context, @assignment)
        @can_grade = @assignment.grants_right?(@current_user, session, :grade)
        if @can_view_grades || @can_grade
          visible_student_ids = @context.apply_enrollment_visibility(@context.all_student_enrollments, @current_user).pluck(:user_id)
          @current_student_submissions = @assignment.submissions.where.not(submissions: { submission_type: nil }).where(user_id: visible_student_ids).to_a
        end

        @can_direct_share = @context.grants_right?(@current_user, session, :direct_share)
        @can_link_to_speed_grader = Account.site_admin.feature_enabled?(:additional_speedgrader_links) && @assignment.can_view_speed_grader?(@current_user)

        @mark_done = MarkDonePresenter.new(self, @context, params["module_item_id"], @current_user, @assignment)

        @show_locked_page = @locked && !@locked[:can_view]
        if @show_locked_page
          js_bundle :module_sequence_footer
        else
          css_bundle :assignments
          js_bundle :assignment_show
        end

        render locals: {
                 show_confetti: params[:confetti] == "true" && @domain_root_account&.feature_enabled?(:confetti_for_assignments)
               },
               stream: can_stream_template?
      end
    end
  end

  def downloadable_submissions?(current_user, context, assignment)
    types = %w[online_upload online_url online_text_entry]
    return false unless assignment.submission_types.split(",").intersect?(types) && current_user

    student_ids =
      if assignment.grade_as_group?
        assignment.representatives(user: current_user).map(&:id)
      else
        context.apply_enrollment_visibility(context.student_enrollments, current_user).pluck(:user_id)
      end
    student_ids.any? && assignment.submissions.where(user_id: student_ids, submission_type: types).exists?
  end

  def rubric
    @assignment = @context.assignments.active.find(params[:assignment_id])
    if authorized_action(@assignment, @current_user, :read)
      render partial: "shared/assignment_rubric_dialog"
    end
  end

  # Provides an assignment's rubric to initialize enhanced rubric component
  def rubric_data
    assignment = @context.assignments.find(params[:assignment_id])

    return unless authorized_action(assignment, @current_user, :update)

    rubric_association = nil
    assigned_rubric = nil
    if assignment.active_rubric_association?
      rubric_association = assignment.rubric_association
      can_update_rubric = can_do(rubric_association.rubric, @current_user, :update)
      assigned_rubric = rubric_json(rubric_association.rubric, @current_user, session, style: "full")
      assigned_rubric[:unassessed] = Rubric.active.unassessed.where(id: rubric_association.rubric.id).exists?
      assigned_rubric[:can_update] = can_update_rubric
      assigned_rubric[:association_count] = RubricAssociation.active.where(rubric_id: rubric_association.rubric.id).count
      rubric_association = rubric_association_json(rubric_association, @current_user, session)
      rubric_association[:can_update] = can_do(assignment.rubric_association, @current_user, :update)
      rubric_association[:can_delete] = can_do(assignment.rubric_association, @current_user, :delete)
    end

    render json: { assigned_rubric:, rubric_association: }
  end

  def syllabus
    rce_js_env
    add_crumb(
      if @context.elementary_enabled?
        t("Important Info")
      else
        t("#crumbs.syllabus", "Syllabus")
      end
    )
    if authorized_action(@context, @current_user, [:read, :read_syllabus])
      return unless tab_enabled?(@context.class::TAB_SYLLABUS)

      @groups = @context.assignment_groups.active.order(
        :position,
        AssignmentGroup.best_unicode_collation_key("name")
      ).to_a
      @syllabus_body = syllabus_user_content

      hash = {
        CONTEXT_ACTION_SOURCE: :syllabus,
      }
      js_env(hash)
      set_tutorial_js_env

      log_asset_access(["syllabus", @context], "syllabus", "other")
      respond_to(&:html)
    end
  end

  def toggle_mute
    return nil unless authorized_action(@context, @current_user, [:manage_grades, :view_all_grades])

    @assignment = @context.assignments.active.find(params[:assignment_id])

    toggle_value = params[:status] == "true"

    method = toggle_value ? :mute! : :unmute!
    @assignment.updating_user = @current_user

    respond_to do |format|
      if @assignment&.send(method)
        format.json { render json: @assignment }
      else
        format.json { render json: @assignment, status: :bad_request }
      end
    end
  end

  def create
    defaults = {}
    defaults[:time_zone_edited] = Time.zone.name if params[:assignment]
    group = get_assignment_group(params[:assignment])
    @assignment ||= @context.assignments.build(strong_assignment_params.merge(defaults))
    return render json: @assignment.errors, status: :bad_request unless submission_types_valid?(@assignment, params.require(:assignment))

    @assignment.workflow_state = "unpublished"
    @assignment.updating_user = @current_user
    @assignment.content_being_saved_by(@current_user)
    @assignment.assignment_group = group if group
    # if no due_at was given, set it to 11:59 pm in the creator's time zone
    @assignment.infer_times
    if authorized_action(@assignment, @current_user, :create)
      SubmissionLifecycleManager.with_executing_user(@current_user) do
        respond_to do |format|
          if @assignment.save
            flash[:notice] = t "notices.created", "Assignment was successfully created."
            format.html { redirect_to named_context_url(@context, :context_assignment_url, @assignment.id) }
            format.json { render json: @assignment.as_json(permissions: { user: @current_user, session: }), status: :created }
          else
            format.html { render :new }
            format.json { render json: @assignment.errors, status: :bad_request }
          end
        end
      end
    end
  end

  def new
    @assignment ||= @context.assignments.temp_record
    @assignment.workflow_state = "unpublished"

    edit
  end

  def edit
    rce_js_env
    @assignment ||= @context.assignments.active.find(params[:id])
    add_crumb(t("#crumbs.assignments", "Assignments"), course_assignments_path(@context))
    if @assignment.new_record?
      add_crumb(@context.root_account.feature_enabled?(:instui_nav) ? t("Create New Assignment") : t("Create new"))
    end

    if @context.root_account.feature_enabled?(:assignment_edit_enhancements_teacher_view) &&
       authorized_action(@assignment, @current_user, @assignment.new_record? ? :create : :update)
      js_env({ ASSIGNMENT_EDIT_ENHANCEMENTS_TEACHER_VIEW: true, ASSIGNMENT_ID: params[:id], COURSE_ID: @context.id })
      css_bundle :assignment_enhancements_teacher_view
      render html: "", layout: true
      return
    end

    if authorized_action(@assignment, @current_user, @assignment.new_record? ? :create : :update)
      @assignment.title = params[:title] if params[:title]
      @assignment.due_at = params[:due_at] if params[:due_at]
      @assignment.points_possible = params[:points_possible] if params[:points_possible]
      @assignment.submission_types = params[:submission_types] if params[:submission_types]
      @assignment.assignment_group_id = params[:assignment_group_id] if params[:assignment_group_id]
      @assignment.ensure_assignment_group(save: false)
      if @context.root_account.suppress_assignments?
        @assignment.suppress_assignment = value_to_boolean(params[:suppress_assignment]) if params.key?(:suppress_assignment)
      end

      if @assignment.submission_types == "online_quiz" && @assignment.quiz
        return redirect_to edit_course_quiz_url(@context, @assignment.quiz, index_edit_params)

      end

      assignment_groups = @context.assignment_groups.active
      group_categories = @context.group_categories
                                 .reject { |c| c.non_collaborative? }
                                 .map { |c| { id: c.id, name: c.name } }

      # if assignment has student submissions and is attached to a deleted group category,
      # add that category to the ENV list so it can be shown on the edit page.
      if @assignment.group_category_deleted_with_submissions?
        locked_category = @assignment.group_category
        group_categories << { id: locked_category.id, name: locked_category.name }
      end

      json_for_assignment_groups = assignment_groups.map do |group|
        assignment_group_json(group, @current_user, session, [], { stringify_json_ids: true })
      end

      assign_to_tags = @context.account.allow_assign_to_differentiation_tags?

      hash = {
        ROOT_FOLDER_ID: Folder.root_folders(@context).first&.id,
        ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS: assign_to_tags,
        CAN_MANAGE_DIFFERENTIATION_TAGS: @context.grants_any_right?(@current_user, session, *RoleOverride::GRANULAR_MANAGE_TAGS_PERMISSIONS),
        ASSIGNMENT_GROUPS: json_for_assignment_groups,
        ASSIGNMENT_INDEX_URL: polymorphic_url([@context, :assignments]),
        ASSIGNMENT_OVERRIDES: assignment_overrides_json(
          @assignment.overrides_for(@current_user, ensure_set_not_empty: true),
          @current_user,
          include_names: true,
        ),
        COURSE_ID: @context.id,
        GROUP_CATEGORIES: group_categories,
        HAS_GRADED_SUBMISSIONS: @assignment.graded_submissions_exist?,
        HAS_GRADING_PERIODS: @context.grading_periods?,
        PERMISSIONS: {
          can_manage_groups: can_do(@context.groups.temp_record, @current_user, :create),
          can_edit_grades: can_do(@context, @current_user, :manage_grades),
          manage_grading_schemes: can_do(@context, @current_user, :manage_grading_schemes),
          set_grading_scheme: can_do(@context, @current_user, :set_grading_scheme),
          manage_rubrics: @assignment.can_manage_rubrics?(@current_user, session)
        },
        VALID_DATE_RANGE: CourseDateRange.new(@context),
        HIDE_ZERO_POINT_QUIZZES_OPTION_ENABLED:
          Account.site_admin.feature_enabled?(:hide_zero_point_quizzes_option),
        GRADING_SCHEME_UPDATES_ENABLED:
          Account.site_admin.feature_enabled?(:grading_scheme_updates),
        ARCHIVED_GRADING_SCHEMES_ENABLED: Account.site_admin.feature_enabled?(:archived_grading_schemes),
      }

      if @context.root_account.feature_enabled?(:instui_nav)
        add_crumb(t("Edit Assignment")) unless @assignment.new_record?
      else
        add_crumb(@assignment.title, polymorphic_url([@context, @assignment])) unless @assignment.new_record?
      end

      hash[:ASSIGNMENT] = assignment_json(@assignment, @current_user, session, override_dates: false)
      hash[:ASSIGNMENT][:has_submitted_submissions] = @assignment.has_submitted_submissions?
      hash[:URL_ROOT] = polymorphic_url([:api_v1, @context, :assignments])
      hash[:CANCEL_TO] = set_cancel_to_url
      hash[:CAN_CANCEL_TO] = [hash[:CANCEL_TO]]
      hash[:CONTEXT_ID] = @context.id
      hash[:CONTEXT_ACTION_SOURCE] = :assignments

      hash[:SHOW_SPEED_GRADER_LINK] = Account.site_admin.feature_enabled?(:additional_speedgrader_links) && @assignment.published? && @assignment.can_view_speed_grader?(@current_user)

      if @context.grading_periods?
        hash[:active_grading_periods] = GradingPeriod.json_for(@context, @current_user)
      end

      append_default_due_time_js_env(@context, hash)

      if context.is_a?(Course)

        if Account.site_admin.feature_enabled?(:grading_scheme_updates)
          hash[:COURSE_DEFAULT_GRADING_SCHEME_ID] = context.grading_standard_id || context.default_grading_standard&.id
        end
      end

      if @assignment.annotatable_attachment_id.present?
        hash[:ANNOTATED_DOCUMENT] = {
          display_name: @assignment.annotatable_attachment.display_name,
          context_type: @assignment.annotatable_attachment.context_type,
          context_id: @assignment.annotatable_attachment.context_id,
          id: @assignment.annotatable_attachment.id
        }
      end

      hash[:USAGE_RIGHTS_REQUIRED] = @context.try(:usage_rights_required?)
      hash[:restrict_quantitative_data] = @context.is_a?(Course) ? @context.restrict_quantitative_data?(@current_user) : false

      js_env(hash)

      set_section_list_js_env
      render :edit
    end
  end

  def set_cancel_to_url
    @assignment.new_record? ? polymorphic_url([@context, :assignments]) : polymorphic_url([@context, @assignment])
  end

  # @API Delete an assignment
  #
  # Delete the given assignment.
  #
  # @example_request
  #     curl https://<canvas>/api/v1/courses/<course_id>/assignments/<assignment_id> \
  #          -X DELETE \
  #          -H 'Authorization: Bearer <token>'
  # @returns Assignment
  def destroy
    @assignment = api_find(@context.assignments.active, params[:id])
    if authorized_action(@assignment, @current_user, :delete)

      SubmissionLifecycleManager.with_executing_user(@current_user) do
        @assignment.destroy
      end

      respond_to do |format|
        format.html { redirect_to(named_context_url(@context, :context_assignments_url)) }
        format.json { render json: assignment_json(@assignment, @current_user, session) }
      end
    end
  end

  # pulish a N.Q assignment from Quizzes Page
  def publish_quizzes
    if authorized_action(@context, @current_user, :manage_assignments_edit)
      @assignments = @context.assignments.active.where(id: params[:quizzes])
      @assignments.each(&:publish!)

      flash[:notice] = t("notices.quizzes_published",
                         { one: "1 quiz successfully published!",
                           other: "%{count} quizzes successfully published!" },
                         count: @assignments.length)

      respond_to do |format|
        format.html { redirect_to named_context_url(@context, :context_quizzes_url) }
        format.json { render json: {}, status: :ok }
      end
    end
  end

  # unpulish a N.Q assignment from Quizzes Page
  def unpublish_quizzes
    if authorized_action(@context, @current_user, :manage_assignments_edit)
      @assignments = @context.assignments.active.where(id: params[:quizzes], workflow_state: "published")
      @assignments.each(&:unpublish!)

      flash[:notice] = t("notices.quizzes_unpublished",
                         { one: "1 quiz successfully unpublished!",
                           other: "%{count} quizzes successfully unpublished!" },
                         count: @assignments.length)

      respond_to do |format|
        format.html { redirect_to named_context_url(@context, :context_quizzes_url) }
        format.json { render json: {}, status: :ok }
      end
    end
  end

  protected

  def strong_assignment_params
    params.require(:assignment)
          .permit(:title,
                  :name,
                  :description,
                  :due_at,
                  :points_possible,
                  :grading_type,
                  :submission_types,
                  :assignment_group,
                  :unlock_at,
                  :lock_at,
                  :group_category,
                  :group_category_id,
                  :grading_standard_id,
                  :grade_group_students_individually,
                  :notify_of_update,
                  :time_zone_edited,
                  :context,
                  :position,
                  :freeze_on_copy,
                  :only_visible_to_overrides,
                  :sis_assignment_id,
                  :integration_id,
                  :omit_from_final_grade,
                  :suppress_assignment,
                  :hide_in_gradebook,
                  :important_dates,
                  allowed_extensions: strong_anything,
                  integration_data: strong_anything)
  end

  def get_assignment_group(assignment_params)
    return unless assignment_params

    if (group_id = assignment_params[:assignment_group_id]).present?
      @context.assignment_groups.find(group_id)
    end
  end

  def normalize_title_param
    params[:title] ||= params[:name]
  end

  def index_edit_params
    params.permit(:title, :due_at, :points_possible, :assignment_group_id, :return_to)
  end

  def filter_speed_grader_by_student_group?
    # Group assignments only need to filter if they show individual students
    return false if @assignment.group_category_id && !@assignment.grade_group_students_individually?

    @context.filter_speed_grader_by_student_group?
  end
  def set_section_list_js_env
    js_env({
             SECTION_LIST: @context.course_sections.active.map do |section|
               {
                 id: section.id,
                 name: section.name,
                 start_at: section.start_at,
                 end_at: section.end_at,
                 override_course_and_term_dates: section.restrict_enrollments_to_section_dates
               }
             end
           })
  end
end
