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

class SubmissionComment < ApplicationRecord
  include SendToStream
  include HtmlTextHelper
  include Workflow

  alias_attribute :body, :comment

  belongs_to :root_account, class_name: "Account"
  belongs_to :submission
  belongs_to :author, class_name: "User"
  belongs_to :context, polymorphic: [:course]
  has_many :messages, as: :context, inverse_of: :context, dependent: :destroy
  has_many :viewed_submission_comments, dependent: :destroy

  validates :comment, length: { maximum: maximum_text_length, allow_blank: true }
  validates :comment, length: { minimum: 1, allow_blank: true }
  validates_each :attempt do |record, attr, value|
    next if value.nil?

    submission_attempt = record.submission.attempt || 0
    submission_attempt = 1 if submission_attempt == 0
    if value > submission_attempt
      record.errors.add(attr, "attempt must not be larger than number of submission attempts")
    end
  end
  validates :workflow_state, inclusion: { in: ["active"] }, allow_nil: true

  sanitize_field :comment, CanvasSanitize::SANITIZE

  after_destroy :refresh_submission_comment_read_state
  before_save :infer_details
  before_save :set_root_account_id
  before_save :set_edited_at
  after_save :update_participation
  validate :validate_local_recording, if: -> { media_comment_id.present? && will_save_change_to_media_comment_id? }
  after_update :publish_other_comments_in_this_group
  after_update :post_submission_for_finalized_draft, if: -> { saved_change_to_draft?(from: true, to: false) }
  after_destroy :delete_other_comments_in_this_group
  after_commit :update_submission

  serialize :cached_attachments

  scope :visible, -> { where(hidden: false) }
  scope :draft, -> { where(draft: true) }
  scope :published, -> { where(draft: false) }
  scope :after, ->(date) { where("submission_comments.created_at>?", date) }
  scope :for_assignment_id, ->(assignment_id) { where(submissions: { assignment_id: }).joins(:submission) }
  scope :for_groups, -> { where.not(group_comment_id: nil) }
  scope :not_for_groups, -> { where(group_comment_id: nil) }
  scope :authored_by, ->(user_id) { where(draft: false).or(where(author_id: user_id)) }

  workflow do
    state :active
  end

  def refresh_submission_comment_read_state
    submission.refresh_comment_read_state
  end

  def delete_other_comments_in_this_group
    update_other_comments_in_this_group(&:destroy)
  end

  def publish_other_comments_in_this_group
    return unless saved_change_to_draft?

    update_other_comments_in_this_group do |comment|
      comment.update(draft:)
    end
  end

  def update_other_comments_in_this_group
    return if !group_comment_id || skip_group_callbacks?

    # grab comment ids first because the objects built off
    # readonly attributes/objects are marked as readonly and
    # therefore cannot be destroyed
    comment_ids = SubmissionComment
                  .for_assignment_id(submission.assignment_id)
                  .where(group_comment_id:)
                  .where.not(id:)
                  .pluck(:id)

    SubmissionComment.find(comment_ids).each do |comment|
      comment.skip_group_callbacks!
      yield comment
    end
  end

  def post_submission_for_finalized_draft
    return if author_id.blank? || submission.posted? || submission.assignment.post_manually?

    course = submission.assignment.course
    if course.instructor_ids.include?(author.id) || course.account_membership_allows(author)
      submission.update!(posted_at: Time.zone.now)
    end
  end

  has_a_broadcast_policy

  def read?(current_user)
    submission.read?(current_user) || viewed_submission_comments.where(user: current_user).exists?
  end

  def mark_read!(current_user)
    ViewedSubmissionComment.unique_constraint_retry do
      viewed_submission_comments.where(user: current_user).first_or_create!
    end
  end

  def media_comment?
    media_comment_id && media_comment_type
  end

  def media_object
    return nil unless media_comment?

    MediaObject.by_media_id(media_comment_id).first
  end

  def self.serialize_media_comment(media_comment_id)
    media_object = MediaObject.by_media_id(media_comment_id).first
    return nil unless media_object.present?

    { id: media_object.media_id, title: media_object.title }
  end

  def validate_local_recording
    file = MediaObject.active.by_media_id(media_comment_id).first&.attachment
    if author && file&.context == author && file.media_accessible_to?(author, nil)
      self.media_comment_type = file.content_type.split("/").first
    else
      errors.add(:media_comment_id, :invalid)
    end
  end

  on_create_send_to_streams do
    if submission
      if author_id == submission.user_id
        submission.context.instructors_in_charge_of(author_id)
      else
        # self.submission.context.instructors.map(&:id) + [self.submission.user_id] - [self.author_id]
        submission.user_id
      end
    end
  end

  set_policy do
    given { |user, session| can_view_comment?(user, session) }
    can :read

    given { |user| author_id == user.id && draft? }
    can :delete and can :update

    given { |user, session| author_id == user.id && can_grader_modify_comment?(user, session) }
    can :update

    given { |user, session| can_grader_modify_comment?(user, session) }
    can :delete

    given do |user, session|
      can_read_author?(user, session)
    end
    can :read_author
  end

  def course_broadcast_data
    submission.context&.broadcast_data
  end

  set_broadcast_policy do |p|
    p.dispatch :submission_comment
    p.to do
      active_participant =
        Enrollment.where(user_id: submission.user.id, course_id: submission.course_id).active_by_date.exists?
      if active_participant
        [submission.user] - [author]
      end
    end
    p.whenever do |record|
      # allows broadcasting when this record is initially saved (assuming draft == false) and also when it gets updated
      # from draft to final
      !record.draft? && (record.previously_new_record? || record.saved_change_to_draft?) &&
        record.submission.assignment &&
        record.submission.assignment.context.available? &&
        record.submission.comments_posted? &&
        record.submission.assignment.context.grants_right?(record.submission.user, :read) &&
        (!record.submission.assignment.context.instructors.include?(author) || record.submission.assignment.published?)
    end
    p.data { course_broadcast_data }

    p.dispatch :submission_comment_for_teacher
    p.to { submission.assignment.context.instructors_in_charge_of(author_id) - [author] }
    p.whenever do |record|
      !record.draft? && (record.previously_new_record? || record.saved_change_to_draft?) &&
        record.submission.user_id == record.author_id
    end
    p.data { course_broadcast_data }
  end

  def can_grader_modify_comment?(user, session)
    return false unless submission.assignment.context.grants_right?(user, session, :manage_grades)

    true
  end

  def can_view_comment?(user, session)
    # Users can always view their own comments
    return true if author_id == user.id

    assignment = submission.assignment
    return true if assignment.user_can_update?(user, session)

    # The student who owns the submission can't see draft or hidden comments (or,
    # generally, any instructor comments if the assignment is muted)
    if submission.user_id == user.id
      return false if draft?

      return submission.posted_comments_at.present? || (!hidden? && submission.posted?)
    end

    submission.user_can_read_grade?(user, session)

  end

  def can_read_author?(user, session)
    RequestCache.cache("user_can_read_author", self, user, session) do
      next false unless user
      next true if author_id == user.id

      assignment = submission.assignment
      next true if assignment.user_can_read_grades?(user, session)

      # Keep former judges private even after their enrollment is removed.
      !anonymous? && author_id == submission.user_id
    end
  end

  # Returns the visible name for the comment author based on anonymity settings and user permissions
  def author_visible_name(viewing_user)
    return I18n.t("Someone") if author.nil?
    return author.short_name if can_read_author?(viewing_user, nil)

    I18n.t("Anonymous User")
  end

  def reply_from(opts)
    raise IncomingMail::Errors::UnknownAddress if context.root_account.deleted?

    user = opts[:user]
    message = opts[:text].strip
    user = nil unless user && submission.grants_right?(user, :comment)
    if user
      shard.activate do
        submission.add_comment(
          author: user,
          comment: message
        )
      end
    else
      raise IncomingMail::Errors::InvalidParticipant
    end
  end

  def context
    super || submission&.assignment&.context
  end

  def parse_attachment_ids
    (attachment_ids || "").split(",").map(&:to_i)
  end

  def attachment_ids=(ids)
    # raise "Cannot set attachment id's directly"
  end

  def attachments=(attachments)
    # Accept attachments that were already approved, just created, or approved
    # elsewhere.  This is all to prevent one student from sneakily getting
    # access to files in another user's comments, since they're all being held
    # on the assignment for now.
    attachments ||= []
    old_ids = parse_attachment_ids
    self["attachment_ids"] = attachments.select do |a|
      old_ids.include?(a.id) ||
        a.recently_created ||
        a.ok_for_submission_comment
    end.map(&:id).join(",")
  end

  def infer_details
    self.author_name ||= author&.short_name || t(:unknown_author, "Someone")
    self.cached_attachments = attachments.map(&:attributes)
    self.context = context unless context_id

    self.workflow_state ||= "active"
  end

  def set_root_account_id
    self.root_account_id ||= context.root_account_id
  end

  # Feedback attachments reach the legacy UI both in cached comment rows and
  # through the submission download endpoint. Never send raw uploader metadata.
  def self.feedback_attachment_json(attachment)
    attachment.slice(:id, :display_name, :filename, :content_type, :size)
  end

  def cached_attachments
    result = super
    return result if result.blank?

    result.map do |attachment|
      if attachment.is_a?(Hash)
        attributes = attachment
      else
        # back-compat for when this was OpenObject. can be removed when we datafix all existing data
        # to just be a hash, not an OpenObject
        attributes = attachment.table
        attributes = attributes[:table] if attributes.keys == [:table, :object_type]
        attributes = attributes.stringify_keys
      end

      Attachment.new(attributes.slice(*Attachment.columns.map(&:name)))
    end
  end

  # when serializing, we just need to return the raw attribute for cached_attachments; we don't
  # need to round-trip through an Attachment object
  def read_attribute_for_serialization(attr)
    return super unless attr == "cached_attachments"

    self["cached_attachments"]
  end

  def force_reload_cached_attachments
    self.cached_attachments = attachments.map(&:attributes)
    save
  end

  def attachments
    return Attachment.none unless attachment_ids.present?

    ids = parse_attachment_ids
    submission.assignment.attachments.where(id: ids)
  end

  def self.preload_attachments(comments)
    ActiveRecord::Associations.preload(comments, [:submission])
    submissions = comments.map(&:submission).uniq
    ActiveRecord::Associations.preload(submissions, assignment: :attachments)
  end

  def update_submission
    return nil if hidden?

    relevant_comments = SubmissionComment.published
                                         .where(submission_id:)
                                         .where(hidden: false)

    comments_count = relevant_comments.count
    Submission.where(id: submission_id).update_all(submission_comments_count: comments_count)
  end

  def formatted_body(truncate = nil)
    # stream items pre-serialize the return value of this method
    return self["formatted_body"] if has_attribute?("formatted_body")

    res = format_message(comment).first
    res = truncate_html(res, max_length: truncate, words: true) if truncate
    res
  end

  def context_code
    "#{context_type.downcase}_#{context_id}"
  end

  def avatar_path
    "/images/users/#{User.avatar_key(author_id)}"
  end

  def serialization_methods
    methods = []
    methods << :avatar_path if root_account&.service_enabled?(:avatars)
    methods
  end

  def non_draft_or_authored_by(user)
    !draft? || user.id == author_id
  end

  def publishable_for?(user)
    return false unless user

    draft? && author_id == user.id
  end

  def update_participation
    if previously_new_record? || (saved_change_to_hidden? && !hidden?)
      return if draft? || submission.user_id == author_id || submission.assignment.deleted?

      self.class.connection.after_transaction_commit do
        submission.user.clear_cache_key(:potential_unread_submission_ids)
        submission.mark_item_unread("comment")
      end
    end
  end

  def recipient
    submission.user
  end

  def allows_posting_submission?
    # This logic is also implemented in SQL in
    # app/graphql/loaders/has_postable_comments_loader.rb
    # to determine if a submission has any postable comments.
    # Any changes made here should also be reflected in the loader.
    hidden? && !draft?
  end

  protected

  def skip_group_callbacks!
    @skip_group_callbacks = true
  end

  private

  def skip_group_callbacks?
    !!@skip_group_callbacks
  end

  def set_edited_at
    if comment_changed? && comment_was.present?
      self.edited_at = Time.zone.now
    end
  end

end
