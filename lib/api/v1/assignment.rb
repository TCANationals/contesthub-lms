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

module Api::V1::Assignment
  include Api::V1::Json
  include ApplicationHelper
  include Api::V1::Locked
  include Api::V1::AssignmentOverride
  include SubmittablesGradingPeriodProtection
  include Api::V1::AvailabilityStatus

  ALL_DATES_LIMIT = 25

  PRELOADS = %i[duplicate_of
                rubric
                rubric_association].freeze

  API_ALLOWED_ASSIGNMENT_OUTPUT_FIELDS = {
    only: %w[
      id
      position
      description
      points_possible
      grading_type
      created_at
      updated_at
      due_at
      lock_at
      unlock_at
      assignment_group_id
      grade_group_students_individually
      group_category_id
      grading_standard_id
      hide_in_gradebook
      omit_from_final_grade
      suppress_assignment
      allowed_attempts
      annotatable_attachment_id
    ]
  }.freeze

  API_ASSIGNMENT_NEW_RECORD_FIELDS = {
    only: %w[
      points_possible
      due_at
      assignment_group_id
      annotatable_attachment_id
    ]
  }.freeze

  EDITABLE_ATTRS_IN_CLOSED_GRADING_PERIOD = %w[
    description
    submission_types
    allowed_extensions
    due_at
    only_visible_to_overrides
    time_zone_edited
  ].freeze

  def assignments_json(assignments, user, session, opts = {})
    # check if all assignments being serialized belong to the same course
    contexts = assignments.map { |a| [a.context_id, a.context_type] }.uniq
    if contexts.length == 1
      # if so, calculate their effective due dates in one go, rather than individually
      opts[:exclude_response_fields] ||= []
      opts[:exclude_response_fields] << "in_closed_grading_period"
      due_dates = EffectiveDueDates.for_course(assignments.first.context, assignments)
    end

    assignments.map do |assignment|
      json = assignment_json(assignment, user, session, opts)
      unless json.key? "in_closed_grading_period"
        json["in_closed_grading_period"] = due_dates.in_closed_grading_period?(assignment)
      end
      json
    end
  end

  def assignment_json(assignment, user, session, opts = {})
    opts.reverse_merge!(
      include_all_dates: false,
      override_dates: true,
      needs_grading_count_by_section: false,
      exclude_response_fields: [],
      include_can_edit: false,
    )

    if opts[:override_dates] && !assignment.new_record?
      assignment = assignment.overridden_for(user)
    end

    fields = assignment.new_record? ? API_ASSIGNMENT_NEW_RECORD_FIELDS : API_ALLOWED_ASSIGNMENT_OUTPUT_FIELDS
    if opts[:exclude_response_fields].include?("description")
      fields_copy = fields[:only].dup
      fields_copy.delete("description")
      fields = { only: fields_copy }
    end

    hash = api_json(assignment, user, session, fields)
    description = api_user_content(hash["description"],
                                   @context || assignment.context,
                                   user,
                                   opts[:preloaded_user_content_attachments] || {},
                                   location: assignment.asset_string)

    hash["course_id"] = assignment.context_id
    hash["name"] = assignment.title
    hash["suppress_assignment"] = assignment.suppress_assignment
    hash["submission_types"] = assignment.submission_types_array
    hash["has_submitted_submissions"] = assignment.has_submitted_submissions?
    hash["max_name_length"] = assignment.max_name_length
    hash["allowed_attempts"] = -1 if assignment.allowed_attempts.nil?

    unless opts[:exclude_response_fields].include?("in_closed_grading_period")
      hash["in_closed_grading_period"] = assignment.in_closed_grading_period?
    end

    availability = calculate_availability_status(assignment.unlock_at, assignment.lock_at)
    hash["availability_status"] = availability if availability&.dig(:status)

    hash["graded_submissions_exist"] = assignment.graded_submissions_exist?

    if opts[:overrides].present?
      hash["overrides"] = assignment_overrides_json(opts[:overrides], user)
    elsif opts[:include_overrides]
      hash["overrides"] = assignment_overrides_json(assignment.assignment_overrides.select(&:active?), user)
    end

    unless assignment.user_submitted.nil?
      hash["user_submitted"] = assignment.user_submitted
    end

    hash["omit_from_final_grade"] = assignment.omit_from_final_grade?

    hash["hide_in_gradebook"] = assignment.hide_in_gradebook?

    if PluginSetting.settings_for_plugin(:assignment_freezer)
      hash["freeze_on_copy"] = assignment.freeze_on_copy?
      hash["frozen"] = assignment.frozen_for_user?(user)
      hash["frozen_attributes"] = assignment.frozen_attributes_for_user(user)
    end

    hash["is_quiz_assignment"] = assignment.quiz? && assignment.quiz.assignment?
    hash["can_duplicate"] = assignment.can_duplicate?
    hash["original_course_id"] = assignment.duplicate_of&.course&.id
    hash["original_assignment_id"] = assignment.duplicate_of&.id
    hash["original_assignment_name"] = assignment.duplicate_of&.name
    hash["workflow_state"] = assignment.workflow_state
    hash["important_dates"] = assignment.important_dates

    return hash if assignment.new_record?

    # use already generated hash['description'] because it is filtered by
    # Assignment#filter_attributes_for_user when the assignment is locked
    unless opts[:exclude_response_fields].include?("description")
      hash["description"] = description
    end

    can_manage = assignment.context.grants_any_right?(user, :manage, :manage_grades, :manage_assignments_edit)
    hash["muted"] = assignment.muted?
    hash["html_url"] = course_assignment_url(assignment.context_id, assignment)
    if assignment.can_view_speed_grader?(user)
      hash["speed_grader_url"] = speed_grader_course_gradebook_url(assignment.context, assignment_id: assignment.id)
    end
    if can_manage
      hash["has_overrides"] = assignment.has_overrides?
    end


    include_needs_grading_count = opts[:exclude_response_fields].exclude?("needs_grading_count")
    if include_needs_grading_count && assignment.context.grants_right?(user, :manage_grades)
      # Results are served from RequestCache when the caller pre-warmed the
      # batch (e.g. assignments_api_controller, assignment_group_json).
      # Falls back to a per-assignment computation when called without prior warming.
      query = Assignments::NeedsGradingCountQuery.new([assignment], user)
      if opts[:needs_grading_count_by_section]
        hash["needs_grading_count_by_section"] = query.count_by_section[assignment.global_id]
      end
      hash["needs_grading_count"] = query.count[assignment.global_id]
    end

    if assignment.context.grants_any_right?(user, :read_sis, :manage_sis)
      hash["sis_assignment_id"] = assignment.sis_source_id
      hash["integration_id"] = assignment.integration_id
      hash["integration_data"] = assignment.integration_data
    end

    if assignment.quiz?
      hash["quiz_id"] = assignment.quiz.id
      hash["anonymous_submissions"] = !!assignment.quiz.anonymous_submissions
    end

    if assignment.allowed_extensions.present?
      hash["allowed_extensions"] = assignment.allowed_extensions
    end

    if opts[:include_has_rubric]
      hash["has_rubric"] = assignment.active_rubric_association?
    end

    unless opts[:exclude_response_fields].include?("rubric")
      if assignment.active_rubric_association?
        hash["use_rubric_for_grading"] = !!assignment.rubric_association.use_for_grading
        if assignment.rubric_association.rubric
          hash["free_form_criterion_comments"] = !!assignment.rubric_association.rubric.free_form_criterion_comments
        end
      end

      if assignment.active_rubric_association?
        rubric = assignment.rubric
        hash["rubric"] = rubric.data.map do |row|
          row_hash = row.slice(:id, :points, :description, :long_description, :ignore_for_scoring)
          row_hash["criterion_use_range"] = row[:criterion_use_range] || false
          row_hash["ratings"] = row[:ratings].map do |c|
            rating_hash = c.slice(:id, :points, :description, :long_description)
            rating_hash["long_description"] = c[:long_description] || ""
            rating_hash
          end
          row_hash
        end
        hash["rubric_settings"] = {
          "id" => rubric.id,
          "title" => rubric.title,
          "points_possible" => rubric.points_possible,
          "free_form_criterion_comments" => !!rubric.free_form_criterion_comments,
          "hide_score_total" => !!assignment.rubric_association.hide_score_total,
          "hide_points" => !!assignment.rubric_association.hide_points
        }
      end
    end

    if opts[:include_all_dates]
      hash["all_dates"] = assignment.dates_hash_visible_to(user)
    end

    if opts[:include_can_edit]
      can_edit_assignment = assignment.user_can_update?(user, session)
      hash["can_edit"] = can_edit_assignment
      hash["all_dates"]&.each do |date_hash|
        in_closed_grading_period = date_in_closed_grading_period?(date_hash["due_at"])
        date_hash["in_closed_grading_period"] = in_closed_grading_period
        date_hash["can_edit"] = can_edit_assignment && (!in_closed_grading_period || !constrained_by_grading_periods?)
      end
    end

    hash["all_dates"]&.each do |date_hash|
      availability = calculate_availability_status(date_hash["unlock_at"], date_hash["lock_at"])
      date_hash["availability_status"] = availability if availability&.dig(:status)
    end

    if opts[:include_module_ids]
      modulable = case assignment.submission_types
                  when "online_quiz" then assignment.quiz
                  else assignment
                  end

      if modulable
        hash["module_ids"] = modulable.context_module_tags.map(&:context_module_id)
        hash["module_positions"] = modulable.context_module_tags.map(&:position)
      end
    end

    hash["published"] = assignment.published?
    if can_manage
      hash["unpublishable"] = assignment.can_unpublish?
    end

    hash["only_visible_to_overrides"] = value_to_boolean(assignment.only_visible_to_overrides)
    hash["visible_to_everyone"] = assignment.visible_to_everyone

    if opts[:include_visibility]
      hash["assignment_visibility"] = (opts[:assignment_visibilities] || assignment.students_with_visibility.pluck(:id).uniq).map(&:to_s)
    end

    if (submission = opts[:submission])
      should_show_statistics = opts[:include_score_statistics] && assignment.can_view_score_statistics?(user)

      if submission.is_a?(Array)
        ActiveRecord::Associations.preload(submission, :quiz_submission) if assignment.quiz?
        hash["submission"] = submission.map do |s|
          submission_json(s,
                          assignment,
                          user,
                          session,
                          assignment.context,
                          params[:include],
                          params,
                          preloaded_enrollments_by_user_id: opts[:preloaded_enrollments_by_user_id])
        end
        should_show_statistics &&= submission.any? do |s|
          s.assignment = assignment # Avoid extra query in submission.hide_grade_from_student? to get assignment
          s.eligible_for_showing_score_statistics?
        end
      else
        hash["submission"] = submission_json(submission,
                                             assignment,
                                             user,
                                             session,
                                             assignment.context,
                                             params[:include],
                                             params,
                                             preloaded_enrollments_by_user_id: opts[:preloaded_enrollments_by_user_id])
        submission.assignment = assignment # Avoid extra query in submission.hide_grade_from_student? to get assignment
        should_show_statistics &&= submission.eligible_for_showing_score_statistics?
      end

      if should_show_statistics && (stats = assignment&.score_statistic)
        hash["score_statistics"] = {
          "min" => stats.minimum.to_f.round(1),
          "max" => stats.maximum.to_f.round(1),
          "mean" => stats.mean.to_f.round(1)
        }
        if stats.median.nil?
          # We must be serving an old score statistics, go update in the background to ensure it exists next time
          ScoreStatisticsGenerator.update_score_statistics_in_singleton(@context)
        elsif Account.site_admin.feature_enabled?(:enhanced_grade_statistics)
          hash["score_statistics"]["upper_q"] = stats.upper_q.to_f.round(1)
          hash["score_statistics"]["median"] = stats.median.to_f.round(1)
          hash["score_statistics"]["lower_q"] = stats.lower_q.to_f.round(1)
        end
      end
    end

    if opts[:bucket]
      hash["bucket"] = opts[:bucket]
    end

    locked_json(hash, assignment, user, "assignment")

    if assignment.context.present?
      hash["submissions_download_url"] = submissions_download_url(assignment.context, assignment)
    end


    hash["post_manually"] = assignment.post_manually?

    if opts[:include_can_submit] && !assignment.quiz? && !submission.is_a?(Array)
      hash["can_submit"] = assignment.expects_submission? &&
                           !assignment.locked_for?(user) &&
                           assignment.rights_status(user, :submit)[:submit] &&
                           (submission.nil? || submission.attempts_left.nil? || submission.attempts_left > 0)
    end

    if opts[:include_ab_guid]
      hash["ab_guid"] = assignment.ab_guid || []
    end

    hash["restrict_quantitative_data"] = assignment.restrict_quantitative_data?(user, check_extra_permissions: true) || false

    hash
  end

  API_ALLOWED_ASSIGNMENT_INPUT_FIELDS = %w[
    name
    description
    position
    points_possible
    grading_type
    allowed_extensions
    due_at
    lock_at
    unlock_at
    assignment_group_id
    group_category_id
    grade_group_students_individually
    grading_standard_id
    freeze_on_copy
    notify_of_update
    sis_assignment_id
    integration_id
    hide_in_gradebook
    omit_from_final_grade
    suppress_assignment
    allowed_attempts
    important_dates
  ].freeze

  def create_api_assignment(assignment, assignment_params, user, context = assignment.context, calculate_grades: nil)
    return :forbidden unless grading_periods_allow_submittable_create?(assignment, assignment_params)

    prepared_create = prepare_assignment_create_or_update(assignment, assignment_params, user, context)
    return false unless prepared_create[:valid]

    response = :created

    Assignment.suspend_due_date_caching do
      response = if prepared_create[:overrides].present?
                   create_api_assignment_with_overrides(prepared_create, user)
                 else
                   prepared_create[:assignment].save!
                   :created
                 end
    end

    calc_grades = calculate_grades ? value_to_boolean(calculate_grades) : true
    SubmissionLifecycleManager.recompute(prepared_create[:assignment], update_grades: calc_grades, executing_user: user)

    response
  rescue ActiveRecord::RecordInvalid
    false
  end

  def update_api_assignment(assignment, assignment_params, user, context = assignment.context, opts = {})
    return :forbidden unless grading_periods_allow_submittable_update?(assignment, assignment_params)

    prepared_update = prepare_assignment_create_or_update(assignment, assignment_params, user, context)
    return false unless prepared_update[:valid]

    cached_due_dates_changed = prepared_update[:assignment].update_cached_due_dates?
    response = :ok

    Assignment.suspend_due_date_caching do
      response = if prepared_update[:overrides]
                   update_api_assignment_with_overrides(prepared_update, user)
                 else
                   if assignment_params["force_updated_at"] && !prepared_update[:assignment].changed?
                     prepared_update[:assignment].touch
                   else
                     prepared_update[:assignment].save!
                   end
                   :ok
                 end
    end

    if @overrides_affected.to_i > 0 || cached_due_dates_changed
      assignment.clear_cache_key(:availability)
      assignment.quiz.clear_cache_key(:availability) if assignment.quiz?
      SubmissionLifecycleManager.recompute(prepared_update[:assignment], update_grades: true, executing_user: user)
    end

    response
  rescue ActiveRecord::RecordInvalid => e
    assignment.errors.add("invalid_record", e)
    false
  end

  API_ALLOWED_SUBMISSION_TYPES = [
    "online_quiz",
    "none",
    "on_paper",
    "online_upload",
    "online_text_entry",
    "online_url",
    "media_recording",
    "not_graded",

    "student_annotation",
    ""
  ].freeze

  def submission_types_valid?(assignment, assignment_params)
    if assignment_params.key?(:discussion_topic) || assignment_params.key?(:checkpoints) || assignment_params.key?(:has_sub_assignments)
      assignment.errors.add("assignment[submission_types]", I18n.t("Invalid submission types"))
      return false
    end

    return true if assignment_params["submission_types"].nil?

    assignment_params["submission_types"] = Array(assignment_params["submission_types"])

    if assignment_params["submission_types"].present? &&
       !assignment_params["submission_types"].all? do |s|

         API_ALLOWED_SUBMISSION_TYPES.include?(s)
       end
      assignment.errors.add("assignment[submission_types]",
                            I18n.t("assignments_api.invalid_submission_types",
                                   "Invalid submission types"))
      return false
    end
    true
  end

  # validate that date and times are iso8601
  def assignment_dates_valid?(assignment, assignment_params)
    errors = %w[due_at lock_at unlock_at].map do |v|
      next unless assignment_params[v].present? && assignment_params[v] !~ Api::ISO8601_REGEX

      assignment.errors.add("assignment[#{v}]",
                            I18n.t("assignments_api.invalid_date_time",
                                   "Invalid datetime for %{attribute}",
                                   attribute: v))
    end

    errors.compact.empty?
  end

  def assignment_group_id_valid?(assignment, assignment_params)
    ag_id = assignment_params["assignment_group_id"].presence
    # if ag_id is a non-numeric string, ag_id.to_i will == 0
    if ag_id && ag_id.to_i <= 0
      assignment.errors.add("assignment[assignment_group_id]", I18n.t(:not_a_number, "must be a positive number"))
      false
    else
      true
    end
  end

  def assignment_editable_fields_valid?(assignment, user)
    return true if assignment.context.account_membership_allows(user)
    # if not in closed grading period editable fields are valid
    return true unless assignment.in_closed_grading_period?
    # if assignment was not and is still not gradeable fields are valid
    return true unless assignment.gradeable_was? || assignment.gradeable?

    impermissible_changes = assignment.changes.keys - EDITABLE_ATTRS_IN_CLOSED_GRADING_PERIOD
    # backend is title, frontend is name
    impermissible_changes << "name" if impermissible_changes.delete("title")
    return true unless impermissible_changes.present?

    impermissible_changes.each do |change|
      assignment.errors.add(change, I18n.t("cannot be changed because this assignment is due in a closed grading period"))
    end
    false
  end

  def update_from_params(assignment, assignment_params, user, context = assignment.context)
    update_params = assignment_params.permit(allowed_assignment_input_fields(assignment))

    if update_params["submission_types"].is_a? Array
      update_params["submission_types"] = update_params["submission_types"].map do |type|
        # TODO: remove. this was temporary backward support for a hotfix
        (type == "online_media_recording") ? "media_recording" : type
      end
      update_params["submission_types"] = update_params["submission_types"].join(",")
    end

    update_params["submission_types"] ||= "not_graded" if update_params["grading_type"] == "not_graded"

    if update_params.key?("assignment_group_id")
      ag_id = update_params.delete("assignment_group_id").presence
      assignment.assignment_group = assignment.context.assignment_groups.where(id: ag_id).first
    end

    if update_params.key?("ab_guid")
      assignment.ab_guid.clear
      ab_guids = update_params.delete("ab_guid").presence
      Array(ab_guids).each do |guid|
        assignment.ab_guid << guid if guid.present?
      end
    end

    if update_params.key?("group_category_id") && !assignment.group_category_deleted_with_submissions?
      gc_id = update_params.delete("group_category_id").presence
      assignment.group_category = assignment.context.group_categories.where(id: gc_id).first
    end

    if update_params.key?("grading_standard_id")
      standard_id = update_params.delete("grading_standard_id")
      if assignment.grants_right?(user, :set_grading_scheme)
        if standard_id.present?
          grading_standard = GradingStandard.for(context).where(id: standard_id).first
          assignment.grading_standard = grading_standard if grading_standard
        else
          assignment.grading_standard = nil
        end
      end
    end

    if assignment.context.grants_right?(user, :manage_sis)
      if update_params.key?("sis_assignment_id") && update_params["sis_assignment_id"].blank?
        update_params["sis_assignment_id"] = nil
      end

      data = update_params["integration_data"]
      update_params["integration_data"] = JSON.parse(data) if data.is_a?(String)
    else
      update_params.delete("sis_assignment_id")
      update_params.delete("integration_id")
      update_params.delete("integration_data")
    end

    # do some fiddling with due_at for fancy midnight and add to update_params
    if update_params["due_at"].present? && update_params["due_at"] =~ Api::ISO8601_REGEX
      update_params["time_zone_edited"] = Time.zone.name
    end

    # TODO: allow rubric creation

    if update_params.key?("description")
      assignment.saving_user = user
      update_params["description"] = process_incoming_html_content(update_params["description"])
    end

    if assignment_params.key? "published"
      published = value_to_boolean(assignment_params["published"])
      assignment.workflow_state = published ? "published" : "unpublished"
    end

    if assignment_params.key? "only_visible_to_overrides"
      assignment.only_visible_to_overrides = value_to_boolean(assignment_params["only_visible_to_overrides"])
    end

    if update_params.key?(:submission_types)
      if update_params[:submission_types].include?("student_annotation")
        if assignment_params.key?(:annotatable_attachment_id)
          attachment = Attachment.find(assignment_params.delete(:annotatable_attachment_id))
          assignment.annotatable_attachment = attachment.copy_to_student_annotation_documents_folder(assignment.course)
        end
      else
        assignment.annotatable_attachment_id = nil
      end
    end

    if update_params["allowed_attempts"].to_i == -1 && assignment.allowed_attempts.nil?
      # if allowed_attempts is nil, the api json will replace it with -1 for some reason
      # so if it's included in the json to update, we should just ignore it
      update_params.delete("allowed_attempts")
    end

    if update_params.key?("important_dates")
      update_params["important_dates"] = value_to_boolean(update_params["important_dates"])
    end

    assignment.updating_user = user
    assignment.attributes = update_params
    assignment.infer_times

    assignment
  end

  def submissions_hash(include_params, assignments)
    return {} unless include_params.include?("submission")

    subs_list = @context.submissions
                        .where(assignment_id: assignments.map(&:id))
                        .for_user(@current_user)
    subs_list.index_by(&:assignment_id)
  end

  private
  def prepare_assignment_create_or_update(assignment, assignment_params, user, context = assignment.context)
    raise "needs strong params" unless assignment_params.is_a?(ActionController::Parameters)

    if assignment_params[:points_possible].blank? &&
       (assignment.new_record? || assignment_params.key?(:points_possible)) # only change if they're deliberately updating to blank
      assignment_params[:points_possible] = 0
    end

    unless assignment.new_record?
      assignment.restore_attributes
      old_assignment = assignment.clone
      old_assignment.instance_variable_set(:@new_record, false)
      old_assignment.id = assignment.id
    end

    invalid = { valid: false }
    return invalid unless submission_types_valid?(assignment, assignment_params)

    overrides = pull_overrides_from_params(assignment_params)

    if assignment_params[:allowed_extensions].present? && assignment_params[:allowed_extensions].length > Assignment.maximum_string_length
      assignment.errors.add("assignment[allowed_extensions]", I18n.t("Value too long, allowed length is %{length}", length: Assignment.maximum_string_length))
      return invalid
    end

    return invalid unless update_parameters_valid?(assignment, assignment_params, user, overrides)

    updated_assignment = update_from_params(assignment, assignment_params, user, context)
    return invalid unless assignment_editable_fields_valid?(updated_assignment, user)

    assignment.saving_user = user

    {
      assignment:,
      overrides:,
      old_assignment:,
      notify_of_update: assignment_params[:notify_of_update],
      valid: true
    }
  end

  def create_api_assignment_with_overrides(prepared_update, user)
    assignment = prepared_update[:assignment]
    overrides = prepared_update[:overrides]

    return :forbidden unless grading_periods_allow_assignment_overrides_batch_create?(assignment, overrides)

    assignment.transaction do
      assignment.save_without_broadcasting!
      batch_update_assignment_overrides(assignment, overrides, user)
    end

    assignment.do_notifications!(prepared_update[:old_assignment], notify: prepared_update[:notify_of_update])
    :created
  end

  def remove_differentiation_tag_overrides(overrides_to_delete)
    tag_overrides = overrides_to_delete.select { |o| o.set_type == "Group" && o.set.non_collaborative? }
    tag_overrides.each(&:destroy!)
  end

  def update_api_assignment_with_overrides(prepared_update, user)
    assignment = prepared_update[:assignment]
    overrides = prepared_update[:overrides]

    prepared_batch = prepare_assignment_overrides_for_batch_update(assignment, overrides, user)

    return :forbidden unless grading_periods_allow_assignment_overrides_batch_update?(assignment, prepared_batch)

    assignment.transaction do

      # remove differentiation tag overrides if they are being deleted
      # and account setting is disabled. The assignment will fail validation
      # if these overrides exist and the account setting is disabled
      unless @context.account.allow_assign_to_differentiation_tags?
        remove_differentiation_tag_overrides(prepared_batch[:overrides_to_delete])
      end

      # validate_assignment_overrides runs as a save callback, but if the group
      # category is changing, remove overrides for old groups first so we don't
      # fail validation
      assignment.validate_assignment_overrides if assignment.will_save_change_to_group_category_id?
      assignment.updating_user = user
      assignment.save_without_broadcasting!
      perform_batch_update_assignment_overrides(assignment, prepared_batch)
    end

    assignment.do_notifications!(prepared_update[:old_assignment], notify: prepared_update[:notify_of_update])
    :ok
  end

  def pull_overrides_from_params(assignment_params)
    overrides = deserialize_overrides(assignment_params[:assignment_overrides])
    overrides = [] if !overrides && assignment_params.key?(:assignment_overrides)
    assignment_params.delete(:assignment_overrides)
    overrides
  end

  def update_parameters_valid?(assignment, assignment_params, user, overrides)
    return false unless !overrides || overrides.is_a?(Array)
    return false unless assignment_group_id_valid?(assignment, assignment_params)
    return false unless assignment_dates_valid?(assignment, assignment_params)

    if assignment_params[:submission_types]&.include?("student_annotation")
      return false unless assignment_params.key?(:annotatable_attachment_id)

      attachment = Attachment.find_by(id: assignment_params[:annotatable_attachment_id])
      return false unless attachment&.grants_right?(user, :read)
    end

    true
  end

  def submissions_download_url(context, assignment)
    if assignment.quiz?
      course_quiz_quiz_submissions_url(context, assignment.quiz, zip: 1)
    else
      course_assignment_submissions_url(context, assignment, zip: 1)
    end
  end

  def allowed_assignment_input_fields(assignment)
    should_update_submission_types =
      !assignment.submission_types&.include?("online_quiz") ||
      assignment.submissions.having_submission.empty?

    API_ALLOWED_ASSIGNMENT_INPUT_FIELDS + [
      { "allowed_extensions" => strong_anything },
      { "integration_data" => strong_anything },
      ({ "submission_types" => strong_anything } if should_update_submission_types),
      { "ab_guid" => strong_anything },
      ({ "suppress_assignment" => strong_anything } if assignment.root_account.suppress_assignments?),
    ].compact
  end
end
