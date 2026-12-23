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

require "canvas/draft_state_validations"

class AbstractAssignment < ApplicationRecord
  self.table_name = "assignments"

  include Workflow
  include TextHelper
  include HasContentTags
  include CopyAuthorizedLinks
  include Mutable
  include ContextModuleItem
  include DatesOverridable
  include SearchTermHelper
  include Canvas::DraftStateValidations
  include DuplicatingObjects
  include LockedFor
  include LinkedAttachmentHandler

  ALLOWED_GRADING_TYPES = %w[points percent letter_grade gpa_scale pass_fail not_graded].to_set.freeze
  POINTED_GRADING_TYPES = %w[points percent letter_grade gpa_scale].to_set.freeze

  OFFLINE_SUBMISSION_TYPES = %i[on_paper none not_graded].freeze
  SUBMITTABLE_TYPES = %w[online_quiz].freeze
  DEFAULT_POINTS_POSSIBLE = 0

  DUPLICATED_IN_CONTEXT = "duplicated_in_context"
  QUIZ_SUBMISSION_VERSIONS_LIMIT = 65

  attr_accessor(
    :resource_map,
    :copying,
    :grade_posting_in_progress,
    :needs_update_cached_due_dates,
    :previous_id,
    :saved_by,
    :updated_submissions, # for testing
    :user_submitted
  )

  attr_reader :assignment_changed, :posting_params_for_notifications

  has_many :submissions, -> { active.preload(:grading_period) }, inverse_of: :assignment, foreign_key: :assignment_id
  has_many :all_submissions, class_name: "Submission", dependent: :delete_all, inverse_of: :assignment, foreign_key: :assignment_id
  belongs_to :annotatable_attachment, class_name: "Attachment"
  has_many :attachments, as: :context, inverse_of: :context, dependent: :destroy
  has_many :attachment_associations, as: :context, inverse_of: :context
  has_one :quiz, class_name: "Quizzes::Quiz", inverse_of: :assignment, foreign_key: :assignment_id
  belongs_to :assignment_group
  has_one :rubric_association, -> { where(purpose: "grading").order(:created_at).preload(:rubric) }, as: :association, inverse_of: :association_object
  has_one :rubric, -> { merge(RubricAssociation.active) }, through: :rubric_association
  has_one :teacher_enrollment, -> { preload(:user).where(enrollments: { workflow_state: "active", type: "TeacherEnrollment" }) }, class_name: "TeacherEnrollment", foreign_key: "course_id", primary_key: "context_id", inverse_of: false
  belongs_to :context, polymorphic: [:course]
  belongs_to :grading_standard
  belongs_to :group_category, inverse_of: :assignments
  has_many :active_groups, -> { merge(GroupCategory.active).merge(Group.active) }, through: :group_category, source: :groups
  has_many :group_memberships, through: :active_groups
  has_many :assigned_students, through: :submissions, source: :user
  has_many :enrollments_for_assigned_students, -> { active.not_fake.where("enrollments.course_id = submissions.course_id") }, through: :assigned_students, source: :enrollments
  has_many :sections_for_assigned_students, -> { active.distinct }, through: :enrollments_for_assigned_students, source: :course_section

  belongs_to :duplicate_of, class_name: "AbstractAssignment", optional: true, inverse_of: :duplicates
  has_many :duplicates, class_name: "AbstractAssignment", inverse_of: :duplicate_of, foreign_key: "duplicate_of_id"

  has_one :score_statistic, dependent: :destroy, inverse_of: :assignment, foreign_key: :assignment_id
  has_one :post_policy, dependent: :destroy, inverse_of: :assignment, foreign_key: :assignment_id
  has_one :scheduled_post, dependent: :destroy, inverse_of: :assignment, foreign_key: :assignment_id

  has_many :auditor_grade_change_records,
           class_name: "Auditors::ActiveRecord::GradeChangeRecord",
           dependent: :destroy,
           inverse_of: :assignment,
           foreign_key: :assignment_id

  has_many :comment_bank_items, dependent: :destroy, inverse_of: :assignment
  scope :assigned_to_student, ->(student_id) { joins(:submissions).where(submissions: { user_id: student_id }) }
  scope :not_excluded_from_accessibility_scan, lambda {
    where.not(submission_types: "online_quiz")
  }

  scope :nondeleted, -> { where.not(workflow_state: "deleted") }
  scope :assignments_only, -> { where(type: "Assignment") }

  def self.assignment_scope_for_context(context)
    assignments_only.where(context:)
  end

  validate :group_category_changes_ok?
  validate :due_date_ok?, unless: :active_assignment_overrides?
  validate :positive_points_possible?
  validate :reasonable_points_possible?
  validate :assignment_name_length_ok?, unless: :deleted?
  validate :annotatable_and_group_exclusivity_ok?
  validate :allowed_extensions_length_ok?
  validates :allowed_attempts, numericality: { greater_than: 0 }, unless: proc { |a| a.allowed_attempts == -1 }, allow_nil: true
  validates :sis_source_id, uniqueness: { scope: :root_account_id }, allow_nil: true

  before_validation do |assignment|
    assignment.points_possible = nil unless assignment.graded?
    assignment.infer_grading_type
    true
  end

  # included to make it easier to work with api, which returns
  # sis_source_id as sis_assignment_id.
  alias_attribute :sis_assignment_id, :sis_source_id

  def self.html_fields
    %w[description]
  end


  def context_code
    "#{context_type.downcase}_#{context_id}"
  end

  def positive_points_possible?
    return false if points_possible.to_i >= 0
    return false unless points_possible_changed?

    errors.add(
      :points_possible,
      I18n.t(
        "invalid_points_possible",
        "The value of possible points for this assignment must be zero or greater."
      )
    )
  end

  def reasonable_points_possible?
    return false if points_possible.to_i < 1_000_000_000
    return false unless points_possible_changed?

    errors.add(
      :points_possible,
      I18n.t(
        "The value of possible points for this assignment cannot exceed 999999999."
      )
    )
  end

  def get_potentially_conflicting_titles(title_base)
    Assignment.active.for_course(context_id).starting_with_title(title_base).pluck("title").to_set
  end

  # A duplicated rubric association points to the original rubric.
  #
  # Other has_ relations are not duplicated for various reasons.
  # These are:
  #
  # attachments, submissions
  # teacher_enrollment
  # TODO: Try to get more of that stuff duplicated
  def duplicate(opts = {})
    raise "This assignment can't be duplicated" unless can_duplicate?

    # Don't clone a new record
    return self if new_record?

    result = clone
    result.saving_user = opts[:user]
    result.all_submissions.clear
    result.attachments.clear
    %i[integration_data
       integration_id
       migration_id
       sis_source_id].each do |attr|
      result.send(:"#{attr}=", nil)
    end

    # Default to the last position of all active assignments in the group.  Clients can still
    # override later.  Just helps to avoid duplicate positions.
    result.position = Assignment.active.where(assignment_group:).maximum(:position) + 1 if assignment_group
    result.title = opts[:copy_title] || get_copy_title(self, t("Copy"), title)
    if active_rubric_association?
      result.rubric_association = rubric_association.clone
      result.rubric_association.skip_updating_points_possible = true
    end

    # Link the duplicated assignment to this assignment
    result.duplicate_of = self

    result.workflow_state = "unpublished"

    result
  end

  def can_duplicate?
    !quiz?
  end

  def ensure_points_possible!
    return if points_possible.present?
    return unless grading_type_requires_points?

    update!(points_possible: DEFAULT_POINTS_POSSIBLE)
  end

  # Returns the value to be stored in the polymorphic type column for Polymorphic Associations.
  def self.polymorphic_name
    "Assignment"
  end

  # Returns the value to be used for asset string prefixes.
  def self.reflection_type_name
    name.underscore
  end

  def self.serialization_root_key
    name.underscore
  end

  def self.url_context_class
    self
  end

  delegate :restrict_quantitative_data?, to: :course

  def group_category_changes_ok?
    return false unless group_category_id_changed?

    if has_submitted_submissions?
      errors.add :group_category_id,
                 I18n.t("The group category can't be changed because students have already submitted on this assignment")
    end

  end
  private :group_category_changes_ok?

  def max_name_length
    Assignment.maximum_string_length
  end

  def graded_submissions_exist?
    return false unless graded?

    graded_count.positive?
  end

  validates :context_id, :context_type, :workflow_state, presence: true

  validates :title, presence: { if: :title_changed? }
  validates :description, length: { maximum: maximum_long_text_length, allow_blank: true }
  validate :frozen_atts_not_altered, if: :frozen?, on: :update
  validates :grading_type, inclusion: { in: ALLOWED_GRADING_TYPES }
  validates :hide_in_gradebook, inclusion: { in: [true, false] }
  validates :hide_in_gradebook, comparison: { equal_to: :omit_from_final_grade }, if: :hide_in_gradebook?
  validates :hide_in_gradebook, inclusion: { in: [false] }, if: -> { points_possible.present? && points_possible > 0 }

  acts_as_list scope: :assignment_group
  simply_versioned keep: 5, versioned_associations: [:attachment_associations]
  sanitize_field :description, CanvasSanitize::SANITIZE
  copy_authorized_links(:description) { [context, nil] }

  def root_account
    context&.root_account
  end

  def name
    title
  end

  def suppress!
    update(suppress_assignment: true)
  end

  def name=(val)
    self.title = val
  end

  serialize :integration_data, type: Hash

  # file extensions allowed for online_upload submission
  serialize :allowed_extensions, type: Array

  def allowed_extensions=(new_value)
    # allow both comma and whitespace as separator
    new_value = new_value.split(/[\s,]+/) if new_value.is_a?(String)

    # remove the . if they put it on, and extra whitespace
    new_value.map! { |v| v.strip.delete_prefix(".").downcase } if new_value.is_a?(Array)

    super
  end

  # ensure a root_account_id is set before validation so that we can
  # properly validate sis_source_id uniqueness by root_account_id
  before_validation :set_root_account_id, on: :create
  before_create :set_muted

  before_save :process_if_quiz,
              :default_values,
              :validate_assignment_overrides

  after_save  :update_submissions_and_grades_if_details_changed,
              :update_grading_period_grades,
              :touch_assignment_group,
              :touch_context,
              :update_grading_standard,
              :update_submittable,
              :update_submissions_later,
              :delete_empty_abandoned_children,
              :update_cached_due_dates,
              :apply_late_policy,
              :create_default_post_policy

  after_save  :mark_module_progressions_outdated, if: :update_cached_due_dates?
  after_save  :workflow_change_refresh_content_partication_counts, if: :saved_change_to_workflow_state?
  after_save  :submission_types_change_refresh_content_participation_counts, if: :saved_change_to_submission_types?

  has_a_broadcast_policy

  after_save :remove_assignment_updated_flag # this needs to be after has_a_broadcast_policy for the message to be sent

  def validate_assignment_overrides(opts = {})
    if opts[:force_override_destroy] || will_save_change_to_group_category_id?
      # needs to be .each(&:destroy) instead of .update_all(:workflow_state =>
      # 'deleted') so that the override gets versioned properly
      active_assignment_overrides
        .where(set_type: "Group")
        .each do |o|
          o.dont_touch_assignment = true
          o.destroy
        end
    end

    AssignmentOverrideStudent.clean_up_for_assignment(self)
  end

  def touch_assignment_group
    if saved_change_to_assignment_group_id? && assignment_group_id_before_last_save.present?
      AssignmentGroup.where(id: assignment_group_id_before_last_save).update_all(updated_at: Time.zone.now.utc)
    end
    AssignmentGroup.where(id: assignment_group_id).update_all(updated_at: Time.zone.now.utc) if assignment_group_id
    true
  end

  def update_student_submissions(updating_user)
    graded_at = Time.zone.now
    submissions.graded.preload(:user).find_each do |s|
      if grading_type == "pass_fail" && ["complete", "pass"].include?(s.grade)
        s.score = points_possible
      end
      s.grade = score_to_grade(s.score, s.grade)
      s.graded_at = graded_at
      s.assignment = self
      s.assignment_changed_not_sub = true
      s.grade_change_event_author_id = updating_user&.id
      s.grader = updating_user if updating_user

      # Skip the grade calculation for now. We'll do it at the end.
      s.skip_grade_calc = true
      s.with_versioning(explicit: true) { s.save! }
    end

    unless saved_by == :migration
      context.recompute_student_scores
    end
  end

  def needs_to_update_submissions?
    !previously_new_record? &&
      (saved_change_to_points_possible? || saved_change_to_grading_type? || saved_change_to_grading_standard_id?) &&
      submissions.graded.exists?
  end
  private :needs_to_update_submissions?

  # if a teacher changes the settings for an assignment and students have
  # already been graded, then we need to update the "grade" column to
  # reflect the changes
  def update_submissions_and_grades_if_details_changed
    if needs_to_update_submissions?
      delay_if_production.update_student_submissions(@updating_user)
    else
      update_grades_if_details_changed
    end
    true
  end

  def needs_to_recompute_grade?
    !previously_new_record? && (
      saved_change_to_points_possible? ||
      saved_change_to_workflow_state? ||
      saved_change_to_assignment_group_id? ||
      saved_change_to_only_visible_to_overrides? ||
      saved_change_to_omit_from_final_grade?
    )
  end
  private :needs_to_recompute_grade?

  def update_grades_if_details_changed
    if needs_to_recompute_grade? && saved_by != :migration
      self.class.connection.after_transaction_commit { context.recompute_student_scores }
    end
    true
  end
  private :update_grades_if_details_changed

  def update_grading_period_grades
    return true unless saved_change_to_due_at? && !previously_new_record? && context.grading_periods? && saved_by != :migration

    grading_period_was = GradingPeriod.for_date_in_course(date: due_at_before_last_save, course: context)
    grading_period = GradingPeriod.for_date_in_course(date: due_at, course: context)
    return true if grading_period_was&.id == grading_period&.id

    if grading_period_was
      # recalculate just the old grading period's score
      context.recompute_student_scores(grading_period_id: grading_period_was.id, update_course_score: false)
    end

    unless needs_to_recompute_grade? || needs_to_update_submissions?
      # recalculate the new grading period's score. If the grading period group is
      # weighted, then we need to recalculate the overall course score too. (If
      # grading period is nil, make sure we pass true for `update_course_score`
      # so we can use a singleton job.)
      context.recompute_student_scores(
        grading_period_id: grading_period&.id,
        update_course_score: grading_period.blank? || grading_period.grading_period_group&.weighted?
      )
    end
    true
  end
  private :update_grading_period_grades

  def self.all_day_interpretation(opts = {})
    if opts[:due_at]
      if opts[:due_at] == opts[:due_at_was]
        # (comparison is modulo time zone) no real change, leave as was
        [opts[:all_day_was], opts[:all_day_date_was]]
      else
        # 'normal' case. compare due_at to fancy midnight and extract its
        # date-part
        [(opts[:due_at].strftime("%H:%M") == "23:59"), opts[:due_at].to_date]
      end
    else
      # no due at = all_day and all_day_date are irrelevant
      [false, nil]
    end
  end

  def default_values
    raise "Assignments can only be assigned to Course records" if context_type && context_type != "Course"

    infer_all_day
    self.position = position_was if will_save_change_to_position? && position.nil? # don't allow setting to nil

    if !assignment_group || (assignment_group.deleted? && !deleted?)
      ensure_assignment_group(save: false)
    end

    self.title ||= assignment_group.default_assignment_name || "Assignment"

    self.submission_types ||= "none"
    if will_save_change_to_submission_types? && ["none", "on_paper"].include?(self.submission_types)
      self.allowed_attempts = nil
    end

    %i[
      all_day
      could_be_locked
      grade_group_students_individually
      omit_from_final_grade
      hide_in_gradebook
      freeze_on_copy
      copied
      only_visible_to_overrides
      muted
    ].each { |attr| self[attr] = false if self[attr].nil? }
  end
  protected :default_values

  def ensure_assignment_group(save: true)
    return if assignment_group_id


    context.require_assignment_group
    self.assignment_group = context.assignment_groups.active.first
    if save
      GuardRail.activate(:primary) { save! }
    end
  end


  def due_date
    all_day ? all_day_date : due_at
  end

  def delete_empty_abandoned_children
    if governs_submittable? && saved_change_to_submission_types? && submission_types != "online_quiz"
      quiz&.unlink!(:assignment)
    end
  end

  def update_submissions_later
    delay_if_production.update_submissions if saved_change_to_points_possible?
  end

  def update_submissions
    @updated_submissions ||= []
    Submission.suspend_callbacks(:update_assignment, :touch_graders) do
      submissions.find_each do |submission|
        @updated_submissions << submission
        submission.save!
      end
    end
    context.clear_todo_list_cache(:admins) if context.is_a?(Course)
  end

  def update_submittable
    # If we're updating the assignment's muted status as part of posting
    # grades, don't bother doing this
    return true if !governs_submittable? || deleted? || grade_posting_in_progress

    if self.submission_types == "online_quiz" && @saved_by != :quiz
      quiz = Quizzes::Quiz.where(assignment_id: self).first || context.quizzes.build
      quiz.assignment_id = id
      quiz.title = self.title
      quiz.description = description
      quiz.due_at = due_at
      quiz.unlock_at = unlock_at
      quiz.lock_at = lock_at
      quiz.points_possible = points_possible
      quiz.assignment_group_id = assignment_group_id
      quiz.workflow_state = "created" if quiz.deleted?
      quiz.saved_by = :assignment
      quiz.workflow_state = published? ? "available" : "unpublished"
      quiz.skip_attachment_association_update = skip_attachment_association_update
      quiz.updating_user = updating_user
      quiz.save if quiz.changed?

    end
  end


  def update_grading_standard
    grading_standard&.save!
  end

  def all_context_module_tags
    all_tags = context_module_tags.to_a
    all_tags.concat(quiz.context_module_tags) if quiz?
    all_tags
  end

  def context_module_action(user, action, points = nil)
    all_context_module_tags.each { |tag| tag.context_module_action(user, action, points) }
  end

  def recalculate_module_progressions(submission_ids)
    # recalculate the module progressions now that the assignment is unmuted
    submitted_scope = Submission.having_submission.or(Submission.graded)
    student_ids = submissions.merge(submitted_scope).where(id: submission_ids).pluck(:user_id)
    return if student_ids.blank?

    tags = all_context_module_tags
    return unless tags.any?

    modules = ContextModule.where(id: tags.map(&:context_module_id)).ordered.to_a.select do |mod|
      mod.completion_requirements&.any? do |req|
        %w[min_score min_percentage].include?(req[:type]) && tags.map(&:id).include?(req[:id])
      end
    end
    return unless modules.any?

    modules.each do |mod|
      if mod.context_module_progressions.where(current: true, user_id: student_ids).update_all(current: false) > 0
        mod.delay_if_production(n_strand: ["evaluate_module_progressions", global_context_id],
                                singleton: "evaluate_module_progressions:#{mod.global_id}").evaluate_all_progressions
      end
    end
  end

  # call this to perform notifications on an Assignment that is not being saved
  # (useful when a batch of overrides associated with a new assignment have been saved)
  def do_notifications!(prior_version = nil, notify: false)
    # TODO: this will blow up if the group_category string is set on the
    # previous version, because it gets confused between the db string field
    # and the association.  one more reason to drop the db column
    prior_version ||= versions.previous(current_version.number).try(:model)
    self.notify_of_update = notify || false
    broadcast_notifications(prior_version || dup)
    remove_assignment_updated_flag
  end

  def course_broadcast_data
    context&.broadcast_data
  end

  def notify_of_update=(val)
    @assignment_changed = Canvas::Plugin.value_to_boolean(val)
  end

  def notify_of_update
    false
  end

  def remove_assignment_updated_flag
    @assignment_changed = false
    true
  end

  def points_uneditable?
    (self.submission_types == "online_quiz") # && self.quiz && (self.quiz.edited? || self.quiz.available?))
  end

  workflow do
    state :published do
      event :unpublish, transitions_to: :unpublished
    end
    state :unpublished do
      event :publish, transitions_to: :published
    end
    state :deleted
  end

  alias_method :destroy_permanently!, :destroy
  def destroy
    self.workflow_state = "deleted"
    ContentTag.delete_for(self)
    rubric_association.destroy if active_rubric_association?
    save!

    quiz.destroy if quiz && !quiz.deleted?

    refresh_course_content_participation_counts

    comment_bank_items.destroy_all

    scheduled_post&.destroy
    self
  end

  def workflow_change_refresh_content_partication_counts
    trigger_workflow_states = %w[published unpublished]
    refresh_course_content_participation_counts if trigger_workflow_states.include?(workflow_state)
  end

  def submission_types_change_refresh_content_participation_counts
    previous_submission_types = submission_types_before_last_save
    submission_types_trigger = previous_submission_types == "not_graded" || submission_types == "not_graded"
    refresh_course_content_participation_counts if submission_types_trigger
  end

  def refresh_course_content_participation_counts
    progress = context.progresses.build(tag: "refresh_content_participation_counts")
    progress.save!
    progress.process_job(
      context,
      :refresh_content_participation_counts,
      { singleton: "refresh_content_participation_counts:#{context.global_id}" }
    )
  end

  def time_zone_edited
    CGI.unescapeHTML(super || "")
  end

  def restore(from = nil)
    self.workflow_state = has_student_submissions? ? "published" : "unpublished"
    save
    quiz&.restore(:assignment) unless from == :quiz
    comment_bank_items.where(workflow_state: "deleted").update_all(workflow_state: "active")
  end

  def participants_with_overridden_due_at
    Assignment.participants_with_overridden_due_at([self])
  end

  def self.participants_with_overridden_due_at(assignments)
    overridden_users = []

    AssignmentOverride.active.overriding_due_at.where(assignment_id: assignments).each do |o|
      overridden_users.concat(o.applies_to_students)
    end

    overridden_users.uniq!
    overridden_users
  end

  def students_with_visibility(scope = nil, user_ids = nil, include_concluded: true)
    scope ||= context.all_students.where("enrollments.workflow_state NOT IN ('inactive', 'rejected')")
    return scope unless differentiated_assignments_applies?

    context.shard.activate do
      scope.able_to_see_assignment_in_course_with_da(id, context.id, user_ids, include_concluded:)
    end
  end

  def process_if_quiz
    if self.submission_types == "online_quiz"
      self.points_possible = quiz.points_possible if quiz&.available?
      copy_attrs = %w[due_at lock_at unlock_at]
      if quiz && @saved_by != :quiz &&
         copy_attrs.any? { |attr| changes[attr] }
        copy_attrs.each { |attr| quiz.send :"#{attr}=", send(attr) }
        quiz.saved_by = :assignment
        quiz.save
      end
    end
  end
  protected :process_if_quiz

  delegate :grading_scheme, to: :grading_standard_or_default

  def infer_grading_type
    self.grading_type = nil if grading_type.blank?
    self.grading_type ||= "points"
  end

  def score_to_grade_percent(score = 0.0)
    if points_possible && points_possible > 0
      result = score.to_f / points_possible
      (result * 100.0).round(2)
    else
      # there's not really any reasonable value we can set here -- if the
      # assignment is worth no points, any percentage is as valid as any other.
      score.to_f
    end
  end

  def grading_standard_or_default
    grading_standard ||
      # use the course's custom grading standard before using defaults
      context.grading_standard ||
      context.default_grading_standard ||
      GradingStandard.default_instance
  end

  def score_to_grade(score = 0.0, given_grade = nil, force_letter_grade: false)
    result = score.to_f
    case force_letter_grade ? "letter_grade" : self.grading_type
    when "percent"
      result = "#{round_if_whole(score_to_grade_percent(score))}%"
    when "pass_fail"
      passed = if points_possible && points_possible > 0
                 score.to_f > 0
               elsif given_grade
                 given_grade == "complete" || given_grade == "pass"
               end
      result = passed ? "complete" : "incomplete"
    when "letter_grade", "gpa_scale"
      if points_possible.to_f > 0.0
        score = BigDecimal(score.to_s.presence || "0.0") / BigDecimal(points_possible.to_s)
        result = grading_standard_or_default.score_to_grade((score * 100).to_f)
      elsif given_grade
        # this block is hit when a zero pointed assignment has been graded
        result = if force_letter_grade
                   if score == 0
                     "complete"
                   elsif score < 0
                     grading_standard_or_default.matching_scheme_key(given_grade) || given_grade
                   else
                     # show a perfect grade when positive / 0
                     grading_standard_or_default.score_to_grade(100)
                   end
                 else
                   # the score for a zero-point letter_grade assignment could be considered
                   # to be *any* grade, so look at what the current given grade is
                   # instead of trying to calculate it
                   grading_standard_or_default.matching_scheme_key(given_grade) || given_grade
                 end
      else
        # there's not really any reasonable value we can set here -- if the
        # assignment is worth no points, and the grader didn't enter an
        # explicit letter grade, any letter grade is as valid as any other.
        result = grading_standard_or_default.score_to_grade(score.to_f)
      end
    end
    round_if_whole(result).to_s
  end

  def interpret_grade(grade, prefer_points_over_scheme: false)
    case grade.to_s
    when /^[+-]?\d*\.?\d+%$/
      # interpret as a percentage
      percentage = grade.to_f / BigDecimal("100.0")
      points_possible.to_f * percentage
    when /^[+-]?\d*\.?\d+$/
      if !prefer_points_over_scheme && uses_grading_standard && (standard_based_score = grading_standard_or_default.grade_to_score(grade))
        (points_possible || 0.0) * standard_based_score / 100.0
      else
        grade.to_f
      end
    when "pass", "complete"
      points_possible.to_f
    when "fail", "incomplete"
      0.0
    else
      # try to treat it as a letter grade
      if uses_grading_standard && (standard_based_score = grading_standard_or_default.grade_to_score(grade))
        ((points_possible || 0.0).to_d * standard_based_score.to_d / BigDecimal("100.0")).to_f
      else
        nil
      end
    end
  end

  def grade_to_score(grade = nil, prefer_points_over_scheme: false)
    return nil if grade.blank?

    parsed_grade = interpret_grade(grade, prefer_points_over_scheme:)
    case self.grading_type
    when *POINTED_GRADING_TYPES
      score = parsed_grade
    when "pass_fail"
      # only allow full points or no points for pass_fail assignments
      score = case parsed_grade.to_f
              when points_possible
                points_possible
              when 0.0
                0.0
              else
                nil
              end
    when "not_graded"
      score = nil
    else
      raise "oops, we need to interpret a new grading_type. get coding."
    end
    score
  end

  def uses_grading_standard
    ["letter_grade", "gpa_scale"].include? grading_type
  end

  def infer_times
    # set the time to 11:59 pm in the creator's time zone, if none given
    self.due_at = CanvasTime.fancy_midnight(due_at) if will_save_change_to_due_at?
    self.lock_at = CanvasTime.fancy_midnight(lock_at) if will_save_change_to_lock_at?
  end

  def infer_all_day(tz = nil)
    # make the comparison to "fancy midnight" and the date-part extraction in
    # the time zone that was active during editing
    time_zone = tz || ((edited = time_zone_edited) && ActiveSupport::TimeZone.new(edited)) || Time.zone
    self.all_day, self.all_day_date = Assignment.all_day_interpretation(
      due_at: due_at&.in_time_zone(time_zone),
      due_at_was:,
      all_day_was:,
      all_day_date_was:
    )
  end

  def start_at
    due_at
  end

  def end_at
    due_at
  end

  def direct_link
    "http://#{HostUrl.context_host(context)}/#{context_url_prefix}/assignments/#{id}"
  end

  def context_prefix
    context_url_prefix
  end

  def include_description?(user, lock_info = nil)
    return false unless user

    lock_info = locked_for?(user, check_policies: true) if lock_info.nil?
    !lock_info || (lock_info[:can_view] && !lock_info[:context_module])
  end

  def all_day
    super || (new_record? && !!due_at && (due_at.strftime("%H:%M") == "23:59" || due_at.strftime("%H:%M") == "00:00"))
  end

  def self.preload_context_module_tags(assignments, include_context_modules: false)
    module_tags_include =
      if include_context_modules
        { context_module_tags: :context_module }
      else
        :context_module_tags
      end

    ActiveRecord::Associations.preload(assignments, [
                                         module_tags_include,
                                         { quiz: :context_module_tags }
                                       ])
  end

  def touch_on_unlock_if_necessary
    if unlock_at && Time.zone.now < unlock_at && 1.hour.from_now > unlock_at
      GuardRail.activate(:primary) do
        # Because of assignemnt overrides, an assignment can have the same global id but
        # a different unlock_at time, so include that in the singleton key so that different
        # unlock_at times are properly handled.
        singleton = "touch_on_unlock_assignment_#{global_id}_#{unlock_at}"
        delay(run_at: unlock_at, singleton:).touch_assignment_and_submittable
      end
    end
  end

  def touch_assignment_and_submittable
    touch
    submittable_object&.touch
  end

  def low_level_locked_for?(user, opts = {})
    return false if opts[:check_policies] && context.grants_right?(user, :read_as_admin)

    RequestCache.cache(locked_request_cache_key(user)) do
      locked = false
      assignment_for_user = overridden_for(user)
      if assignment_for_user.unlock_at && assignment_for_user.unlock_at > Time.zone.now
        locked = { object: assignment_for_user, unlock_at: assignment_for_user.unlock_at }
      elsif could_be_locked && (item = locked_by_module_item?(user, opts))
        locked = { object: self, module: item.context_module }
      elsif assignment_for_user.lock_at && assignment_for_user.lock_at < Time.zone.now
        locked = { object: assignment_for_user, lock_at: assignment_for_user.lock_at, can_view: true }
      elsif quiz?
        locked = quiz.low_level_locked_for?(user, opts.merge(skip_assignment: true)) || false
      end
      assignment_for_user.touch_on_unlock_if_necessary
      locked
    end
  end

  def submission_types_array
    (self.submission_types || "").split(",")
  end

  def submittable_type?
    submission_types && ![
      "",
      "none",
      "not_graded",
      "online_quiz"
    ].include?(self.submission_types)
  end

  def submittable_object
    quiz if submission_types == "online_quiz"

  end

  def graded_count
    return self["graded_count"].to_i if has_attribute?("graded_count")

    RequestCache.cache("graded_count", self) do
      Rails.cache.fetch(["graded_count", self].cache_key) do
        submissions.graded.in_workflow_state("graded").count
      end
    end
  end

  def submitted?(user: nil, submission: nil)
    submission = submissions.find_by(user:) if submission.nil? && user.present?
    submission.present? && (non_digital_submission? || submission.has_submission?)
  end

  def has_submitted_submissions?
    return @has_submitted_submissions unless @has_submitted_submissions.nil?

    submitted_count > 0
  end
  attr_writer :has_submitted_submissions

  def submitted_count
    return self["submitted_count"].to_i if has_attribute?("submitted_count")

    Rails.cache.fetch(["submitted_count", self].cache_key) do
      submissions.having_submission.count
    end
  end

  set_policy do
    given { |user, session| context.grants_right?(user, session, :read) && published? }
    can :read and can :read_own_submission

    given do |user, session|
      submittable_type? &&
        context.grants_right?(user, session, :participate_as_student) &&
        !locked_for?(user) &&
        visible_to_user?(user) &&
        !excused_for?(user) &&
        enrollment_active_for_assignment?(user)
    end
    can :submit

    given do |user, session|
      (submittable_type? || %w[online_quiz none not_graded].include?(submission_types)) &&
        context.grants_right?(user, session, :participate_as_student) &&
        visible_to_user?(user) &&
        !course.account.limited_access_for_user?(user)
    end
    can :attach_submission_comment_files

    given { |user, session| can_read_assignment?(user, session) }
    can :read

    given { |user, session| context.grants_right?(user, session, :manage_grades) }
    can :grade and
      can :attach_submission_comment_files and
      can :manage_files_add and
      can :manage_files_edit and
      can :manage_files_delete

    given { |user, session| context.grants_right?(user, session, :set_grading_scheme) }
    can :set_grading_scheme

    given do |user, session|
      context.grants_right?(user, session, :manage_assignments_add)
    end
    can :create and can :read

    given { |user, session| user_can_update?(user, session) }
    can :update

    given do |user, session|
      context.grants_right?(user, session, :manage_assignments_delete) &&
        (context.account_membership_allows(user) || !in_closed_grading_period?)
    end
    can :delete

    given do |user, session|
      next false unless user

      context.grants_right?(user, session, :manage_assignments_edit)
    end
    can :manage_assign_to
  end

  def can_read_assignment?(user, session = nil)
    read_assignment = context.grants_right?(user, session, :read)
    read_course_content = context.is_a?(Course) ? (context.grants_right?(user, session, :read_course_content) || read_assignment) : true
    return true if unpublished? && context.grants_right?(user, session, :view_unpublished_items) && read_course_content

    published? && read_assignment
  end

  def user_can_update?(user, session = nil)
    context.grants_right?(user, session, :manage_assignments_edit)

  end

  def can_manage_rubrics?(user, session = nil)
    grants_right?(user, session, :update)
  end

  def user_can_read_grades?(user, session = nil)
    RequestCache.cache("user_can_read_grades", self, user, session) do
      context.grants_right?(user, session, :view_all_grades) ||
        (published? && context.grants_right?(user, session, :manage_grades))
    end
  end

  def filter_attributes_for_user(hash, user, session)
    if (lock_info = locked_for?(user, check_policies: true))
      hash.delete("description") unless include_description?(user, lock_info)
      hash["lock_info"] = lock_info
    end
  end

  def participants(opts = {})
    return context.participants(opts) unless differentiated_assignments_applies?

    participants_with_visibility(opts)
  end

  def participants_with_visibility(opts = {})
    users = context.participating_admins

    student_scope = students_with_visibility(context.participating_students_by_date, include_concluded: false)
    student_scope = student_scope.where.not(id: opts[:excluded_user_ids]) if opts[:excluded_user_ids]
    applicable_students = student_scope.to_a
    users += applicable_students

    users.uniq
  end

  def title_with_id
    "#{title} (#{id})"
  end

  def title_slug
    CanvasTextHelper.truncate_text(title, ellipsis: "")
  end

  def self.title_and_id(str)
    if str =~ /\A(.*)\s\((\d+)\)\z/
      [$1.strip, $2]
    else
      [str, nil]
    end
  end

  def group_students(student)
    group = group_category.group_for(student) if has_group_category?
    students = if group
                 group.users
                      .joins(:enrollments)
                      .where(enrollments: { course_id: context })
                      .merge(Course.instance_exec(&Course.reflections["admin_visible_student_enrollments"].scope).only(:where))
                      .order("users.id") # this helps with preventing deadlock with other things that touch lots of users
                      .distinct
                      .to_a
               else
                 [student]
               end

    [group, students]
  end

  def multiple_module_actions(student_ids, action, points = nil)
    students = context.students.where(id: student_ids)
    students.each do |user|
      context_module_action(user, action, points)
    end
  end

  def assigned?(user)
    if association(:submissions).loaded?
      submissions.any? { |sub| sub.user_id == user.id }
    else
      submissions.where(user:).exists?
    end
  end

  def submission_for_student(user)
    submission_for_student_id(user.id)
  end

  def submission_for_student_id(user_id)
    all_submissions.where(user_id:).first_or_initialize
  end

  def compute_grade_and_score(grade, score, prefer_points_over_scheme: false)
    grade = nil if grade == ""

    if grade
      score = grade_to_score(grade, prefer_points_over_scheme:)
    end
    if score
      grade = score_to_grade(score, grade)
    end
    [grade, score]
  end

  def grade_student(original_student, opts = {})
    raise ::Assignment::GradeError, "Student is required" unless original_student
    unless context.includes_user?(original_student, context.admin_visible_student_enrollments) # allows inactive users to be graded
      raise ::Assignment::GradeError, "Student must be enrolled in the course as a student to be graded"
    end
    raise ::Assignment::GradeError, "Grader must be enrolled as a course admin" if opts[:grader] && !context.grants_right?(opts[:grader], :manage_grades)

    opts[:excused] = Canvas::Plugin.value_to_boolean(opts.delete(:excuse)) if opts.key? :excuse
    raise ::Assignment::GradeError, "Cannot simultaneously grade and excuse an assignment" if opts[:excused] && (opts[:grade] || opts[:score])

    revision = opts.delete(:grading_revision)
    if revision
      submission = find_or_create_submission(original_student)
      return submission.with_grading_revision(revision) do
        opts[:async_grade_group] = false
        apply_student_grade(original_student, opts)
      end
    end

    apply_student_grade(original_student, opts)
  end

  def apply_student_grade(original_student, opts)
    opts.delete(:id)
    group, students = group_students(original_student)
    async_grade_students = []
    grade_group_students = !(grade_group_students_individually || opts[:excused])
    if group && grade_group_students && opts[:async_grade_group]
      students, async_grade_students = students.partition { |student| student == original_student }
    end

    if grade_group_students
      graded_submissions = grade_students_in_group(students, group, original_student, opts)

      if group && async_grade_students.any?
        delay(
          priority: Delayed::HIGH_PRIORITY,
          strand: "AsyncGradeGroup:#{global_id}:#{group.global_id}"
        ).grade_students_in_group_by_ids(async_grade_students.pluck(:id), group, original_student, opts)
      end
    else
      submission = find_or_create_submission(original_student, skip_grader_check: opts[:skip_grader_check])
      submission.skip_grader_check = true if opts[:skip_grader_check]
      graded_submissions = [save_grade_to_submission(submission, original_student, group, opts)]
    end

    graded_submissions.compact
  end
  private :apply_student_grade

  # exists to avoid the N+1 query problem that occurs while reconstituting
  # students when grade_students_in_group is called in a delayed job
  def grade_students_in_group_by_ids(student_ids, group, original_student, opts)
    return unless group.present?

    students = group.users.where(id: student_ids)
    grade_students_in_group(students, group, original_student, opts)
  end

  def grade_students_in_group(students, group, original_student, opts)
    graded_submissions = []
    ActiveRecord::Base.transaction do
      find_or_create_submissions(students, Submission.preload(:grading_period, :stream_item)) do |submission|
        submission.skip_grader_check = true if opts[:skip_grader_check]
        graded_submissions << save_grade_to_submission(submission, original_student, group, opts)
      end
    end
    graded_submissions
  end

  def are_previous_versions_graded(submission)
    submission.versions.each do |versions|
      if versions.model.grade.present?
        return true
      end
    end
    false
  end

  def save_grade_to_submission(submission, original_student, group, opts)
    unless submission.grader_can_grade?
      error_details = submission.grading_error_message
      raise ::Assignment::GradeError.new("Cannot grade this submission at this time: #{error_details}", :forbidden)
    end

    submission.skip_grade_calc = opts[:skip_grade_calc]

    previously_graded = submission.grade.present? || submission.excused? || are_previous_versions_graded(submission)
    return if previously_graded && opts[:dont_overwrite_grade]
    return if submission.user != original_student && submission.excused?

    grader = opts[:grader]
    grade, score = compute_grade_and_score(opts[:grade], opts[:score], prefer_points_over_scheme: opts[:prefer_points_over_scheme])

    submission.attributes = opts.slice(:submission_type, :url, :body)

    submission.grader = grader
    submission.excused = opts[:excused] && score.blank?
    submission.grader_id = opts[:grader_id] if opts.key?(:grader_id)
    submission.grade = grade
    submission.graded_anonymously = opts[:graded_anonymously] if opts.key?(:graded_anonymously)
    submission.score = score

    changed_attributes = submission.changed_attributes
    # only mark excused changed if it was a changed attributes and did not go from nil -> false
    excused_changed = changed_attributes.key?(:excused) && !(changed_attributes[:excused].nil? && opts[:excused] == false)
    score_changed = changed_attributes.key?(:score)

    # return submission if excused did not change and score did not change
    if opts[:return_if_score_unchanged] && !excused_changed && !score_changed
      submission.score_unchanged = true
      return submission
    end

    if score.present? || submission.excused?
      submission.grade_matches_current_submission = true
      submission.regraded = true
      submission.graded_at = Time.zone.now
      submission.posted_at = submission.graded_at unless submission.posted_at.present? || post_manually?
    end

    if score.nil? && !submission.attempt?
      submission.workflow_state = "unsubmitted"
    end

    if (submission.score_changed? ||
        submission.grade_matches_current_submission) &&
       ((submission.score && submission.grade) || submission.excused?)
      submission.workflow_state = "graded"
    end
    submission.group = group
    submission.grade_posting_in_progress = opts.fetch(:grade_posting_in_progress, false)
    submission.grading_revision = SecureRandom.hex(16)
    previously_graded ? submission.with_versioning(explicit: true) { submission.save! } : submission.save!

    submission
  end
  private :save_grade_to_submission

  def find_or_create_submission(user, skip_grader_check: false)
    s = all_submissions.find_by(user:)

    unless s
      s = submissions.build
      user.is_a?(User) ? s.user = user : s.user_id = user
      s.skip_grader_check = true if skip_grader_check

      s.shard.activate do
        s.insert(on_conflict: -> { find_or_create_submission(user, skip_grader_check:) })
      end
    end

    s
  end

  def find_or_create_submissions(students, relation = nil)
    submissions = all_submissions.where(user_id: students)
    submissions = submissions.merge(relation) if relation
    submissions_hash = submissions.to_a.index_by(&:user_id)
    submissions = []
    students.each do |student|
      submission = submissions_hash[student.id]
      if submission
        submission.assignment = self
        submission.user = student
        yield submission if block_given?
      else
        begin
          transaction(requires_new: true) do
            submission = self.submissions.build(user: student)
            submission.assignment = self
            yield submission if block_given?
            submission.without_versioning(&:save) if submission.changed?
          end
        rescue ActiveRecord::RecordNotUnique
          submission = all_submissions.where(user_id: student).first
          raise unless submission

          submission.assignment = self
          submission.user = student
          yield submission if block_given?
        end
      end
      submissions << submission
    end
    submissions
  end

  def find_asset_for_assessment(association, user_or_user_id)
    user = user_or_user_id.is_a?(User) ? user_or_user_id : context.users.where(id: user_or_user_id).first
    if association.purpose == "grading"
      if user
        sub = find_or_create_submission(user)
        [sub, user]
      else
        [nil, nil]
      end
    else
      [self, user]
    end
  end

  def update_submission_runner(original_student, opts = {})
    raise "Student Required" unless original_student

    group, students = group_students(original_student)
    opts[:author] ||= opts[:commenter] || (opts[:user_id].present? && User.find_by(id: opts[:user_id]))
    res = {
      comments: [],
      submissions: []
    }

    if opts[:comment] && Canvas::Plugin.value_to_boolean(opts[:group_comment])
      uuid = CanvasSlug.generate_securish_uuid
      find_or_create_submissions(students) do |submission|
        res[:comments] << save_comment_to_submission(submission, group, opts, uuid)
        res[:submissions] << submission
      end
    else
      submission = find_or_create_submission(original_student)
      res[:comments] << save_comment_to_submission(submission, group, opts)
      res[:submissions] << submission
    end

    res
  end
  private :update_submission_runner

  def add_submission_comment(original_student, opts = {})
    comments = update_submission_runner(original_student, opts)[:comments]
    comments.compact # Possible no comments were added depending on opts
  end

  # Update at this point is solely used for commenting on the submission
  def update_submission(original_student, opts = {})
    update_submission_runner(original_student, opts)[:submissions]
  end

  def save_comment_to_submission(submission, group, opts, uuid = nil)
    # Only teachers (those who can manage grades) can have hidden comments
    unless opts.key?(:hidden)
      opts[:hidden] = submission.hide_grade_from_student? && context.grants_right?(opts[:author], :manage_grades)
    end
    submission.group = group
    submission.save! if submission.changed?
    opts[:group_comment_id] = uuid if group && uuid
    comment = submission.add_comment(opts)
    submission.reload
    comment
  end
  private :save_comment_to_submission

  SUBMIT_HOMEWORK_ATTRS = %w[
    body url submission_type media_comment_id media_comment_type submitted_at
  ].freeze
  ALLOWABLE_SUBMIT_HOMEWORK_OPTS = (SUBMIT_HOMEWORK_ATTRS +
                                    %w[comment group_comment attachments require_submission_type_is_valid student_id]).to_set

  def submit_homework(original_student, opts = {})
    raise "Student Required" unless original_student

    should_add_proxy = false

    if opts[:proxied_student]
      current_user = original_student
      original_student = opts[:proxied_student]
      should_add_proxy = true
    end

    if opts[:submission_type] == "student_annotation"
      raise "Invalid Attachment" if opts[:annotatable_attachment_id].blank?
      raise "Invalid submission type" unless annotated_document?
      # Prevent the case where a user clicks Submit on a stale tab, expecting
      # to submit one set of work, only for another set to be submitted
      # instead.
      raise "Invalid Attachment" if opts[:annotatable_attachment_id].to_i != annotatable_attachment_id
    end

    # Only allow a few fields to be submitted.  Cannot submit the grade of a
    # homework assignment, for instance.
    opts.each_key do |k|
      opts.delete(k) unless ALLOWABLE_SUBMIT_HOMEWORK_OPTS.include?(k.to_s)
    end

    comment = opts.delete(:comment)
    group_comment = opts.delete(:group_comment)
    group, students = group_students(original_student)
    homeworks = []
    primary_homework = nil

    homework_attributes = submission_attributes(opts, group)
    homework_submitted_at = opts[:submitted_at] || Time.zone.now

    submissions = find_or_create_submissions(students, Submission.preload(:grading_period)).sort_by(&:id)

    transaction do
      submissions.each do |homework|
        homework.require_submission_type_is_valid = opts[:require_submission_type_is_valid].present?

        # clear out attributes from prior submissions
        if opts[:submission_type].present?
          SUBMIT_HOMEWORK_ATTRS.each { |attr| homework[attr] = nil }
          homework.attachment_ids = nil
          homework.late_policy_status = nil
          homework.seconds_late_override = nil
          homework.proxy_submitter_id = nil
        end

        student_id = homework.user.global_id
        is_primary_student = student_id == original_student.global_id
        homework.grade_matches_current_submission = homework.score ? false : true
        homework.attributes = homework_attributes
        homework.submitted_at = homework_submitted_at
        homework.proxy_submitter = current_user if should_add_proxy
        homework.real_submitter = original_student if group.present?

        if annotated_document?
          annotation_context = homework.annotation_context(draft: true)
        end

        homework.with_versioning(explicit: true) do
          if group
            Submission.suspend_callbacks(:delete_submission_drafts!) do
              is_primary_student ? homework.broadcast_group_submission : homework.save_without_broadcasting!
            end
          else
            homework.saving_user = original_student
            homework.save!
            annotation_context.presence&.update!(submission_attempt: homework.attempt)
          end
        end
        homeworks << homework
        primary_homework = homework if is_primary_student
      end
    end
    AttachmentAssociation.copy_associations(primary_homework, homeworks.excluding(primary_homework))
    homeworks.each do |homework|
      context_module_action(homework.student, homework.workflow_state.to_sym)
      next unless comment && (group_comment || homework == primary_homework)

      hash = { comment:, author: original_student }
      hash[:group_comment_id] = CanvasSlug.generate_securish_uuid if group_comment && group
      homework.add_comment(hash)
    end
    touch_context
    primary_homework
  end

  def submission_attributes(opts, group)
    submitted = case opts[:submission_type]
                when "online_text_entry"
                  opts[:body].present?
                when "online_url"
                  opts[:url].present?
                when "online_upload"
                  !opts[:attachments].empty?
                else
                  true
                end

    opts.merge({
                 attachment: nil,
                 processed: false,
                 workflow_state: submitted ? "submitted" : "unsubmitted",
                 group:
               })
  end

  def submissions_downloaded?
    submissions_downloads && submissions_downloads > 0
  end

  def serializable_hash(opts = {})
    super(opts.reverse_merge include_root: true)
  end

  def as_json(options = {})
    json = super
    return json unless json

    if json["assignment"]
      # remove anything coming automatically from deprecated db column
      json["assignment"].delete("group_category")
      if group_category
        # put back version from association
        json["assignment"]["group_category"] = group_category.name
      end

      if json.dig("assignment", "rubric_association") && !active_rubric_association?
        json["assignment"].delete("rubric_association")
      end
    end

    if json["rubric_association"] && !active_rubric_association?
      json.delete("rubric_association")
    end

    json
  end

  def sections_with_visibility(user)
    return context.active_course_sections unless differentiated_assignments_applies?

    visible_student_ids = visible_students_for_speed_grader(user:).map(&:id)
    context.active_course_sections.joins(:student_enrollments)
           .where(enrollments: { user_id: visible_student_ids, type: "StudentEnrollment" }).distinct.reorder("name")
  end

  # quiz submission versions are too expensive to de-serialize so we have to
  # cap the number we will do
  def too_many_qs_versions?(student_submissions)
    qs_ids = student_submissions.filter_map(&:quiz_submission_id)
    return false if qs_ids.empty?

    Version.shard(shard).from(Version
        .where(versionable_type: "Quizzes::QuizSubmission", versionable_id: qs_ids)
        .limit(QUIZ_SUBMISSION_VERSIONS_LIMIT)).count >= QUIZ_SUBMISSION_VERSIONS_LIMIT
  end

  # :including quiz submission versions won't work for records in the
  # database before namespace changes. This does a bulk pre-query to prevent
  # n+1 queries. replace this with an :include again after namespaced
  # polymorphic data is migrated
  def quiz_submission_versions(student_submissions, too_many_qs_versions)
    submissions_with_qs = student_submissions.select do |sub|
      quiz && sub.quiz_submission && !too_many_qs_versions
    end
    qs_versions = Version.where(versionable_type: "Quizzes::QuizSubmission",
                                versionable_id: submissions_with_qs.map(&:quiz_submission))
                         .order(:number)

    qs_versions.each_with_object({}) do |version, hash|
      hash[version.versionable_id] ||= []
      hash[version.versionable_id] << version
    end
  end

  def display_avatars?
    context.root_account.service_enabled?(:avatars) && !grade_as_group?
  end

  def grade_as_group?
    has_group_category? && !grade_group_students_individually?
  end

  # for group assignments, returns a single "student" for each
  # group's submission.  the students name will be changed to the group's
  # name.  for non-group assignments this just returns all visible users
  def representatives(user:, includes: [:inactive], group_id: nil, section_id: nil, ignore_student_visibility: false, include_others: false, &block)
    return visible_students_for_speed_grader(user:, includes:, group_id:, section_id:, ignore_student_visibility:) unless grade_as_group?

    submissions = self.submissions.to_a
    user_ids_with_submissions = submissions.select(&:has_submission?).to_set(&:user_id)
    # this only includes users with a submission who are unexcused
    user_ids_who_arent_excused = submissions.reject(&:excused?).to_set(&:user_id)

    enrollment_state =
      context.all_accepted_student_enrollments.pluck(:user_id, :workflow_state).to_h

    # prefer active over inactive, inactive over everything else
    enrollment_priority = { "active" => 1, "inactive" => 2 }
    enrollment_priority.default = 100

    visible_student_ids = visible_students_for_speed_grader(user:, includes:, ignore_student_visibility:).to_set(&:id)

    reps_and_others = groups_and_ungrouped(user, includes:).filter_map do |group_name, group_info|
      group_students = group_info[:users]
      visible_group_students = group_students.select { |u| visible_student_ids.include?(u.id) }

      candidate_students = visible_group_students.select { |u| user_ids_who_arent_excused.include?(u.id) }
      candidate_students = visible_group_students if candidate_students.empty?
      candidate_students.sort_by! { |s| [enrollment_priority[enrollment_state[s.id]], s.sortable_name, s.id] }

      representative = candidate_students.detect { |u| user_ids_with_submissions.include?(u.id) }
      representative ||= candidate_students.first
      others = visible_group_students - [representative]
      next unless representative

      representative.readonly!
      representative.name = group_name
      representative.sortable_name = group_info[:sortable_name]
      representative.short_name = group_name

      [representative, others]
    end

    sorted_reps_with_others =
      Canvas::ICU.collate_by(reps_and_others) { |rep, _| rep.sortable_name }
    if block
      sorted_reps_with_others.each(&block)
    end

    if include_others
      sorted_reps_with_others
    else
      sorted_reps_with_others.map(&:first)
    end
  end

  def groups_and_ungrouped(user, includes: [])
    groups_and_users = group_category
                       .groups.active.preload(:users)
                       .map { |g| [g.name, { sortable_name: g.name, users: g.users }] }
    users_in_group = groups_and_users.flat_map { |_, group_info| group_info[:users] }
    groupless_users = visible_students_for_speed_grader(user:, includes:) - users_in_group
    phony_groups = groupless_users.map do |u|
      sortable_name = users_in_group.empty? ? u.sortable_name : u.name
      [u.name, { sortable_name:, users: [u] }]
    end
    groups_and_users + phony_groups
  end
  private :groups_and_ungrouped

  # using this method instead of students_with_visibility so we
  # can add the includes and students_visible_to/participating_students scopes.
  # group_id and section_id filters may optionally be supplied.
  def visible_students_for_speed_grader(user:, includes: [:inactive], group_id: nil, section_id: nil, ignore_student_visibility: false)
    @visible_students_for_speed_grader ||= {}
    @visible_students_for_speed_grader[[user.global_id, includes, group_id]] ||= begin
      student_scope = if user.present?
                        context.students_visible_to(user, include: includes)
                      else
                        context.participating_students
                      end

      student_scope = if ignore_student_visibility
                        student_scope.where(id: assigned_students)
                      else
                        students_with_visibility(student_scope)
                      end

      students = student_scope.order_by_sortable_name.distinct

      if group_id.present?
        # group_memberships only contain collaborative groups, so we need to
        # also include differentiation tags that are not collaborative groups.
        students = students.joins("INNER JOIN #{GroupMembership.quoted_table_name} ON group_memberships.user_id = users.id")
                           .where(group_memberships: { group_id:, workflow_state: :accepted })
      end

      if section_id.present?
        students = students.joins(:enrollments)
                           .where(enrollments: { course_section_id: section_id, workflow_state: includes + [:active] })
      end
      students.to_a
    end
  end
  private :visible_students_for_speed_grader

  def visible_rubric_assessments_for(user)
    return [] unless user && active_rubric_association?

    scope = rubric_association.rubric_assessments.for_submissions.preload(:assessor)
    unless rubric_association.grants_any_right?(user, :manage, :view_rubric_assessments)
      scope = scope.where(assessor_id: user.id)
    end
    scope.to_a.sort_by { |a| [(a.assessment_type == "grading") ? CanvasSort::First : CanvasSort::Last, Canvas::ICU.collation_key(a.assessor_name)] }
  end

  # Takes a zipped file full of assignment comments/annotated assignments
  # and generates comments on each assignment's submission.  Quietly
  # ignore (for now) files that don't make sense to us.  The convention
  # for file naming (how we're sending it down to the teacher) is
  # last_name_first_name_user_id_attachment_id.
  # extension
  def generate_comments_from_files_later(attachment_data, user, attachment_id = nil)
    progress = Progress.create!(context: self, tag: "submissions_reupload") do |p|
      p.user = user
    end

    if attachment_id.present?
      attachment = user.attachments.find_by(id: attachment_id)
    end

    attachment ||= user.attachments.create!(attachment_data)
    progress.process_job(self, :generate_comments_from_files, {}, attachment, user, progress)
    progress
  end

  def generate_comments_from_files(_, attachment, commenter, progress)
    file = attachment.open
    zip_extractor = ZipExtractor.new(file.path)
    # Creates a list of hashes, each one with a :user, :filename, and :submission entry.
    @ignored_files = []

    assignment_student_group_names = active_groups.pluck(:name).map { |group_name| sanitize_user_name(group_name) }

    file_map = zip_extractor.unzip_files.filter_map { |f| infer_comment_context_from_filename(f, assignment_student_group_names) }
    files_for_user = file_map.group_by { |f| f[:user] }

    comments = []

    files_for_user.each do |user, files|
      attachments = files.map do |g|
        FileInContext.attach(self, g[:filename], display_name: g[:display_name])
      end

      comment_attr = {
        comment: t(:comment_from_files, { one: "See attached file", other: "See attached files" }, count: files.size),
        author: commenter,
        attachments:,
      }

      group, students = group_students(user)
      comment_attr[:group_comment_id] = CanvasSlug.generate_securish_uuid if group

      find_or_create_submissions(students).each do |submission|
        hidden = submission.hide_grade_from_student?
        comments.push(submission.add_comment(comment_attr.merge(hidden:)))
      end
    end

    results = { comments: [], ignored_files: @ignored_files }

    comments.each do |comment|
      attachments = comment.attachments.map do |comment_attachment|
        {
          display_name: comment_attachment.display_name,
          filename: comment_attachment.filename,
          id: comment_attachment.id
        }
      end

      comment_submission = comment.submission
      submission = {
        user_id: comment_submission.user_id,
        user_name: comment_submission.user.name,
        anonymous_id: comment_submission.anonymous_id
      }

      results[:comments].push({
                                attachments:,
                                id: comment.id,
                                submission:
                              })
    end

    progress.set_results(results)
    attachment.destroy!
    zip_extractor.remove_extracted_files!
  end

  def submission_reupload_progress
    Progress.where(context_type: "Assignment", context_id: self, tag: "submissions_reupload").last
  end

  def has_group_category?
    group_category_id.present?
  end

  def has_groups?
    has_group_category? && Group.active.where(group_category_id:).exists?
  end

  scope :include_submitted_count, lambda {
                                    select(
                                      "assignments.*, (SELECT COUNT(*) FROM #{Submission.quoted_table_name}
    WHERE assignments.id = submissions.assignment_id
    AND submissions.submission_type IS NOT NULL
    AND submissions.workflow_state <> 'deleted') AS submitted_count"
                                    )
                                  }

  scope :include_graded_count, lambda {
                                 select(
                                   "assignments.*, (SELECT COUNT(*) FROM #{Submission.quoted_table_name}
    WHERE assignments.id = submissions.assignment_id
    AND submissions.grade IS NOT NULL
    AND submissions.workflow_state <> 'deleted') AS graded_count"
                                 )
                               }

  scope :include_submittables, -> { preload(:quiz) }

  scope :submittable, -> { where.not(submission_types: [nil, *OFFLINE_SUBMISSION_TYPES]) }
  scope :no_submittables, -> { where.not(submission_types: SUBMITTABLE_TYPES) }

  scope :with_submissions, -> { preload(:submissions) }

  scope :not_hidden_in_gradebook, -> { where(hide_in_gradebook: false) }

  scope :with_submissions_for_user, lambda { |user|
    joins(:submissions).where(submissions: { user_id: user })
  }

  scope :starting_with_title, lambda { |title|
    where("title ILIKE ?", "#{title}%")
  }

  scope :having_submissions_for_user, lambda { |user|
    with_submissions_for_user(user).merge(Submission.having_submission)
  }

  scope :by_assignment_group_id, lambda { |group_id|
    where(assignment_group_id: group_id.to_s)
  }

  scope :without_suppressed_assignments, -> { where(suppress_assignment: false) }

  # assignments only ever belong to courses, so we can reduce this to just IDs to simplify the db query
  scope :for_context_codes, lambda { |codes|
    ids = codes.filter_map do |code|
      type, id = parse_asset_string(code)
      next unless type == "Course"

      id
    end
    next none if ids.empty?

    for_course(ids)
  }
  scope :for_course, ->(course_id) { where(context_type: "Course", context_id: course_id) }
  scope :for_group_category, ->(group_category_id) { where(group_category_id:) }

  scope :visible_to_students_in_course_with_da, lambda { |user_ids, course_ids, assignment_ids = nil, include_concluded = true|
    visible_assignment_ids = AssignmentVisibility::AssignmentVisibilityService.assignments_visible_to_students(user_ids:, course_ids:, assignment_ids:, include_concluded:).map(&:assignment_id)

    if visible_assignment_ids.any?
      where(id: visible_assignment_ids)
    else
      none # Return no records if no assignment IDs are visible
    end
  }

  # course_ids should be courses that restrict visibility based on overrides
  # ie: courses with differentiated assignments on or in which the user is not a teacher
  scope :filter_by_visibilities_in_given_courses, lambda { |user_ids, course_ids_that_have_da_enabled|
    if course_ids_that_have_da_enabled.blank?
      active
    else
      user_ids = Array.wrap(user_ids)
      course_ids = Array.wrap(course_ids_that_have_da_enabled)
      visible_assignment_ids = AssignmentVisibility::AssignmentVisibilityService.assignments_visible_to_students(user_ids:, course_ids:, assignment_ids: ids).map(&:assignment_id)
      where(
        "(assignments.context_id NOT IN (?) AND assignments.workflow_state <> 'deleted') OR assignments.id IN (?)",
        course_ids,
        visible_assignment_ids
      )
    end
  }

  scope :due_before, ->(date) { where("assignments.due_at<?", date) }

  scope :due_after, ->(date) { where("assignments.due_at>?", date) }
  scope :undated, -> { where(due_at: nil) }

  scope :due_between, ->(start, ending) { where(due_at: start..ending) }
  # Return all assignments and their active overrides where either the
  # assignment or one of its overrides is due between start and ending.
  scope :due_between_with_overrides, lambda { |start, ending|
    overrides_subquery = AssignmentOverride.where("assignment_id=assignments.id")
                                           .where(due_at_overridden: true, due_at: start..ending)

    scope1 = where(due_at: start..ending)
    scope2 = where(overrides_subquery.arel.exists)
    if group_values.present?
      # subquery strategy doesn't work with GROUP BY
      scope1.or(scope2)
    else
      scope1.union(
        scope2.merge(unscoped.where.not(due_at: start..ending).or(unscoped.where(due_at: nil))),
        from: true
      )
    end
  }

  scope :due_between_for_user, lambda { |start, ending, user|
    with_user_due_date(user).where(submissions: { cached_due_date: start..ending })
  }

  scope :with_user_due_date, lambda { |user|
    joins(:submissions)
      .where(submissions: { user_id: user.id_for_database })
      .where.not(submissions: { workflow_state: "deleted" })
      .select(arel.projections, "submissions.cached_due_date")
  }

  scope :updated_after, lambda { |*args|
    if args.first
      where("assignments.updated_at IS NULL OR assignments.updated_at>?", args.first)
    else
      all
    end
  }

  scope :expecting_submission, lambda { |additional_excludes: []|
    where.not(submission_types: [nil, ""] + Array(additional_excludes) + %w[none not_graded on_paper])
  }

  scope :gradeable, -> { where.not(submission_types: "not_graded") }

  scope :active, -> { where.not(workflow_state: "deleted") }
  scope :before, ->(date) { where("assignments.created_at<?", date) }

  scope :not_locked, lambda {
    where("(assignments.unlock_at IS NULL OR assignments.unlock_at<:now) AND (assignments.lock_at IS NULL OR assignments.lock_at>:now)",
          now: Time.zone.now)
  }

  scope :unpublished, -> { where(workflow_state: "unpublished") }
  scope :published, -> { where(workflow_state: "published") }

  scope :with_important_dates, -> { where(important_dates: true).where.not(due_at: nil) }

  def unsupported_in_speedgrader_2?
    unsupported_submissions = Setting.get("submission_types_unsupported_in_sg2", "").strip.split(",")
    return true if unsupported_submissions.intersect?(submission_types_array)

    unsupported_grading_types = Setting.get("grading_types_unsupported_in_sg2", "").strip.split(",")
    return true if unsupported_grading_types.include?(grading_type)

    known_features = {
      group: -> { has_group_category? },
      group_graded_group: -> { grade_as_group? },
      group_graded_ind: -> { has_group_category? && grade_group_students_individually? },
      rubric: -> { active_rubric_association? },
    }

    unsupported_features = Setting.get("assignment_features_unsupported_in_sg2", "").strip.split(",").map(&:to_sym).intersection(known_features.keys)

    unsupported_features.any? { |feature| known_features.fetch(feature).call }
  end

  def overdue?
    due_at && due_at <= Time.zone.now
  end

  def readable_submission_types
    return nil unless expects_submission? || expects_external_submission?

    res = (self.submission_types || "").split(",").filter_map { |s| readable_submission_type(s) }
    res.to_sentence(:or)
  end

  def annotated_document?
    !!submission_types&.include?("student_annotation")
  end

  def readable_submission_type(submission_type)
    case submission_type
    when "online_quiz"
      t "submission_types.a_quiz", "a quiz"
    when "online_upload"
      t "submission_types.a_file_upload", "a file upload"
    when "online_text_entry"
      t "submission_types.a_text_entry_box", "a text entry box"
    when "online_url"
      t "submission_types.a_website_url", "a website url"
    when "student_annotation"
      t "student_annotation", "a student annotation"
    when "media_recording"
      t "submission_types.a_media_recording", "a media recording"
    when "on_paper"
      t "submission_types.on_paper", "on paper"
    else
      nil
    end
  end
  protected :readable_submission_type

  def expects_submission?
    submission_types.present? &&
      !expects_external_submission? &&
      !%w[none not_graded].include?(submission_types)
  end

  def expects_external_submission?
    submission_types == "on_paper"
  end

  def non_digital_submission?
    ["on_paper", "none", "not_graded", ""].include?(submission_types.strip)
  end

  def <=>(comparable)
    sort_key <=> comparable.sort_key
  end

  def sort_key
    # undated assignments go last
    [due_at || CanvasSort::Last, Canvas::ICU.collation_key(title)]
  end

  def special_class
    nil
  end

  def submission_action_string
    if submission_types == "online_quiz"
      t(:submission_action_take_quiz, "Take %{title}", title:)
    elsif graded? && expects_submission?
      t(:submission_action_turn_in_assignment, "Turn in %{title}", title:)
    else
      t "Complete %{title}", title:
    end
  end

  # Infers the user, submission, and attachment from a filename
  def infer_comment_context_from_filename(fullpath, student_group_names = [])
    filename = File.basename(fullpath)
    # If the filename is like Richards_David_2_link.html, then there is no
    # useful attachment here.  The assignment was submitted as a URL and the
    # teacher commented directly with the gradebook.  Otherwise, grab that
    # last value and strip off everything after the first period.

    # remove group name from file name
    matched_group_name = student_group_names.find { |group_name| filename.match?(/^#{Regexp.quote(group_name)}_/) }
    if matched_group_name
      filename.sub!(/^#{Regexp.quote(matched_group_name)}_/, "")
    end

    split_filename = filename.split("_") - ["LATE"]

    attachment_id, user, submission = nil
    if split_filename.first == "anon"
      anon_id, attachment_id = split_filename[1, 2]
      submission = Submission.active.where(assignment_id: self, anonymous_id: anon_id).first
      user = submission&.user
    else
      # Expecting all context id from file name to be in the end not counting
      # uploaded_filename in case the file has number as name
      user_id, attachment_id = split_filename.grep(/^\d+$/).take(2)
      if user_id
        user = User.where(id: user_id).first
        submission = Submission.active.where(user_id:, assignment_id: self).first
      end
    end

    attachment_id = nil if split_filename.last =~ /^link/ || filename =~ /^\._/
    attachment = Attachment.where(id: attachment_id).first if attachment_id

    if !attachment || !submission ||
       !attachment.grants_right?(user, :read) ||
       !submission.attachments.where(id: attachment_id).exists?
      @ignored_files << fullpath
      return nil
    end

    {
      user:,
      submission:,
      filename: fullpath,
      display_name: attachment.display_name
    }
  end
  protected :infer_comment_context_from_filename

  FREEZABLE_ATTRIBUTES = %w[title
                            description
                            lock_at
                            points_possible
                            grading_type
                            submission_types
                            assignment_group_id
                            allowed_extensions
                            group_category_id
                            notify_of_update
                            workflow_state].freeze
  def frozen?
    !!(freeze_on_copy && copied &&
       PluginSetting.settings_for_plugin(:assignment_freezer))
  end

  # indicates complete frozenness for an assignment.
  # if the user can edit at least one of the attributes, it is not frozen to
  # them
  def frozen_for_user?(user)
    return true if user.blank?

    frozen? && !context.grants_right?(user, :manage_frozen_assignments)
  end

  def frozen_attributes_for_user(user)
    FREEZABLE_ATTRIBUTES.select do |freezable_attribute|
      att_frozen? freezable_attribute, user
    end
  end

  def att_frozen?(att, user = nil)
    return false unless frozen?

    if (settings = PluginSetting.settings_for_plugin(:assignment_freezer)) && Canvas::Plugin.value_to_boolean(settings[att.to_s])
      if user
        return !context.grants_right?(user, :manage_frozen_assignments)
      else
        return true
      end
    end

    false
  end

  def can_copy?(user)
    !att_frozen?("no_copying", user)
  end

  def frozen_atts_not_altered
    return if copying

    FREEZABLE_ATTRIBUTES.each do |att|
      next unless changes[att] && att_frozen?(att, @updating_user)

      errors.add(att,
                 t("errors.cannot_save_att",
                   "You don't have permission to edit the locked attribute %{att_name}",
                   att_name: att))
    end
  end

  # Suspend any callbacks that could lead to SubmissionLifecycleManager running.  This means, for now, the
  # update_cached_due_dates callbacks on:
  # * Assignment
  # * AssignmentOverride and
  # * AssignmentOverrideStudent
  def self.suspend_due_date_caching(&)
    AbstractAssignment.suspend_callbacks(:update_cached_due_dates) do
      AssignmentOverride.suspend_callbacks(:update_cached_due_dates) do
        AssignmentOverrideStudent.suspend_callbacks(:update_cached_due_dates, &)
      end
    end
  end

  # Suspend callbacks that recalculate grading period grades
  def self.suspend_grading_period_grade_recalculation(&)
    AbstractAssignment.suspend_callbacks(:update_grading_period_grades) do
      AssignmentOverride.suspend_callbacks(:update_grading_period_grades, &)
    end
  end

  def self.suspend_due_date_caching_and_score_recalculation(&)
    suspend_due_date_caching do
      suspend_grading_period_grade_recalculation(&)
    end
  end

  def update_cached_due_dates
    return unless update_cached_due_dates?

    clear_cache_key(:availability)
    quiz.clear_cache_key(:availability) if quiz?

    unless saved_by == :migration
      saved_changes.slice(:due_at, :workflow_state, :only_visible_to_overrides).inspect
      SubmissionLifecycleManager.recompute(self, update_grades: true)
    end
  end

  def update_cached_due_dates?
    new_record? || previously_new_record? ||
      will_save_change_to_due_at? || saved_change_to_due_at? ||
      will_save_change_to_workflow_state? || saved_change_to_workflow_state? ||
      will_save_change_to_only_visible_to_overrides? ||
      saved_change_to_only_visible_to_overrides?
  end

  def multiple_distinct_due_dates?
    count = if association(:submissions).loaded?
              submissions.pluck(:cached_due_date).uniq.count
            else
              submissions.distinct(:cached_due_date).count(:cached_due_date)
            end

    count > 1
  end

  def apply_late_policy
    return if update_cached_due_dates? # SubmissionLifecycleManager already re-applies late policy so we shouldn't
    return unless saved_change_to_grading_type?

    LatePolicyApplicator.for_assignment(self)
  end

  def gradeable?
    submission_types != "not_graded"
  end
  alias_method :graded?, :gradeable?

  def gradeable_was?
    submission_types_was != "not_graded"
  end

  def active?
    workflow_state != "deleted"
  end

  def available?
    if Rails.env.production?
      published?
    else
      raise "Assignment#available? is deprecated. Use #published?"
    end
  end

  def has_student_submissions?
    if !@has_student_submissions.nil?
      @has_student_submissions
    elsif attribute_present? :student_submission_count
      student_submission_count.to_i > 0
    else
      submissions.having_submission.where.not(user_id: nil).exists?
    end
  end
  attr_writer :has_student_submissions

  def group_category_deleted_with_submissions?
    group_category.try(:deleted_at?) && has_student_submissions?
  end

  def self.with_student_submission_count
    # need to make sure that Submission's table name is relative to the shard
    # this query will execute on
    all.primary_shard.activate do
      joins("LEFT OUTER JOIN #{Submission.quoted_table_name} s ON
             s.assignment_id = assignments.id AND
             s.submission_type IS NOT NULL AND
             s.workflow_state <> 'deleted'")
        .group("assignments.id")
        .select("assignments.*, count(s.assignment_id) AS student_submission_count")
    end
  end

  def needs_grading_count
    Assignments::NeedsGradingCountQuery.new([self]).manual_count[global_id]
  end

  def can_publish?
    return true if new_record?

    ["unpublished", "published"].include?(workflow_state)
  end

  def can_unpublish?
    return true if new_record?
    return @can_unpublish unless @can_unpublish.nil?

    @can_unpublish = !has_student_submissions?
  end
  attr_writer :can_unpublish

  def self.preload_can_unpublish(assignments, assmnt_ids_with_subs = nil)
    return unless assignments.any?

    assmnt_ids_with_subs ||= assignment_ids_with_submissions(assignments.map(&:id))
    assignments.each { |a| a.can_unpublish = !assmnt_ids_with_subs.include?(a.id) }
  end

  def self.assignment_ids_with_submissions(assignment_ids)
    Submission.from(sanitize_sql(["unnest('{?}'::int8[]) as subs (assignment_id)", assignment_ids]))
              .where(Submission.active.having_submission.where("submissions.assignment_id=subs.assignment_id").arel.exists)
              .distinct.pluck("subs.assignment_id")
  end

  # override so validations are called
  def publish
    self.workflow_state = "published"
    save
  end

  # override so validations are called
  def unpublish
    self.workflow_state = "unpublished"
    save
  end

  def excused_for?(user)
    s = submissions.where(user_id: user.id).first_or_initialize
    s.excused?
  end

  def in_closed_grading_period?
    return @in_closed_grading_period unless @in_closed_grading_period.nil?

    @in_closed_grading_period = if !context.grading_periods?
                                  false
                                elsif submissions.loaded?
                                  # no need to check grading_periods are loaded because of
                                  # submissions association preload(:grading_period)

                                  submissions_in_closed_gp = submissions.select do |submission|
                                    submission.grading_period.present? &&
                                      submission.grading_period.workflow_state == "active" &&
                                      submission.grading_period.closed?
                                  end

                                  return false if submissions_in_closed_gp.blank?

                                  # Only submissions from currently-enrolled students count when determining
                                  # whether this assignment has submissions in a closed grading period
                                  # (the student_enrollments scope returns only active students)
                                  course.student_enrollments
                                        .where(user_id: submissions_in_closed_gp.map(&:user_id))
                                        .exists?
                                else
                                  submissions.active
                                             .joins(:grading_period, { user: :enrollments })
                                             .merge(GradingPeriod.active.closed)
                                             .where(users: { enrollments: { course:, type: "StudentEnrollment" } })
                                             .merge(Enrollment.active_or_pending)
                                             .exists?
                                end
  end

  def enrollment_active_for_assignment?(user)
    # A user can have multiple section enrollments. If any are concluded, they shouldn't submit assignments for those sections.
    user_active_enrollments = Enrollment.where(user_id: user.global_id)
                                        .where(course_id: context_id)
                                        .where(Enrollment.active_student_conditions)
                                        .pluck(:course_section_id)

    return false if user_active_enrollments.empty?

    # Collect both module and assignment overrides
    all_overrides = (context_modules.flat_map { |cm| cm.assignment_overrides.active } + assignment_overrides.active)
    return true if all_overrides.empty?

    # If there's a "Course" override, meaning we are using "Everyone Else" with a module override, or
    # only_visible_to_overrides is false, meaning we are using "Everyone Else" with an assignment override, we return true
    return true if all_overrides.any? { |o| o.set_type == "Course" } || !only_visible_to_overrides?

    override_priority_order = %w[ADHOC Group CourseSection]
    # Sort overrides based on priority
    grouped_overrides = all_overrides.group_by(&:set_type)
    sorted_overrides = override_priority_order.flat_map { |type| grouped_overrides[type] || [] }

    # Process overrides in order
    sorted_overrides.each do |override|
      case override.set_type
      when "ADHOC", "Group"
        return true if override.applies_to_students.include?(user)
      when "CourseSection"
        return true if user_active_enrollments.include?(override.set_id)
      end
    end

    false
  end

  # simply versioned models are always marked new_record, but for our purposes
  # they are not new. this ensures that assignment override caching works as
  # intended for versioned assignments
  def cache_key(*)
    new_record = @new_record
    @new_record = false if @simply_versioned_version_model
    super
  ensure
    @new_record = new_record if @simply_versioned_version_model
  end

  def supports_grade_by_question?
    quiz.present?
  end

  def quiz?
    submission_types == "online_quiz" && quiz.present?
  end

  def run_if_overrides_changed!(student_ids = nil, updating_user = nil)
    relocked_modules = []
    relock_modules!(relocked_modules, student_ids)
    quiz&.relock_modules!(relocked_modules, student_ids)

    update_grades = only_visible_to_overrides?

    SubmissionLifecycleManager.recompute(self, update_grades:, executing_user: updating_user)
  end

  def run_if_overrides_changed_later!(student_ids: nil, updating_user: nil)
    return if self.class.suspended_callback?(:update_cached_due_dates, :save)

    clear_cache_key(:availability)
    quiz.clear_cache_key(:availability) if quiz?

    enqueuing_args = if student_ids
                       { strand: "assignment_overrides_changed_for_students_#{global_id}" }
                     else
                       { singleton: "assignment_overrides_changed_#{global_id}" }
                     end

    delay_if_production(**enqueuing_args).run_if_overrides_changed!(student_ids, updating_user)
  end

  def can_view_speed_grader?(user)
    context.allows_speed_grader? && context.grants_any_right?(user, :manage_grades, :view_all_grades)
  end

  # This only checks whether this assignment allows score statistics to be shown.
  # You must also check submission.eligible_for_showing_score_statistics
  def can_view_score_statistics?(user)
    # The assignment must have points_possible > 0,
    return false unless points_possible.present? && points_possible > 0

    # Students can only see statistics when count >= 5 and not disabled by the instructor
    # Instructor can see statistics at any time.
    count = score_statistic&.count || 0
    context.grants_right?(user, :read_as_admin) || (count >= 5 && !context.hide_distribution_graphs)
  end

  def effective_post_policy
    post_policy || course.default_post_policy
  end

  def post_manually?
    !!effective_post_policy&.post_manually?
  end

  def post_scheduled_comments(run_at:, progress: nil)
    return if scheduled_post.nil?
    return if scheduled_post.post_comments_at != run_at

    update_time = Time.zone.now

    all_user_ids = []
    submissions.in_batches do |submissions_batch|
      user_ids = submissions_batch.pluck(:user_id)
      all_user_ids.concat(user_ids)
      User.clear_cache_keys(user_ids, :submissions)
      submissions_batch.update_all(posted_comments_at: update_time, updated_at: update_time)
      show_stream_items(submissions: submissions_batch)
    end
    progress.set_results(assignment_id: id, posted_comments_at: update_time, user_ids: all_user_ids) if progress.present? && all_user_ids.any?
  end

  def post_scheduled_submissions(run_at:, **)
    return if scheduled_post.nil?
    return if scheduled_post.post_grades_at != run_at

    post_submissions(**)
  end

  def post_submissions(progress: nil, submission_ids: nil, skip_updating_timestamp: false, posting_params: nil, skip_muted_changed: false, skip_content_participation_refresh: true)
    submissions = if submission_ids.nil?
                    self.submissions.active
                  else
                    self.submissions.active.where(id: submission_ids)
                  end
    return if submissions.blank?

    submission_and_user_ids = submissions.pluck(:id, :user_id)
    submission_ids = submission_and_user_ids.map(&:first)
    user_ids = submission_and_user_ids.map(&:second)

    User.clear_cache_keys(user_ids, :submissions)
    unless skip_updating_timestamp
      update_time = Time.zone.now
      # broadcast_notifications will reload each submission individually; this
      # cuts down on unneeded work when possible. This makes the assumption
      # that only unposted submissions need notifications.
      previously_unposted_submissions = submissions.unposted.to_a
      submissions.update_all(posted_at: update_time, updated_at: update_time)

      previously_unposted_submissions.each do |submission|
        submission.grade_posting_in_progress = true
        submission.broadcast_notifications
        submission.grade_posting_in_progress = false
      end
    end

    submissions.in_workflow_state("graded").each(&:assignment_muted_changed) unless skip_muted_changed

    show_stream_items(submissions:)
    course.recompute_student_scores(submissions.pluck(:user_id))
    update_muted_status!
    delay_if_production.recalculate_module_progressions(submission_ids)

    unless skip_content_participation_refresh
      previously_unposted_submission_ids = previously_unposted_submissions.map(&:id)
      previously_unposted_submission_ids.each_slice(1000) do |submission_id_slice|
        ContentParticipation
          .where(content_type: "Submission", content_id: submission_id_slice, content_item: "grade", workflow_state: "read")
          .update_all(workflow_state: "unread")
      end
      course.refresh_content_participation_counts_for_users(user_ids)
    end

    progress.presence&.set_results(assignment_id: id, posted_at: update_time, user_ids:)
    broadcast_submissions_posted(posting_params) if posting_params.present?
  end

  def hide_submissions(progress: nil, submission_ids: nil, skip_updating_timestamp: false, skip_muted_changed: false, skip_content_participation_refresh: true)
    submissions = if submission_ids.nil?
                    self.submissions.active
                  else
                    self.submissions.active.where(id: submission_ids)
                  end
    return if submissions.blank?

    user_ids = submissions.pluck(:user_id)

    User.clear_cache_keys(user_ids, :submissions)
    submissions.update_all(posted_at: nil, posted_comments_at: nil, updated_at: Time.zone.now) unless skip_updating_timestamp
    submissions.in_workflow_state("graded").each(&:assignment_muted_changed) unless skip_muted_changed
    course.refresh_content_participation_counts_for_users(user_ids) unless skip_content_participation_refresh
    hide_stream_items(submissions:)
    course.recompute_student_scores(submissions.pluck(:user_id))
    update_muted_status!
    progress.presence&.set_results(assignment_id: id, posted_at: nil, user_ids:)
  end

  def broadcast_submissions_posted(posting_params)
    @posting_params_for_notifications = posting_params
    broadcast_notifications
    @posting_params_for_notifications = nil
  end

  def ensure_post_policy(post_manually:)

    build_post_policy(course:) if post_policy.blank?
    post_policy.update!(post_manually:)
  end

  def a2_enabled?
    return false unless course.feature_enabled?(:assignments_2_student)
    return false if quiz?

    true
  end

  def stickers_enabled?(_current_user)
    context.feature_enabled?(:submission_stickers) && a2_enabled?
  end

  def active_rubric_association?
    !!rubric_association&.active?
  end

  def can_reassign?(grader)
    context.grants_right?(grader, :manage_grades)
  end

  def accepts_submission_type?(submission_type)
    submission_types_array.include?(submission_type)
  end

  def anonymous_student_identities
    @anonymous_student_identities ||= all_submissions.active.order(Arel.sql("#{Submission.anonymous_id_order_clause} ASC")).order("md5(id::text) ASC").each_with_object({}).with_index(1) do |(identity, identities), student_number|
      identities[identity["user_id"]] = {
        name: I18n.t("Student %{student_number}", { student_number: }),
        position: student_number,
        anonymous_id: identity["anonymous_id"]
      }
    end
  end

  def can_update_rubric_self_assessment?
    return false unless active_rubric_association?

    return false if rubric_association.rubric_assessments.where(assessment_type: "self_assessment").any?

    return false if has_group_category?

    earliest_due_date = submissions.active.minimum(:cached_due_date)

    return true if earliest_due_date.nil?

    Time.zone.now < earliest_due_date
  end

  def rubric_self_assessment_enabled?
    return false if has_group_category?

    rubric_self_assessment_enabled
  end

  private

  def grading_type_requires_points?
    POINTED_GRADING_TYPES.include? grading_type
  end

  def set_muted
    self.muted = true
  end

  def create_default_post_policy
    return if post_policy.present?

    post_manually = if course.default_post_policy.present?
                      course.default_post_policy.post_manually
                    else
                      false
                    end

    create_post_policy!(course:, post_manually:)
  end

  def due_date_ok?
    # lock_at OR unlock_at can be empty
    if (unlock_at || lock_at) && due_at && !AssignmentUtil.in_date_range?(due_at, unlock_at, lock_at)
      errors.add(:due_at, I18n.t("must be between availability dates"))
      return false
    end
  end

  def active_assignment_overrides?
    assignment_overrides.exists?
  end

  def assignment_name_length_ok?
    name_length = max_name_length

    # Due to the removal of the multiple `validates_length_of :title` validations we need this nil check
    # here to act as those validations so we can reduce the number of validations for this attribute
    # to just one single check
    return false if nil? || self.title.nil?

    if self.title.to_s.length > name_length && self.grading_type != "not_graded"
      errors.add(:title, I18n.t("The title cannot be longer than %{length} characters", length: name_length))
    end
  end

  def annotatable_and_group_exclusivity_ok?
    return false unless has_group_category? && annotated_document?

    errors.add(:annotatable_attachment_id, "must be blank when group_category_id is present")
    errors.add(:group_category_id, "must be blank when annotatable_attachment_id is present")
  end

  def allowed_extensions_length_ok?
    if allowed_extensions.present? && allowed_extensions.to_yaml.length > Assignment.maximum_string_length
      errors.add(:allowed_extensions, I18n.t("Value too long, allowed length is %{length}", length: Assignment.maximum_string_length))
    end
  end

  def set_root_account_id
    self.root_account_id = root_account&.id
  end

  def sanitize_user_name(user_name)
    # necessary because we use /_\d+_/ to infer the user/attachment
    # ids when teachers upload graded submissions
    user_name.gsub!(/_(\d+)_/, '\1')
    user_name.gsub!(/^(\d+)$/, '\1')
    user_name.gsub!(/[^[[:word:]]]/, "")
    user_name.downcase
  end

  def mark_module_progressions_outdated
    progressions = ContextModuleProgression.for_course(context).where(current: true)
    progressions.in_batches(of: 10_000).update_all(current: false)
    User.where(id: progressions.pluck(:user_id)).touch_all
  end
end
