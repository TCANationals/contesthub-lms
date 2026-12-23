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

require "anonymity"

class Submission < ApplicationRecord
  include Canvas::GradeValidations
  include CustomValidations
  include SendToStream
  include Workflow
  include LinkedAttachmentHandler

  class StaleGradingRevision < StandardError; end

  # Read the revision under the same row lock as the grade, rubric and any
  # accompanying feedback. Group grades fan out; lock members in grading order.
  def with_grading_revision(expected, serialize_creation: false)
    return yield if expected.nil? && !serialize_creation

    transaction do
      if assignment.grade_as_group?
        _, members = assignment.group_students(user)
        assignment.all_submissions.where(user_id: members).order(:user_id).lock.pluck(:id)
      end
      lock!
      raise StaleGradingRevision if !expected.nil? && grading_revision != expected

      yield
    end
  end

  GRADE_STATUS_MESSAGES_MAP = {
    success: {
      status: true
    }.freeze,
    account_admin: {
      status: true
    }.freeze,
    unpublished: {
      status: false,
      message: I18n.t("This assignment is still unpublished")
    }.freeze,
    not_autograded: {
      status: false,
      message: I18n.t("This submission is not being autograded")
    }.freeze,
    cant_manage_grades: {
      status: false,
      message: I18n.t("You don't have permission to manage grades for this course")
    }.freeze,
    assignment_in_closed_grading_period: {
      status: false,
      message: I18n.t("This assignment is in a closed grading period for this student")
    }.freeze,
    not_applicable: {
      status: false,
      message: I18n.t("This assignment is not applicable to this student")
    }.freeze
  }.freeze

  SUBMISSION_TYPES_GOVERNED_BY_ALLOWED_ATTEMPTS = %w[online_upload online_url online_text_entry].freeze
  VALID_STICKERS = %w[
    apple
    basketball
    bell
    book
    bookbag
    briefcase
    bus
    calendar
    chem
    design
    pencil
    beaker
    paintbrush
    computer
    column
    pen
    tablet
    telescope
    calculator
    paperclip
    composite_notebook
    scissors
    ruler
    clock
    globe
    grad
    gym
    mail
    microscope
    mouse
    music
    notebook
    page
    panda1
    panda2
    panda3
    panda4
    panda5
    panda6
    panda7
    panda8
    panda9
    presentation
    science
    science2
    star
    tag
    tape
    target
    trophy
  ].freeze

  attr_readonly :assignment_id
  attr_accessor :assignment_changed_not_sub,
                :grade_change_event_author_id,
                :grade_posting_in_progress,
                :grading_error_message,
                :require_submission_type_is_valid,
                :saved_by,
                :score_unchanged,
                :skip_grade_calc,
                :skip_grader_check,
                :visible_to_user,
                :preloaded_attachments

  # This can be set to true to force late policy behaviour that would
  # be skipped otherwise. See #late_policy_relevant_changes? and
  # #score_late_or_none. It is reset to false in an after save so late
  # policy deductions don't happen again if the submission object is
  # saved again.
  attr_writer :regraded

  belongs_to :attachment # this refers to the screenshot of the submission if it is a url submission
  belongs_to :assignment, inverse_of: :submissions, class_name: "AbstractAssignment"
  belongs_to :course, inverse_of: :submissions
  belongs_to :custom_grade_status, inverse_of: :submissions
  belongs_to :user
  alias_method :student, :user
  belongs_to :grader, class_name: "User"
  belongs_to :proxy_submitter, class_name: "User", optional: true
  belongs_to :grading_period, inverse_of: :submissions
  belongs_to :group
  belongs_to :media_object
  belongs_to :root_account, class_name: "Account"

  belongs_to :quiz_submission, class_name: "Quizzes::QuizSubmission"
  belongs_to :real_submitter, class_name: "User", optional: true
  has_many :all_submission_comments, -> { order(:created_at) }, class_name: "SubmissionComment", dependent: :destroy
  has_many :all_submission_comments_for_groups, -> { for_groups.order(:created_at) }, class_name: "SubmissionComment"
  has_many :group_memberships, through: :assignment
  has_many :submission_comments, -> { order(:created_at) }
  has_many :visible_submission_comments,
           -> { published.visible.order(:created_at, :id) },
           class_name: "SubmissionComment"
  has_many :hidden_submission_comments, -> { order(:created_at, :id).where(hidden: true) }, class_name: "SubmissionComment"
  has_many :rubric_assessments, as: :artifact
  has_many :attachment_associations, as: :context, inverse_of: :context
  has_one :rubric_assessment,
          lambda {
            joins(:rubric_association)
              .where(assessment_type: "grading")
              .where(rubric_associations: { workflow_state: "active" })
          },
          as: :artifact,
          inverse_of: :artifact
  has_many :submission_drafts, inverse_of: :submission, dependent: :destroy

  has_many :content_participations, as: :content

  has_many :document_annotation_contexts, inverse_of: :submission, dependent: :destroy

  has_many :auditor_grade_change_records,
           class_name: "Auditors::ActiveRecord::GradeChangeRecord",
           dependent: :destroy,
           inverse_of: :submission

  validates :assignment_id, :user_id, presence: true
  validates :body, length: { maximum: maximum_long_text_length, allow_blank: true }
  validates :published_grade, length: { maximum: maximum_string_length, allow_blank: true }
  validates_as_url :url
  validates :points_deducted, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :seconds_late_override, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :extra_attempts, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :late_policy_status, inclusion: %w[none missing late extended], allow_nil: true
  validates :cached_tardiness, inclusion: ["missing", "late"], allow_nil: true
  validates :sticker, inclusion: { in: VALID_STICKERS }, allow_nil: true
  validate :ensure_grader_can_grade
  validate :extra_attempts_can_only_be_set_on_online_uploads
  validate :ensure_attempts_are_in_range, unless: :proxy_submission?
  validate :submission_type_is_valid, if: :require_submission_type_is_valid

  scope :active, -> { where("submissions.workflow_state <> 'deleted'") }
  scope :deleted, -> { where("submissions.workflow_state = 'deleted'") }
  scope :for_enrollments, ->(enrollments) { where(user_id: enrollments.select(:user_id)) }
  scope :with_comments, -> { preload(:submission_comments) }
  scope :unread_for, lambda { |user_id|
    joins(:content_participations)
      .where(user_id:, content_participations: { workflow_state: "unread", user_id: })
  }
  scope :after, ->(date) { where("submissions.created_at>?", date) }
  scope :before, ->(date) { where("submissions.created_at<?", date) }
  scope :submitted_before, ->(date) { where("submitted_at<?", date) }
  scope :submitted_after, ->(date) { where("submitted_at>?", date) }
  scope :with_point_data, -> { where("submissions.score IS NOT NULL OR submissions.grade IS NOT NULL") }

  scope :postable, lambda {
    all.primary_shard.activate do
      graded.union(with_hidden_comments).union(with_sticker)
    end
  }
  scope :with_hidden_comments, lambda {
    where(SubmissionComment.where("submission_id = submissions.id").where(hidden: true, draft: false).arel.exists)
  }

  # This should only be used in the course drop down to show assignments recently graded.
  scope :recently_graded_assignments, lambda { |user_id, date, limit|
    select("assignments.id, assignments.title, assignments.points_possible, assignments.due_at,
            submissions.grade, submissions.score, submissions.graded_at, assignments.grading_type,
            assignments.context_id, assignments.context_type, courses.name AS context_name")
      .joins(:assignment)
      .joins("JOIN #{Course.quoted_table_name} ON courses.id=assignments.context_id")
      .where("graded_at>? AND user_id=? AND muted=?", date, user_id, false)
      .order(graded_at: :desc)
      .limit(limit)
  }

  scope :for_course, ->(course) { where(course_id: course) }
  scope :for_assignment, ->(assignment) { where(assignment:) }

  scope :excused, -> { where(excused: true) }

  scope :missing, lambda {
    joins(:assignment)
      .where(<<~SQL.squish)
        /* excused submissions cannot be missing */
        excused IS NOT TRUE
        AND custom_grade_status_id IS NULL
        AND (late_policy_status IS DISTINCT FROM 'extended')
        AND NOT (
          /* teacher said it is missing, nuff said. */
          /* we are doing a double NOT here to avoid ORs that could slow down the query */
          late_policy_status IS DISTINCT FROM 'missing' AND NOT
          (
            cached_due_date IS NOT NULL
            /* submission is past due and */
            AND CURRENT_TIMESTAMP >= cached_due_date +
              CASE assignments.submission_types WHEN 'online_quiz' THEN interval '1 minute' ELSE interval '0 minutes' END
            /* submission is not submitted and */
            AND submission_type IS NULL
            /* we expect a digital submission */
            AND NOT (
              assignments.submission_types IN ('', 'none', 'not_graded', 'on_paper')
            )
            AND assignments.submission_types IS NOT NULL
            AND NOT (
              late_policy_status IS NULL
              AND grader_id IS NOT NULL
            )
          )
        )
      SQL
  }

  scope :late, lambda {
    left_joins(:quiz_submission).where(<<~SQL.squish)
      submissions.excused IS NOT TRUE
      AND submissions.custom_grade_status_id IS NULL
      AND (
        submissions.late_policy_status = 'late' OR
        (submissions.late_policy_status IS NULL AND submissions.submitted_at >= submissions.cached_due_date +
           CASE submissions.submission_type WHEN 'online_quiz' THEN interval '1 minute' ELSE interval '0 minutes' END
           AND (submissions.quiz_submission_id IS NULL OR quiz_submissions.workflow_state = 'complete'))
      )
    SQL
  }

  scope :not_late, lambda {
    left_joins(:quiz_submission).where(<<~SQL.squish)
      submissions.excused IS TRUE
      OR submissions.custom_grade_status_id IS NOT NULL
      OR (late_policy_status IS NOT DISTINCT FROM 'extended')
      OR (
        submissions.late_policy_status is distinct from 'late' AND
        (submissions.submitted_at IS NULL OR submissions.cached_due_date IS NULL OR
          submissions.submitted_at < submissions.cached_due_date +
            CASE submissions.submission_type WHEN 'online_quiz' THEN interval '1 minute' ELSE interval '0 minutes' END
          OR quiz_submissions.workflow_state <> 'complete')
      )
    SQL
  }

  GradedAtBookmarker = BookmarkedCollection::SimpleBookmarker.new(Submission, :graded_at)
  IdBookmarker = BookmarkedCollection::SimpleBookmarker.new(Submission, :id)

  scope :anonymized, -> { where.not(anonymous_id: nil) }
  scope :due_in_past, -> { where(cached_due_date: ..Time.now.utc) }

  scope :posted, -> { where.not(posted_at: nil) }
  scope :unposted, -> { where(posted_at: nil) }

  scope :in_current_grading_period_for_courses, lambda { |course_ids|
    unique_course_ids = course_ids.uniq
    return none if unique_course_ids.empty?

    courses = Course.where(id: unique_course_ids).preload(
      :grading_period_groups,
      :grading_periods,
      enrollment_term: [:grading_period_group, :grading_periods]
    ).index_by(&:id)

    clauses = unique_course_ids.map do |course_id|
      course = courses[course_id]
      grading_period_id = course ? GradingPeriod.for(course).find(&:current?)&.id : nil

      if grading_period_id.nil?
        sanitize_sql(["course_id = ?", course_id])
      else
        sanitize_sql(["(course_id = ? AND grading_period_id = ?)", course_id, grading_period_id])
      end
    end

    where(clauses.join(" OR "))
  }

  workflow do
    state :submitted do
      event :grade_it, transitions_to: :graded
    end
    state :unsubmitted
    state :pending_review
    state :graded
    state :deleted
  end
  alias_method :needs_review?, :pending_review?

  def self.anonymous_ids_for(assignment)
    anonymized.for_assignment(assignment).pluck(:anonymous_id)
  end

  def self.anonymous_id_order_clause
    'anonymous_id COLLATE "C"'
  end

  def self.html_fields
    %w[body]
  end

  # see #needs_grading?
  # When changing these conditions, update index_submissions_needs_grading to
  # maintain performance.
  def self.needs_grading_conditions
    <<~SQL.squish
      submissions.submission_type IS NOT NULL
      AND (submissions.excused=false OR submissions.excused IS NULL)
      AND (submissions.workflow_state = 'pending_review'
        OR (submissions.workflow_state IN ('submitted', 'graded')
          AND (submissions.score IS NULL OR submissions.grade_matches_current_submission =  'f')
        )
      )
    SQL
  end

  # see .needs_grading_conditions
  def needs_grading?(was: false)
    suffix = was ? "_before_last_save" : ""

    !send(:"submission_type#{suffix}").nil? &&
      (send(:"workflow_state#{suffix}") == "pending_review" ||
       (["submitted", "graded"].include?(send(:"workflow_state#{suffix}")) &&
        (send(:"score#{suffix}").nil? || !send(:"grade_matches_current_submission#{suffix}"))
       )
      )
  end

  def proxy_submission?
    proxy_submitter.present?
  end

  def resubmitted?
    needs_grading? && grade_matches_current_submission == false
  end

  def needs_grading_changed?
    needs_grading? != needs_grading?(was: true)
  end

  def submitted_changed?
    submitted? != %w[submitted pending_review graded].include?(send(:workflow_state_before_last_save))
  end

  def graded_changed?
    graded? != (send(:workflow_state_before_last_save) == "graded")
  end

  scope :needs_grading, lambda {
    all.primary_shard.activate do
      joins(:assignment)
        .joins("INNER JOIN #{Enrollment.quoted_table_name} ON submissions.user_id=enrollments.user_id
                                                         AND assignments.context_id = enrollments.course_id")
        .where(needs_grading_conditions)
        .where(Enrollment.active_student_conditions)
        .distinct
    end
  }

  scope :needs_grading_count, lambda {
    select("COUNT(submissions.id)")
      .needs_grading
  }

  sanitize_field :body, CanvasSanitize::SANITIZE

  # Because set_anonymous_id makes database calls, delay it until just before
  # validation. Otherwise if we place it in any earlier (e.g.
  # before/after_initialize), every Submission.new will make database calls.
  before_validation :set_anonymous_id, if: :new_record?
  before_save :set_status_attributes
  before_save :apply_late_policy, if: :late_policy_relevant_changes?
  before_save :update_if_pending
  before_save :validate_single_submission, :infer_values
  before_save :check_is_new_attempt
  before_save :check_reset_graded_anonymously
  before_save :set_root_account_id
  before_save :reset_redo_request
  before_save :remove_sticker, if: :will_save_change_to_attempt?
  before_save :clear_body_word_count, if: -> { body.nil? }
  before_save do
    if !will_save_change_to_grading_revision? && (will_save_change_to_grade? || will_save_change_to_score? || will_save_change_to_excused?)
      self.grading_revision = SecureRandom.hex(16)
    end
  end
  after_save :update_body_word_count_later, if: -> { saved_change_to_body? && get_word_count_from_body? }
  after_save :touch_user
  after_save :clear_user_submissions_cache
  after_save :touch_graders
  after_save :update_assignment
  after_save :queue_websnap
  after_save :update_final_score
  after_save :update_admins_if_just_submitted
  after_save :update_quiz_submission
  after_save :update_participation
  after_save :reset_regraded
  after_save :handle_posted_at_changed, if: :saved_change_to_posted_at?
  after_save :delete_submission_drafts!, if: :saved_change_to_attempt?
  after_save :send_timing_data_if_needed

  def reset_regraded
    @regraded = false
  end

  def autograded?
    # AutoGrader == (quiz_id * -1)
    !!(grader_id && grader_id < 0)
  end

  after_create :needs_grading_count_updated, if: :needs_grading?
  after_update :needs_grading_count_updated, if: :needs_grading_changed?
  def needs_grading_count_updated
    self.class.connection.after_transaction_commit do
      assignment.clear_cache_key(:needs_grading)
    end
  end

  after_create :assignment_submission_count_updated, if: :submitted?
  after_update :assignment_submission_count_updated, if: :submitted_changed?
  def assignment_submission_count_updated
    self.class.connection.after_transaction_commit do
      Rails.cache.delete(["submitted_count", assignment].cache_key)
    end
  end

  after_create :assignment_graded_count_updated, if: :graded?
  after_update :assignment_graded_count_updated, if: :graded_changed?
  def assignment_graded_count_updated
    self.class.connection.after_transaction_commit do
      Rails.cache.delete(["graded_count", assignment].cache_key)
    end
  end

  attr_reader :group_broadcast_submission

  has_a_broadcast_policy

  simply_versioned explicit: true,
                   when: ->(model) { model.new_version_needed? },
                   on_create: ->(_model, version) { SubmissionVersion.index_version(version) },
                   on_load: ->(model, version) { model&.cached_due_date = version.versionable&.cached_due_date }

  # This needs to be after simply_versioned because the grade change audit uses
  # versioning to grab the previous grade.
  after_save :grade_change_audit

  def new_version_needed?
    (changes.keys - %w[
      updated_at
      posted_at
      processed
      grade_matches_current_submission
      published_score
      published_grade
    ]).present?
  end

  set_policy do
    given do |user|
      user &&
        user.id == user_id &&
        assignment.published?
    end
    can :read and can :make_group_comment and can :submit and can :mark_item_read and can :read_comments

    # non-deleted students in accounts with limited access setting enabled should not be able to comment on submissions
    given do |user|
      user &&
        user.id == user_id &&
        assignment.published? &&
        !course.account.limited_access_for_user?(user)
    end
    can :comment

    # see user_can_read_grade? before editing :read_grade permissions
    given do |user|
      user &&
        user.id == user_id &&
        !hide_grade_from_student?
    end
    can :read_grade

    given do |user, session|
      assignment.published? &&
        assignment.context.grants_right?(user, session, :manage_grades)
    end
    can :read and can :comment and can :make_group_comment and can :read_grade and can :read_comments and can :download

    given do |user, _session|
      can_grade?(user)
    end
    can :grade

    given do |user, session|
      assignment.user_can_read_grades?(user, session)
    end
    can :read and can :read_grade

  end

  def can_view_details?(user)
    grants_right?(user, :read)

  end

  def user_can_read_grade?(user, session = nil)
    # improves performance by checking permissions on the assignment before the submission
    return true if assignment.user_can_read_grades?(user, session)
    return false if hide_grade_from_student?
    return true if user && user.id == user_id # this is fast, so skip the policy cache check if possible

    grants_right?(user, session, :read_grade)
  end

  on_update_send_to_streams do
    if graded_at && graded_at > 5.minutes.ago && !@already_sent_to_stream
      @already_sent_to_stream = true
      user_id
    end
  end

  def can_read_submission_user_name?(user, session)
    user_id == user.id || assignment.user_can_read_grades?(user, session)

  end

  def update_final_score
    if saved_change_to_score? || saved_change_to_excused? ||
       (workflow_state_before_last_save == "pending_review" && workflow_state == "graded")
      unless skip_grade_calc
        self.class.connection.after_transaction_commit do
          Enrollment.recompute_final_score_in_singleton(
            user_id,
            context.id,
            grading_period_id:
          )
        end
      end

      assignment&.delay_if_production&.multiple_module_actions([user_id], :scored, score)
    end
    true
  end

  def update_quiz_submission
    return true if @saved_by == :quiz_submission || !quiz_submission_id || entered_score == quiz_submission.kept_score
    quiz_submission.set_final_score(score)
    true
  end

  def url
    read_body = body && CGI.unescapeHTML(body)
    @full_url = if read_body && (url = super) && read_body[0..250] == url[0..250]
                  body
                else
                  super
                end
  end

  def plaintext_body
    extend HtmlTextHelper

    strip_tags((body || "").gsub(%r{<\s*br\s*/>}, "\n<br/>").gsub(%r{</p>}, "</p>\n"))
  end

  def attachment_ids_for_version(include_attachment_id: true)
    ids = (attachment_ids || "").split(",").map(&:to_i)
    ids << attachment_id if include_attachment_id && attachment_id
    ids.uniq
  end

  def submission_type_is_valid
    case submission_type
    when "online_text_entry"
      if body.blank?
        errors.add(:body, "Text entry submission cannot be empty")
      end
    when "online_url"
      if url.blank?
        errors.add(:url, "URL entry submission cannot be empty")
      end
    end
  end

  def clear_user_submissions_cache
    self.class.connection.after_transaction_commit do
      User.clear_cache_keys([user_id], :submissions)
    end
  end

  def touch_graders
    self.class.connection.after_transaction_commit do
      if assignment && user && assignment.context.is_a?(Course)
        assignment.context.clear_todo_list_cache_later(:admins)
      end
    end
  end

  def update_assignment
    unless @assignment_changed_not_sub
      delay(singleton: "submission_context_module_action_#{global_id}",
            on_conflict: :loose).context_module_action
    end
    true
  end
  protected :update_assignment

  def context_module_action
    if assignment && user
      if score
        assignment.context_module_action(user, :scored, score)
      elsif submitted_at
        assignment.context_module_action(user, :submitted)
      end
    end
  end

  # If an object is pulled from a simply_versioned yaml it may not have a submitted at.
  # submitted_at is needed by SpeedGrader, so it is set to the updated_at value
  def submitted_at
    if submission_type
      self.submitted_at = updated_at unless super
      super&.in_time_zone
    else
      nil
    end
  end

  # A student that has not submitted but has been graded will have a workflow_state of "graded".
  # In that case, we can check the submission_type to see if the student has submitted or not.
  def not_submitted?
    unsubmitted? || submission_type.nil?
  end

  def update_attachment_associations
    return if @assignment_changed_not_sub

    if submission_type == "online_text_entry"
      self.updating_user = user
      super
    else
      attachments_with_associations_ids = attachment_associations.pluck(:attachment_id)
      unassociated_ids = attachment_ids_for_version - attachments_with_associations_ids
      return if unassociated_ids.empty?

      unassociated_attachments = Attachment.where(id: unassociated_ids)
      unassociated_attachments.each do |a|
        next unless (a.context_type == "User" && a.context_id == user_id) ||
                    (a.context_type == "Group" && (a.context_id == group_id || user.membership_for_group_id?(a.context_id))) ||
                    (a.context_type == "Assignment" && a.context_id == assignment_id && a.available?) ||
                    attachment_fake_belongs_to_group(a)

        attachment_associations.where(attachment: a).first_or_create
      end
    end
  end

  def attachment_fake_belongs_to_group(attachment)
    return false unless attachment.context_type == "User" &&
                        assignment.has_group_category?

    gc = assignment.group_category
    gc.group_for(user) == gc.group_for(attachment.context)
  end
  private :attachment_fake_belongs_to_group

  def annotation_context(attempt: nil, in_progress: false, draft: false)
    if draft
      document_annotation_contexts.find_or_create_by(
        attachment_id: assignment.annotatable_attachment_id,
        submission_attempt: nil
      )
    elsif in_progress
      document_annotation_contexts.find_by(
        attachment_id: assignment.annotatable_attachment_id,
        submission_attempt: nil
      )
    else
      document_annotation_contexts.find_by(submission_attempt: attempt)
    end
  end

  def infer_review_needed?
    submission_type == "online_quiz" && quiz_submission.try(:latest_submitted_attempt).try(:pending_review?)
  end

  def inferred_workflow_state
    inferred_state = workflow_state

    inferred_state = "submitted" if unsubmitted? && submitted_at
    inferred_state = "unsubmitted" if submitted? && !has_submission?
    inferred_state = "graded" if grade && score && grade_matches_current_submission
    inferred_state = "pending_review" if infer_review_needed?

    inferred_state
  end

  def infer_values
    if assignment
      if assignment.association(:context).loaded?
        self.course = assignment.context # may as well not reload it
      else
        self.course_id = assignment.context_id
      end
    end

    self.submitted_at ||= Time.zone.now if has_submission?
    quiz_submission.reload if quiz_submission_id
    self.workflow_state = inferred_workflow_state
    if (workflow_state_changed? && graded?) || late_policy_status_changed?
      self.graded_at = Time.zone.now
    end
    self.media_comment_id = nil if media_comment_id && media_comment_id.strip.empty?
    if media_comment_id && (media_comment_id_changed? || !media_object_id)
      mo = MediaObject.active.by_media_id(media_comment_id).first
      if media_comment_id_changed? && !mo&.attachment&.media_accessible_to?(user, nil)
        errors.add(:media_comment_id, :invalid)
        throw :abort
      end
      self.media_object_id = mo&.id
      self.media_comment_type = mo.media_type if mo && media_comment_id_changed?
      if mo && submission_type == "media_recording" && mo.attachment_id
        self.attachment_id = mo.attachment_id
      end
    end
    self.media_comment_type = nil unless media_comment_id
    if self.submitted_at
      self.attempt ||= 0
      self.attempt += 1 if submitted_at_changed?
      self.attempt = 1 if self.attempt < 1
    end
    if submission_type == "media_recording" && !media_comment_id
      raise "Can't create media submission without media object"
    end

    if submission_type == "online_quiz"
      self.quiz_submission ||= Quizzes::QuizSubmission.where(submission_id: self).first
      self.quiz_submission ||= Quizzes::QuizSubmission.where(user_id:, quiz_id: assignment.quiz).first if assignment
    end
    @just_submitted = (submitted? || pending_review?) && submission_type && (new_record? || workflow_state_changed? || attempt_changed?)
    if score_changed? || grade_changed?
      self.grade = if assignment
                     assignment.score_to_grade(score, grade)
                   else
                     score.to_s
                   end
    end

    self.grade = nil unless score
    # I think the idea of having unpublished scores is unnecessarily confusing.
    # It may be that we want to have that functionality later on, but for now
    # I say it's just confusing.
    # if self.assignment && self.assignment.published?
    begin
      self.published_score = score
      self.published_grade = grade
    end
    true
  end

  def just_submitted?
    @just_submitted || false
  end

  def update_admins_if_just_submitted
    if @just_submitted
      context.delay_if_production.resubmission_for
    end
    true
  end

  def type_for_attempt(attempt)
    return submission_type if attempt == self.attempt

    submission = submission_history.find { |sub| sub.attempt == attempt }
    submission&.submission_type
  end

  def body_for_attempt(attempt)
    return body if attempt == self.attempt

    submission = submission_history.find { |sub| sub.attempt == attempt }
    submission&.body
  end

  def submission_history(include_version: false)
    @submission_histories ||= {}
    key = include_version ? :with_version : :without_version
    @submission_histories[key] ||= begin
      res = []
      seen_submitted_ats = Set.new
      versions.sort_by(&:created_at).reverse_each do |version|
        model = version.model
        if model.submitted_at && !seen_submitted_ats.include?(model.submitted_at.to_i)
          res << (include_version ? { model:, version: } : model)
          seen_submitted_ats << model.submitted_at.to_i
        end
      end

      if res.empty?
        res = versions.to_a[0, 1].map do |version|
          include_version ? { version:, model: version.model } : version.model
        end
      end

      if res.empty?
        res = include_version ? [{ model: self, version: nil }] : [self]
      end

      res.sort_by do |entry|
        sub = include_version ? entry.fetch(:model) : entry
        sub.submitted_at || CanvasSort::First
      end
    end
  end

  def check_is_new_attempt
    @attempt_changed = attempt_changed?
    true
  end

  def graded_anonymously=(value)
    @graded_anonymously_set = true
    super
  end

  def check_reset_graded_anonymously
    if grade_changed? && !@graded_anonymously_set
      self["graded_anonymously"] = false
    end
    true
  end

  def late_policy_status_manually_applied?
    cleared_late = late_policy_status_was == "late" && ["none", nil].include?(late_policy_status)
    cleared_none = late_policy_status_was == "none" && late_policy_status.nil?
    late_policy_status == "missing" || late_policy_status == "late" || late_policy_status == "extended" || cleared_late || cleared_none
  end
  private :late_policy_status_manually_applied?

  def apply_late_policy(late_policy = nil, incoming_assignment = nil)
    return if points_deducted_changed? || grading_period&.closed?

    incoming_assignment ||= assignment
    return unless late_policy_status_manually_applied? || incoming_assignment.expects_submission?

    late_policy ||= incoming_assignment.course.late_policy
    return score_missing(late_policy, incoming_assignment.points_possible, incoming_assignment.grading_type) if missing?

    score_late_or_none(late_policy, incoming_assignment.points_possible, incoming_assignment.grading_type)
  end

  def score_missing(late_policy, points_possible, grading_type)
    if points_deducted.present?
      self.score = entered_score unless score_changed?
      self.points_deducted = nil
    end

    if late_policy&.missing_submission_deduction_enabled?
      if score.nil?
        self.grade_matches_current_submission = true
        self.score = late_policy.points_for_missing(points_possible, grading_type)
        self.workflow_state = "graded"
      end
      self.posted_at ||= Time.zone.now unless assignment.post_manually?
    end
  end
  private :score_missing

  def score_late_or_none(late_policy, points_possible, grading_type)
    raw_score = (score_changed? || @regraded) ? score : entered_score
    deducted = late_points_deducted(raw_score, late_policy, points_possible, grading_type)
    new_score = raw_score && ((deducted > raw_score) ? [0.0, raw_score].min : raw_score - deducted)
    self.points_deducted = late? ? deducted : nil
    self.score = new_score
  end
  private :score_late_or_none

  def entered_score
    score + (points_deducted || 0) if score
  end

  def entered_grade
    return grade if score == entered_score
    return grade unless LatePolicy::POINT_DEDUCTIBLE_GRADING_TYPES.include?(grading_type)

    assignment.score_to_grade(entered_score) if entered_score
  end

  def late_points_deducted(raw_score, late_policy, points_possible, grading_type)
    return 0 unless raw_score && late_policy && late?

    late_policy.points_deducted(
      score: raw_score, possible: points_possible, late_for: seconds_late, grading_type:
    ).round(2)
  end
  private :late_points_deducted

  def late_policy_relevant_changes?
    return true if @regraded
    return false if grade_matches_current_submission == false # nil is treated as true

    changes.slice(:score, :submitted_at, :seconds_late_override, :late_policy_status, :custom_grade_status_id).any?
  end
  private :late_policy_relevant_changes?

  def ensure_grader_can_grade
    return true if grader_can_grade? || skip_grader_check

    error_msg = I18n.t(
      "cannot be changed at this time: %{grading_error}",
      { grading_error: grading_error_message }
    )
    errors.add(:grade, error_msg)
    false
  end

  def grader_can_grade?
    return true unless grade_changed?
    return true if autograded? && can_autograde?
    # the grade permission is cached, which seems to be OK as the user's cache_key changes when
    # an assignment is published. can_autograde? does not depend on a user so cannot be made
    # into permission that would be cached.
    return true if grants_right?(grader, :grade)

    false
  end

  def extra_attempts_can_only_be_set_on_online_uploads
    return true unless changes.key?("extra_attempts") && assignment
    return true if assignment.submission_types.split(",").intersect?(SUBMISSION_TYPES_GOVERNED_BY_ALLOWED_ATTEMPTS)

    error_msg = "can only be set on submissions for an assignment with a type of online_upload, online_url, or online_text_entry"
    errors.add(:extra_attempts, error_msg)
    false
  end

  def attempts_left
    return nil if assignment.allowed_attempts.nil? || assignment.allowed_attempts < 0

    [0, assignment.allowed_attempts + (extra_attempts || 0) - (self.attempt || 0)].max
  end

  def ensure_attempts_are_in_range
    return true unless changes.key?("submitted_at") && assignment
    return true unless assignment.submission_types.split(",").intersect?(SUBMISSION_TYPES_GOVERNED_BY_ALLOWED_ATTEMPTS)
    return true if attempts_left.nil? || attempts_left > 0

    errors.add(:attempt, "you have reached the maximum number of allowed attempts for this assignment")
    false
  end

  def can_autograde?
    result = GRADE_STATUS_MESSAGES_MAP[can_autograde_symbolic_status]
    result ||= { status: false, message: I18n.t("Cannot autograde at this time") }

    can_autograde_status, @grading_error_message = result[:status], result[:message]

    can_autograde_status
  end

  def can_autograde_symbolic_status
    return :not_applicable if deleted?
    return :unpublished unless assignment.published?
    return :not_autograded if grader_id >= 0

    if grading_period&.closed?
      :assignment_in_closed_grading_period
    else
      :success
    end
  end
  private :can_autograde_symbolic_status

  def can_grade?(user = nil)
    user ||= grader
    result = GRADE_STATUS_MESSAGES_MAP[can_grade_symbolic_status(user)]
    result ||= { status: false, message: I18n.t("Cannot grade at this time") }

    can_grade_status, @grading_error_message = result[:status], result[:message]

    can_grade_status
  end
  private :can_grade?

  def can_grade_symbolic_status(user = nil)
    user ||= grader

    return :not_applicable if deleted?
    return :unpublished unless assignment.published?
    return :cant_manage_grades unless context.grants_right?(user, nil, :manage_grades)
    return :account_admin if context.account_membership_allows(user)

    if grading_period&.closed?
      :assignment_in_closed_grading_period
    else
      :success
    end
  end
  private :can_grade_symbolic_status

  def queue_websnap
    if !attachment_id && @attempt_changed && url && submission_type == "online_url"
      delay(priority: Delayed::LOW_PRIORITY).get_web_snapshot
    end
  end

  def versioned_attachments
    return @versioned_attachments if @versioned_attachments

    attachment_ids = attachment_ids_for_version
    self.versioned_attachments = (attachment_ids.empty? ? [] : Attachment.where(id: attachment_ids))
    @versioned_attachments
  end

  def versioned_attachments=(attachments)
    @versioned_attachments = Array(attachments).compact.select do |a|
      (a.context_type == "User" && (a.context_id == user_id || a.user_id == user_id)) ||
        (a.context_type == "Group" && (a.context_id == group_id || user.membership_for_group_id?(a.context_id))) ||
        (a.context_type == "Assignment" && a.context_id == assignment_id && a.available?) ||
        attachment_fake_belongs_to_group(a)
    end
  end

  # This helper method is used by the bulk_load_versioned_* methods
  def self.group_attachment_ids_by_submission_and_index(submissions)
    # The index of the submission is considered part of the key for
    # the hash that is built. This is needed for bulk loading
    # submission_histories where multiple submission histories will
    # look equal to the Hash key and the attachments for the last one
    # will cancel out the former ones.
    submissions_with_index_and_attachment_ids = submissions.each_with_index.map do |s, index|
      [[s, index], s.attachment_ids_for_version]
    end
    submissions_with_index_and_attachment_ids.to_h
  end
  private_class_method :group_attachment_ids_by_submission_and_index

  # use this method to pre-load the versioned_attachments for a bunch of
  # submissions (avoids having O(N) attachment queries)
  # NOTE: all submissions must belong to the same shard
  def self.bulk_load_versioned_attachments(submissions, preloads: %i[thumbnail media_object folder attachment_upload_statuses context])
    attachment_ids_by_submission_and_index = group_attachment_ids_by_submission_and_index(submissions)
    bulk_attachment_ids = attachment_ids_by_submission_and_index.values.flatten

    attachments_by_id = if bulk_attachment_ids.empty? || submissions.none?
                          {}
                        else
                          submissions.first.shard.activate do
                            Attachment.where(id: bulk_attachment_ids).preload(preloads).group_by(&:id)
                          end
                        end

    submissions.each_with_index do |s, index|
      s.versioned_attachments =
        attachments_by_id.values_at(*attachment_ids_by_submission_and_index[[s, index]]).flatten
    end
  end

  def self.bulk_load_attachments_and_previews(submissions)
    bulk_load_versioned_attachments(submissions)
    Version.preload_version_number(submissions)
  end

  # Avoids having O(N) attachment queries.  If preload_only is true, sets the
  # preloaded_attachments attribute on each given submission and returns nil.
  # Otherwise, returns a hash of submission to attachments.
  def self.bulk_load_attachments_for_submissions(submissions, preloads: nil, preload_only: false)
    submissions = Array(submissions)
    attachment_ids_by_submission = submissions.index_with(&:attachment_ids_for_version)
    bulk_attachment_ids = attachment_ids_by_submission.values.flatten.uniq
    if bulk_attachment_ids.empty?
      attachments_by_id = {}
    else
      # join by attachment_associations here to filter out attachments that don't contain an
      # AttachmentAssociation linking them to the submissions, even though the attachment is
      # referenced in a submission's attachment_ids field. See 5e327e3.
      attachments_by_id = Attachment.joins(:attachment_associations)
                                    .where(id: bulk_attachment_ids, attachment_associations: { context: submissions })
                                    .distinct
      attachments_by_id = attachments_by_id.preload(*preloads) unless preloads.nil?
      attachments_by_id = attachments_by_id.group_by(&:id)
    end

    get_attachments = ->(s) { attachments_by_id.values_at(*attachment_ids_by_submission[s]).flatten.compact.uniq }

    if preload_only
      submissions.each do |s|
        attachments = get_attachments.call(s)
        s.preloaded_attachments = attachments
      end
      nil
    else
      attachments_by_submission = submissions.map do |s|
        attachments = get_attachments.call(s)
        s.preloaded_attachments = attachments
        [s, attachments]
      end
      attachments_by_submission.to_h
    end
  end

  def includes_attachment?(attachment)
    # TODO: after GROW-239, change this to check if the attachment
    # is referenced in one of the associated AttachmentAssociation records.
    #
    # attachment_associations.where(attachment_id: attachment.id).exists?
    #
    versions.any? do |v|
      ids = v.model.attachment_ids_for_version(include_attachment_id: false)
      ids.include?(attachment.id)
    end
  end

  def <=>(other)
    updated_at <=> other.updated_at
  end

  def course_broadcast_data
    context&.broadcast_data
  end

  # Submission:
  #   Online submission submitted AFTER the due date (notify the teacher) - "Grade Changes"
  #   Submission graded (or published) - "Grade Changes"
  #   Grade changed - "Grade Changes"
  set_broadcast_policy do |p|
    p.dispatch :assignment_submitted_late
    p.to { assignment.context.instructors_in_charge_of(user_id) }
    p.whenever do |submission|
      BroadcastPolicies::SubmissionPolicy.new(submission)
                                         .should_dispatch_assignment_submitted_late?
    end
    p.data { course_broadcast_data }

    p.dispatch :assignment_submitted
    p.to { assignment.context.instructors_in_charge_of(user_id) }
    p.whenever do |submission|
      BroadcastPolicies::SubmissionPolicy.new(submission)
                                         .should_dispatch_assignment_submitted?
    end
    p.data { course_broadcast_data }

    p.dispatch :assignment_resubmitted
    p.to { assignment.context.instructors_in_charge_of(user_id) }
    p.whenever do |submission|
      BroadcastPolicies::SubmissionPolicy.new(submission)
                                         .should_dispatch_assignment_resubmitted?
    end
    p.data { course_broadcast_data }

    p.dispatch :group_assignment_submitted_late
    p.to { assignment.context.instructors_in_charge_of(user_id) }
    p.whenever do |submission|
      BroadcastPolicies::SubmissionPolicy.new(submission)
                                         .should_dispatch_group_assignment_submitted_late?
    end
    p.data { course_broadcast_data }

    p.dispatch :submission_graded
    p.to { [student] }
    p.whenever do |submission|
      BroadcastPolicies::SubmissionPolicy.new(submission)
                                         .should_dispatch_submission_graded?
    end
    p.data { course_broadcast_data }

    p.dispatch :submission_grade_changed
    p.to { [student] }
    p.whenever do |submission|
      BroadcastPolicies::SubmissionPolicy.new(submission)
                                         .should_dispatch_submission_grade_changed?
    end
    p.data { course_broadcast_data }

    p.dispatch :submission_posted
    p.to { [student] }
    p.whenever do |submission|
      BroadcastPolicies::SubmissionPolicy.new(submission)
                                         .should_dispatch_submission_posted?
    end
    p.data { course_broadcast_data }
  end

  def assignment_graded_in_the_last_hour?
    graded_at_before_last_save && graded_at_before_last_save > 1.hour.ago
  end

  def teacher
    @teacher ||= assignment.teacher_enrollment.user
  end

  def update_if_pending
    @attachments = nil
    if submission_type == "online_quiz" && quiz_submission_id && score && score == self.quiz_submission.score
      self.workflow_state = self.quiz_submission.complete? ? "graded" : "pending_review"
    end
    true
  end

  # Note that this only returns attachments for the current version of the submission.
  def attachments
    if attachment_ids_for_version.blank?
      Attachment.none
    else
      Attachment.where(id: attachment_associations.where(attachment_id: attachment_ids_for_version).pluck(:attachment_id))
    end
  end

  def attachments=(attachments)
    # Accept attachments that were already approved, those that were just created
    # or those that were part of some outside context.  This is all to prevent
    # one student from sneakily getting access to files in another user's comments,
    # since they're all being held on the assignment for now.
    attachments ||= []

    old_ids = attachment_ids_for_version(include_attachment_id: false)
    self.attachment_ids = attachments.filter_map do |a|
      next nil if a.blank?
      next a.id if a.id && old_ids.include?(a.id)
      next a.id if a.recently_created? && a.context == assignment
      next a.id if a.context != assignment

      nil
    end.join(",")
  end

  # someday code-archaeologists will wonder how this method came to be named
  # validate_single_submission.  their guess is as good as mine
  def validate_single_submission
    @full_url = nil

    if (url = self["url"]) && url.length > 250
      self.body = url
      self.url = url[0..250]
    end
    unless submission_type
      self.submission_type ||= "online_url" if url
      self.submission_type ||= "online_text_entry" if body
      self.submission_type ||= "online_upload" unless attachment_ids.blank?
    end
    true
  end
  private :validate_single_submission

  def grade_change_audit(force_audit: false)
    # grade or graded status changed
    grade_changed = saved_changes.keys.intersect?(%w[grade score excused]) || (saved_change_to_workflow_state? && workflow_state == "graded")
    # any auditable conditions
    perform_audit = force_audit || grade_changed || assignment_changed_not_sub || saved_change_to_posted_at?

    if perform_audit
      if grade_change_event_author_id.present?
        self.grader_id = grade_change_event_author_id
      end
      self.class.connection.after_transaction_commit do
        Auditors::GradeChange.record(submission: self, skip_insert: !grade_changed)

      end
    end
  end


  scope :with_assignment, -> { joins(:assignment).merge(Assignment.active) }

  scope :graded, -> { where("(submissions.score IS NOT NULL AND submissions.workflow_state = 'graded') or submissions.excused = true") }
  scope :with_sticker, -> { where.not(sticker: nil) }
  scope :not_submitted_or_graded, -> { where(submission_type: nil).where("(submissions.score IS NULL OR submissions.workflow_state <> 'graded') AND submissions.excused IS NOT TRUE") }

  scope :ungraded, -> { where(grade: nil).preload(:assignment) }

  scope :in_workflow_state, ->(provided_state) { where(workflow_state: provided_state) }

  scope :having_submission, -> { where.not(submissions: { submission_type: nil }) }
  scope :without_submission, -> { where(submission_type: nil, workflow_state: "unsubmitted") }
  scope :not_placeholder, lambda {
    active.where("submissions.submission_type IS NOT NULL or submissions.excused or submissions.score IS NOT NULL or submissions.workflow_state = 'graded'")
  }

  scope :include_user, -> { preload(:user) }

  scope :include_versions, -> { preload(:versions) }
  scope :include_submission_comments, -> { preload(:submission_comments) }
  scope :speed_grader_includes, -> { preload(:versions, :submission_comments, :attachments, :rubric_assessment) }
  scope :for_user, ->(user) { where(user_id: user) }
  scope :needing_screenshot, -> { where("submissions.submission_type='online_url' AND submissions.attachment_id IS NULL").order(:updated_at) }

  # returns submissions that reference the given attachment in their attachment_ids or attachment_id fields.
  scope :referencing_attachment, lambda { |attachment| # you can also provide an attachment ID
    where(
      "submissions.attachment_id = ? " \
      "OR ? = ANY(regexp_split_to_array(NULLIF(submissions.attachment_ids, ''), ',')::INT8[])",
      attachment,
      attachment
    )
  }

  # returns submissions that reference the given attachment in their attachment_ids or attachment_id fields,
  # and have an associated AttachmentAssociation linking that attachment to the submission.
  # web snapshot attachments do not get AttachmentAssociations generated, therefore they will not be included
  # in the results of this scope, whereas they could be in the referencing_attachment scope
  scope :referencing_linked_attachment, lambda { |attachment| # you can also provide an attachment ID
    referencing_attachment(attachment).where(
      AttachmentAssociation.where("attachment_associations.context_id = submissions.id")
                           .where(context_type: "Submission", attachment:)
                           .arel
                           .exists
    )
  }

  def assignment_visible_to_user?(user)
    return visible_to_user unless visible_to_user.nil?

    assignment.visible_to_user?(user)
  end

  def needs_regrading?
    graded? && !grade_matches_current_submission?
  end

  def readable_state
    case workflow_state
    when "submitted", "pending_review"
      t "state.submitted", "submitted"
    when "unsubmitted"
      t "state.unsubmitted", "unsubmitted"
    when "graded"
      t "state.graded", "graded"
    end
  end

  def grading_type
    return nil unless assignment

    assignment.grading_type
  end

  def last_teacher_comment
    if association(:submission_comments).loaded?
      submission_comments.reverse.detect { |com| !com.draft && com.author_id != user_id }
    elsif association(:visible_submission_comments).loaded?
      visible_submission_comments.reverse.detect { |com| com.author_id != user_id }
    else
      submission_comments.published.where.not(author_id: user_id).reorder(created_at: :desc).first
    end
  end

  def has_submission?
    !!self.submission_type
  end

  def quiz_submission_version
    return nil unless self.quiz_submission

    self.quiz_submission.versions.each do |version|
      return version.number if version.model.finished_at
    end
    nil
  end

  scope :for, lambda { |obj|
    case obj
    when User
      where(user_id: obj)
    else
      all
    end
  }

  def processed?
    if submission_type == "online_url"
      return attachment&.content_type&.include?("image")
    end

    false
  end

  def add_comment(opts = {})
    opts = opts.symbolize_keys
    opts[:author] ||= opts[:commenter] || opts[:author] || opts[:user] || user unless opts[:skip_author]
    opts[:comment] = opts[:comment].try(:strip) || ""
    opts[:attachments] ||= opts[:comment_attachments]
    opts[:draft] = !!opts[:draft_comment]
    opts[:attempt] = (!unsubmitted? && !opts.key?(:attempt)) ? self.attempt : opts[:attempt]
    if opts[:comment].empty?
      if opts[:media_comment_id]
        opts[:comment] = ""
      elsif opts[:attachments].try(:length)
        opts[:comment] = t("attached_files_comment", "Please see attached files.")
      end
    end

    if new_record?
      save!
    elsif comment_causes_posting?(author: opts[:author], draft: opts[:draft])
      opts[:hidden] = false
      update!(posted_at: Time.zone.now)
    else
      touch
    end
    valid_keys = %i[comment
                    author
                    media_comment_id
                    media_comment_type
                    group_comment_id
                    attachments
                    anonymous
                    hidden
                    draft
                    attempt]
    if opts[:comment].present? || opts[:media_comment_id]
      comment = submission_comments.create!(opts.slice(*valid_keys))
    end

    comment
  end

  def comment_authors
    visible_submission_comments.preload(:author).map(&:author)
  end

  def commenting_instructors
    @commenting_instructors ||= comment_authors & context.instructors
  end

  def participating_instructors
    commenting_instructors.presence || context.participating_instructors.to_a.uniq
  end

  def possible_participants_ids
    [user_id] + context.participating_instructors.uniq.map(&:id)
  end

  def limit_comments(user, session = nil)
    @comment_limiting_user = user
    @comment_limiting_session = session
  end

  def submission_comments(*args)
    comments = super
    comments.preload(submission: :assignment)

    if @comment_limiting_user
      comments.select { |comment| comment.grants_right?(@comment_limiting_user, @comment_limiting_session, :read) }
    else
      comments
    end
  end

  def visible_submission_comments(*args)
    comments = super

    if @comment_limiting_user
      comments.select { |comment| comment.grants_right?(@comment_limiting_user, @comment_limiting_session, :read) }
    else
      comments
    end
  end

  def visible_submission_comments_for(current_user)
    displayable_comments = if assignment.grade_as_group? && assignment.has_groups?
                             all_submission_comments_for_groups
                           else
                             all_submission_comments
                           end

    displayable_comments.select do |submission_comment|
      submission_comment.grants_right?(current_user, :read)
    end
  end

  # true if there is a comment by user other than submitter on the current attempt
  # comments prior to first attempt will count as current until a second attempt is started
  def feedback_for_current_attempt?
    visible_submission_comments.any? do |comment|
      comment.author_id != user_id &&
        ((comment.attempt&.nonzero? ? comment.attempt : 1) == (self.attempt || 1))
    end
  end

  def students
    group ? group.users : [user]
  end

  def broadcast_group_submission
    Submission.unique_constraint_retry do
      @group_broadcast_submission = true
      save!
      @group_broadcast_submission = false
    end
  end

  # in a module so they can be included in other Submission-like objects. the
  # contract is that the including class must have the following attributes:
  #
  #  * assignment (Assignment)
  #  * submission_type (String)
  #  * workflow_state (String)
  #  * cached_due_date (Time)
  #  * submitted_at (Time)
  #  * score (Integer)
  #  * excused (Boolean)
  #  * late_policy_status (String)
  #  * seconds_late_override (Integer)
  #
  module Tardiness
    def past_due?
      seconds_late > 0
    end
    alias_method :past_due, :past_due?

    def late?
      return false if excused?
      return false if custom_grade_status_id
      return late_policy_status == "late" if late_policy_status.present?

      submitted_at.present? && past_due?
    end
    alias_method :late, :late?

    def missing?
      return false if excused?
      return false if custom_grade_status_id
      return false if grader_id && late_policy_status.nil?
      return late_policy_status == "missing" if late_policy_status.present?
      return false if submitted_at.present?
      return false unless past_due?

      assignment.expects_submission?
    end
    alias_method :missing, :missing?

    def extended?
      return false if excused?
      return false if custom_grade_status_id
      return late_policy_status == "extended" if late_policy_status.present?

      false
    end
    alias_method :extended, :extended?

    def graded?
      excused || (!!score && workflow_state == "graded")
    end

    def seconds_late
      return seconds_late_override || 0 if late_policy_status == "late"
      return 0 if cached_due_date.nil? || time_of_submission <= cached_due_date

      (time_of_submission - cached_due_date).to_i
    end

    def time_of_submission
      time = submitted_at || Time.zone.now
      time -= 60.seconds if submission_type == "online_quiz"

      time
    end
    private :time_of_submission
  end
  include Tardiness

  def current_submission_graded?
    graded? && (!self.submitted_at || (graded_at && graded_at >= self.submitted_at))
  end

  def context
    self.course ||= assignment&.context
  end

  # include the versioned_attachments in as_json if this was loaded from a
  # specific version
  def serialization_methods
    if !@without_versioned_attachments && simply_versioned_version_model
      [:versioned_attachments]
    else
      []
    end
  end

  # mechanism to turn off the above behavior for the duration of a
  # block
  def without_versioned_attachments
    original, @without_versioned_attachments = @without_versioned_attachments, true
    yield
  ensure
    @exclude_versioned_attachments = original
  end

  def self.json_serialization_full_parameters(additional_parameters = {})
    includes = { quiz_submission: {} }
    methods = %i[submission_history attachments entered_score entered_grade word_count]
    methods << (additional_parameters.delete(:comments) || :submission_comments)
    if additional_parameters[:methods]
      methods.concat(Array(additional_parameters.delete(:methods)))
    end
    excepts = additional_parameters.delete :except

    res = { methods:, include: includes }.merge(additional_parameters)
    excepts&.each do |key|
      res[:methods].delete key
      res[:include].delete key
    end
    res
  end

  def to_param
    user_id
  end

  def get_web_snapshot
    # This should always be called in the context of a delayed job
    return unless CutyCapt.enabled?

    if (attachment = CutyCapt.snapshot_attachment_for_url(url, context: self))
      attach_screenshot(attachment)
    else
      logger.error("Error capturing web snapshot for submission #{global_id}")
    end
  end

  def attach_screenshot(attachment)
    self.attachment = attachment
    self.processed = true
    save!
  end

  def excused=(excused)
    if excused
      self[:excused] = true
      self.grade = nil
      self.score = nil
    else
      self[:excused] = false
    end
  end

  # Note that this will return an Array (not an ActiveRecord::Relation) if comments are preloaded
  def comments_excluding_drafts_for(user)
    comments =
      if user_can_read_grade?(user) && course.present? && !self.course.user_is_student?(user)
        submission_comments
      else
        visible_submission_comments
      end
    comments.loaded? ? comments.reject(&:draft?) : comments.published
  end

  def comments_including_drafts_for(user)
    comments = user_can_read_grade?(user) ? submission_comments : visible_submission_comments
    if comments.loaded?
      comments.select { |comment| comment.non_draft_or_authored_by(user) }
    else
      comments.authored_by(user.id)
    end
  end

  def filter_attributes_for_user(hash, user, session)
    # Permission to see a posted score does not imply access to its author.
    unless assignment.user_can_read_grades?(user, session)
      hash.delete("grader_id")
      hash.delete("graded_anonymously")
    end
    unless user_can_read_grade?(user, session)
      %w[score grade published_score published_grade entered_score entered_grade].each do |secret_attr|
        hash.delete secret_attr
      end
    end
    hash
  end

  def update_participation
    # TODO: can we do this in bulk?
    return if assignment.deleted?

    return unless user_id

    return unless saved_change_to_score? || saved_change_to_grade? || saved_change_to_excused?

    return unless context.grants_right?(user, :participate_as_student)

    mark_item_unread("grade")
  end

  def delete_submission_drafts!
    submission_drafts.destroy_all
  end

  def point_data?
    !!(score || grade)
  end

  def read_state(current_user)
    return "read" unless current_user # default for logged out user

    state = ContentParticipation.submission_read_state(self, current_user)
    return state if state.present?

    return "read" if assignment.deleted? || !posted? || !user_id
    return "unread" if grade || score

    has_comments = if visible_submission_comments.loaded?
                     visible_submission_comments.detect { |c| c.author_id != user_id }
                   else
                     visible_submission_comments.where("author_id<>?", user_id).first
                   end
    return "unread" if has_comments

    "read"
  end

  def read?(current_user)
    read_state(current_user) == "read"
  end

  def unread?(current_user)
    !read?(current_user)
  end

  def read_item?(current_user, content_item)
    ContentParticipation.submission_item_read?(
      content: self,
      user: current_user,
      content_item:
    )
  end

  def unread_item?(current_user, content_item)
    !read_item?(current_user, content_item)
  end

  def mark_read(current_user)
    change_read_state("read", current_user)
  end

  def mark_unread(current_user)
    change_read_state("unread", current_user)
  end

  def mark_item_read(content_item)
    change_item_read_state("read", content_item)
  end

  def mark_item_unread(content_item)
    change_item_read_state("unread", content_item)
  end

  def refresh_comment_read_state
    unread_comments = visible_submission_comments.where.missing(:viewed_submission_comments).where.not(author: user).exists?

    if unread_comments
      mark_item_unread("comment")
    else
      mark_item_read("comment")
    end
  end

  def mark_submission_comments_read(current_user)
    timestamp = Time.now.utc
    viewed_comments = visible_submission_comments.pluck(:id).map do |id|
      {
        user_id: current_user.id,
        submission_comment_id: id,
        viewed_at: timestamp
      }
    end

    ViewedSubmissionComment.insert_all(viewed_comments)
  end

  def change_item_read_state(new_state, content_item)
    participant = ContentParticipation.participate(
      content: self,
      user:,
      content_item:,
      workflow_state: new_state
    )

    new_state = read_state(user)

    StreamItem.update_read_state_for_asset(self, new_state, user.id)

    participant
  end

  def change_read_state(new_state, current_user)
    return nil unless current_user
    return true if new_state == read_state(current_user)

    StreamItem.update_read_state_for_asset(self, new_state, current_user.id)

    ContentParticipation.create_or_update({
                                            content: self,
                                            user: current_user,
                                            workflow_state: new_state,
                                          })
  end

  def mute
    self.published_score =
      self.published_grade =
        self.graded_at =
          self.grade =
            self.score = nil
  end

  def muted_assignment?
    assignment.muted?
  end

  def graded_or_resubmitted_without_posting?
    # Only indicate that the grade is hidden if there's an actual grade.
    # Similarly, hide the grade if the student resubmits (which will keep
    # the old grade but bump the workflow back to "submitted").
    (graded? || resubmitted?) && !posted?
  end
  private :graded_or_resubmitted_without_posting?

  def hide_grade_from_student?
    if assignment.post_manually?
      posted_at.blank?
    else
      graded_or_resubmitted_without_posting?
    end
  end

  def hide_comments_from_student?
    if assignment.post_manually?
      !comments_posted?
    else
      graded_or_resubmitted_without_posting?
    end
  end

  # You must also check the assignment.can_view_score_statistics
  def eligible_for_showing_score_statistics?
    # This checks whether this submission meets the requirements in order
    # for the submitter to be able to see score statistics for the assignment
    score.present? && !hide_grade_from_student?
  end

  def posted?
    posted_at.present?
  end

  def comments_posted?
    posted? || posted_comments_at.present?
  end

  def assignment_muted_changed
    grade_change_audit(force_audit: true)
  end

  def without_graded_submission?
    !has_submission? && !graded?
  end

  def visible_rubric_assessments_for(viewing_user, attempt: nil)
    return [] unless assignment.active_rubric_association?

    return unposted_rubric_assessments_for(viewing_user, attempt:) if !posted? && !grants_right?(viewing_user, :read_grade)

    target_rubric_association = assignment.rubric_association

    filtered_assessments = rubric_assessments_for_attempt(attempt:).select do |a|
      a.grants_right?(viewing_user, :read) &&
        a.rubric_association == target_rubric_association
    end

    filtered_assessments.sort_by do |a|
      [
        (a.assessment_type == "grading") ? CanvasSort::First : CanvasSort::Last,
        Canvas::ICU.collation_key(a.assessor_name)
      ]
    end
  end

  def rubric_assessments_for_attempt(attempt: nil)
    return rubric_assessments.to_a if attempt.blank?

    # If the requested attempt is 0, no attempt has actually been submitted.
    # The submission's attempt will be nil (not 0), so we do actually want to
    # find assessments with a nil artifact_attempt.
    effective_attempt = (attempt == 0) ? nil : attempt

    rubric_assessments.each_with_object([]) do |assessment, assessments_for_attempt|
      # Always return self-assessments and assessments for the effective attempt
      if assessment.artifact_attempt == effective_attempt || assessment.assessment_type == "self_assessment"
        assessments_for_attempt << assessment
      else
        version = assessment.versions.find { |v| v.model.artifact_attempt == effective_attempt }
        assessments_for_attempt << version.model if version
      end
    end
  end
  private :rubric_assessments_for_attempt

  def unposted_rubric_assessments_for(viewing_user, attempt:)
    assessments = rubric_assessments_for_attempt(attempt:)
    if posted_comments_at.present?
      return assessments.map { |a| strip_rubric_assessment_points(a) }
    end

    assessments.select { |a| a.assessor_id == viewing_user.id }
  end
  private :unposted_rubric_assessments_for

  # Strips point information from a rubric assessment while preserving comments
  # Used when comments are posted but grades are not (posted_comments_at set but not posted_at)
  def strip_rubric_assessment_points(assessment)
    stripped = assessment.dup
    stripped.id = assessment.id
    stripped.score = nil

    # Strip points from each rating in the data while keeping comments
    if assessment.data.present?
      stripped.data = assessment.data.map do |rating|
        rating = rating.dup if rating.is_a?(Hash)
        rating.delete(:points) if rating.is_a?(Hash)
        rating
      end
    end

    stripped
  end
  private :strip_rubric_assessment_points

  def self.queue_bulk_update(context, section, grader, grade_data)
    progress = Progress.create!(context:, tag: "submissions_update")
    progress.process_job(self, :process_bulk_update, { n_strand: ["submissions_bulk_update", context.global_id] }, context, section, grader, grade_data)
    progress
  end

  def self.process_bulk_update(progress, context, section, grader, grade_data)
    missing_ids = []
    unpublished_assignment_ids = []
    graded_user_ids = Set.new
    preloaded_assignments = AbstractAssignment.find(grade_data.keys).index_by(&:id)

    Submission.suspend_callbacks(:touch_graders) do
      grade_data.each do |assignment_id, user_grades|
        assignment = preloaded_assignments[assignment_id.to_i]
        unless assignment.published?
          # if we don't bail here, the submissions will throw
          # errors deeper in the update because you can't change grades
          # on submissions that belong to deleted assignments
          unpublished_assignment_ids << assignment.id
          next
        end

        user_ids = user_grades.keys
        uids_for_visiblity = Api.map_ids(user_ids, User, context.root_account, grader)

        scope = assignment.students_with_visibility(context.students_visible_to(grader, include: :inactive),
                                                    uids_for_visiblity)
        if section
          scope = scope.where(enrollments: { course_section_id: section })
        end

        preloaded_users = scope.where(id: user_ids)
        preloaded_submissions = assignment.submissions.where(user_id: user_ids).group_by(&:user_id)

        Delayed::Batch.serial_batch(priority: Delayed::LOW_PRIORITY, n_strand: ["bulk_update_submissions", context.root_account.global_id]) do
          user_grades.each do |user_id, user_data|
            user = preloaded_users.detect { |u| u.global_id == Shard.global_id_for(user_id) }
            user ||= Api.sis_relation_for_collection(scope, [user_id], context.root_account).first
            unless user
              missing_ids << user_id
              next
            end

            submission = preloaded_submissions[user_id.to_i].first if preloaded_submissions[user_id.to_i]
            if !submission || user_data.key?(:posted_grade) || user_data.key?(:excuse)
              submissions =
                assignment.grade_student(user,
                                         grader:,
                                         grade: user_data[:posted_grade],
                                         excuse: Canvas::Plugin.value_to_boolean(user_data[:excuse]),
                                         skip_grade_calc: true,
                                         return_if_score_unchanged: true)
              submissions.each { |s| graded_user_ids << s.user_id unless s.score_unchanged }
              submission = submissions.first
            end
            submission.user = user

            assessment = user_data[:rubric_assessment]
            if assessment.is_a?(Hash) && assignment.active_rubric_association?
              # prepend each key with "criterion_", which is required by
              # the current RubricAssociation#assess code.
              assessment.transform_keys! do |crit_name|
                "criterion_#{crit_name}"
              end
              assignment.rubric_association.assess(
                assessor: grader,
                user:,
                artifact: submission,
                assessment: assessment.merge(assessment_type: "grading")
              )
            end

            comment = user_data.slice(:text_comment, :file_ids, :media_comment_id, :media_comment_type, :group_comment)
            next unless comment.present?

            comment = {
              comment: comment[:text_comment],
              author: grader,
              hidden: assignment.post_manually? && !submission.comments_posted?,
            }.merge(
              comment
            ).with_indifferent_access

            if (file_ids = user_data[:file_ids])
              attachments = Attachment.where(id: file_ids).to_a.select do |a|
                a.grants_right?(grader, :attach_to_submission_comment)
              end
              attachments.each { |a| a.ok_for_submission_comment = true }
              comment[:attachments] = attachments if attachments.any?
            end
            assignment.update_submission(user, comment)
          end
        end
      end
    end

    # make sure we don't pretend everything was fine if there were missing or
    # bad-state records that we couldn't handle.  We don't need to throw an exception,
    # but we do need to make the reason for lack of command compliance
    # visible.
    if missing_ids.any?
      progress.message = "Couldn't find User(s) with API ids #{missing_ids.map { |id| "'#{id}'" }.join(", ")}"
      progress.save
      progress.fail
    elsif unpublished_assignment_ids.any?
      progress.message = "Some assignments are either not published or deleted and can not be graded #{unpublished_assignment_ids.map { |id| "'#{id}'" }.join(", ")}"
      progress.save
      progress.fail
    end
  ensure
    context.clear_todo_list_cache_later(:admins)
    user_ids = graded_user_ids.to_a
    if user_ids.any?
      context.recompute_student_scores(user_ids)
    end
  end

  def status_tag
    return :excused if excused?
    return :custom if custom_grade_status_id
    return :late if late?
    return :extended if extended?
    return :missing if missing?

    :none
  end

  def status
    case status_tag
    when :custom
      custom_grade_status.name
    when :excused
      I18n.t("Excused")
    when :missing
      I18n.t("Missing")
    when :late
      I18n.t("Late")
    when :extended
      I18n.t("Extended")
    when :none
      I18n.t("None")
    end
  end

  def submission_status
    if resubmitted?
      :resubmitted
    elsif missing?
      :missing
    elsif late?
      :late
    elsif submitted? ||
          (submission_type.present? && submission_type != "online_quiz") ||
          (submission_type == "online_quiz" && quiz_submission.completed?)
      :submitted
    else
      :unsubmitted
    end
  end

  def grading_status
    if excused?
      :excused
    elsif needs_review?
      :needs_review
    elsif needs_grading?
      :needs_grading
    elsif graded?
      :graded
    else
      nil
    end
  end

  def postable_comments?
    # This logic is also implemented in SQL in
    # app/graphql/loaders/has_postable_comments_loader.rb
    # to determine if a submission has any postable comments.
    # Any changes made here should also be reflected in the loader.
    submission_comments.any?(&:allows_posting_submission?)
  end

  def word_count
    if get_word_count_from_body?
      read_or_calc_body_word_count
    elsif versioned_attachments.present?
      Attachment.where(id: versioned_attachments.pluck(:id)).sum(:word_count)
    end
  end

  def read_or_calc_body_word_count
    if body_word_count.present? && Account.site_admin.feature_enabled?(:use_body_word_count)
      body_word_count
    else
      calc_body_word_count
    end
  end

  # For large body text, this can be SLOW. Call this method in a delayed job.
  def calc_body_word_count
    return 0 if body.nil?

    tinymce_wordcount_count_regex = /(?:[\w\u2019\x27\-\u00C0-\u1FFF]+|(?<=<br>)([^<]+)|([^<]+)(?=<br>))/
    segments = body.split(%r{<br\s*/?>})
    segments.sum do |segment|
      ActionController::Base.helpers.strip_tags(segment).scan(tinymce_wordcount_count_regex).size
    end
  end

  private

  def clear_body_word_count
    self.body_word_count = nil
  end

  def get_word_count_from_body?
    !body.nil? && %w[online_quiz online_upload].exclude?(submission_type)
  end

  def update_body_word_count_later
    return unless Account.site_admin.feature_enabled?(:use_body_word_count)

    delay(
      n_strand: ["Submission#update_body_word_count", global_root_account_id],
      singleton: "update_body_word_count#{global_id}",
      on_permanent_failure: :set_body_word_count_to_zero
    ).update_body_word_count
  end

  def set_body_word_count_to_zero(_error)
    update(body_word_count: 0)
  end

  def update_body_word_count
    update(body_word_count: calc_body_word_count)
  end

  def remove_sticker
    self.sticker = nil
  end

  def set_status_attributes
    if will_save_change_to_excused?(to: true)
      self.late_policy_status = nil
      self.custom_grade_status_id = nil
    elsif will_save_change_to_custom_grade_status_id? && custom_grade_status_id.present?
      self.excused = false
      self.late_policy_status = nil
    elsif will_save_change_to_late_policy_status? && late_policy_status.present?
      self.excused = false
      self.custom_grade_status_id = nil
    end

    self.seconds_late_override = nil unless late_policy_status == "late"
  end

  def reset_redo_request
    self.redo_request = false if redo_request && attempt_changed?
  end

  def set_root_account_id
    self.root_account_id ||= assignment&.course&.root_account_id
  end

  def set_anonymous_id
    self.anonymous_id = Anonymity.generate_id(existing_ids: Submission.anonymous_ids_for(assignment))
  end

  def comment_causes_posting?(author:, draft:)
    return false if posted? || assignment.post_manually?
    return false if draft
    return false if author.blank?

    assignment.context.instructor_ids.include?(author.id) || assignment.context.account_membership_allows(author)
  end
  def handle_posted_at_changed
    previously_posted = posted_at_before_last_save.present?

    # Outdated
    # If this submission is part of an assignment associated with a quiz, the
    # quiz object might be in a modified/readonly state (due to trying to load
    # a copy with override dates for this particular student) depending on what
    # path we took to get here. To avoid a ReadOnlyRecord error, do the actual
    # posting/hiding on a separate copy of the assignment, then reload our copy
    # of the assignment to make sure we pick up any changes to the muted status.
    if posted? && !previously_posted
      AbstractAssignment.find(assignment_id).post_submissions(submission_ids: [id], skip_updating_timestamp: true, skip_muted_changed: true)
      # This rescue is because of an error in the production environment where
      # the when a student that is also an admin creates a submission of an assignment
      # it throws a undefined method `owner' for nil:NilClass error when trying to
      # reload the assignment. This is fix to prevent the error from
      # crashing the server.
      begin
        assignment.reload
      rescue
        nil
      end
    elsif !posted? && previously_posted
      AbstractAssignment.find(assignment_id).hide_submissions(submission_ids: [id], skip_updating_timestamp: true, skip_muted_changed: true)
      begin
        assignment.reload
      rescue
        nil
      end
    end
  end

  def send_timing_data_if_needed
    return unless saved_change_to_workflow_state? &&
                  state == :graded &&
                  workflow_state_before_last_save == "pending_review" &&
                  submission_type == "online_quiz"

    time = graded_at - submitted_at
    return if time < 30

    InstStatsd::Statsd.gauge("submission.manually_graded.grading_time",
                             time,
                             Setting.get("submission_grading_timing_sample_rate", "1.0").to_f,
                             tags: { quiz_type: "classic_quiz" })
  end

end
