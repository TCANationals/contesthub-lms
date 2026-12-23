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

# Associates an artifact with a rubric while offering an assessment and
# scoring using the rubric.  Assessments are grouped together in one
# RubricAssociation, which may or may not have an association model.
class RubricAssessment < ApplicationRecord
  include TextHelper
  include HtmlTextHelper
  include Trackable

  belongs_to :rubric
  belongs_to :rubric_association
  belongs_to :user
  belongs_to :assessor, class_name: "User"
  belongs_to :artifact,
             touch: true,
             polymorphic: [:submission, :assignment]
  serialize :data

  simply_versioned

  validates :assessment_type, :rubric_id, :artifact_id, :artifact_type, :assessor_id, presence: true

  before_save :update_artifact_parameters
  before_save :htmlify_rating_comments
  before_save :mark_unread_assessments
  before_create :set_root_account_id
  after_save :update_artifact
  after_save :advance_grading_revision
  after_destroy :advance_grading_revision

  # Criterion comments and ratings can change without changing the score.
  def advance_grading_revision
    return unless assessment_type == "grading" && artifact_type == "Submission"

    artifact&.update_column(:grading_revision, SecureRandom.hex(16))
  end
  private :advance_grading_revision

  def update_artifact_parameters
    self.artifact_attempt = artifact.attempt if artifact.is_a?(Submission)
  end

  def htmlify_rating_comments
    if data_changed? && data.present?
      data.each do |rating|
        if rating.is_a?(Hash) && rating[:comments].present?
          rating[:comments_html] = format_message(rating[:comments]).first
        end
      end
    end
    true
  end

  def mark_unread_assessments
    return unless artifact.is_a?(Submission)
    return unless data_changed? && data.present?

    if any_comments_or_points?
      artifact.mark_item_unread("rubric")
    end

    true
  end

  def any_comments_or_points?
    data.any? { |rating| rating.is_a?(Hash) && (rating[:comments].present? || rating[:points].present?) }
  end
  private :any_comments_or_points?

  def any_comments?
    data.any? { |rating| rating.is_a?(Hash) && rating[:comments].present? }
  end
  private :any_comments?

  def attempt
    (artifact_type == "Submission") ? artifact.attempt : nil
  end

  def set_graded_anonymously
    @graded_anonymously_set = true
  end

  def update_artifact
    return unless assessment_type == "grading" && artifact_type == "Submission"
    return if artifact.blank? || !rubric_association&.use_for_grading? || artifact.score == score
    return if score.nil? && data&.any? { |rating| rating[:ignore_for_scoring] }

    assignment = rubric_association.association_object
    return unless assignment.grants_right?(assessor, :grade)

    assignment.grade_student(
      artifact.student,
      score:,
      grader: assessor,
      graded_anonymously: @graded_anonymously_set,
      grade_posting_in_progress: artifact.grade_posting_in_progress
    )
    artifact.reload

    if artifact_type == "Submission"
      assignment = rubric_association.association_object
      return unless assignment.grants_right?(assessor, :grade)

      assignment.grade_student(
        artifact.student,
        score:,
        grader: assessor,
        graded_anonymously: @graded_anonymously_set,
        grade_posting_in_progress: artifact.grade_posting_in_progress
      )
      artifact.reload
    end
  end
  protected :update_artifact

  set_policy do
    given { |user| user && assessor_id == user.id }
    can :create and can :read and can :update

    given { |user| user && user_id == user.id }
    can :read

    given { |user, session| rubric_association&.grants_right?(user, session, :manage) }
    can :create and can :read and can :delete

    given { |user, session| rubric_association&.grants_right?(user, session, :view_rubric_assessments) }
    can :read

    given do |user, session|
      rubric_association&.grants_right?(user, session, :manage) &&
        rubric_association.association_object.try(:context)&.grants_right?(assessor, :manage_rubrics)
    end
    can :update

    given do |user, session|
      can_read_assessor_name?(user, session)
    end
    can :read_assessor
  end

  scope :of_type, ->(type) { where(assessment_type: type.to_s) }

  scope :for_submissions, -> { where(artifact_type: "Submission") }

  scope :for_course_context, lambda { |course_id|
    joins(:rubric_association).where(rubric_associations: { context_id: course_id, context_type: "Course" })
  }

  def methods_for_serialization(*methods)
    @serialization_methods = methods
  end

  def serialization_methods
    @serialization_methods || []
  end

  def score
    self[:score]&.round(Rubric::POINTS_POSSIBLE_PRECISION)
  end

  def assessor_name
    assessor&.short_name || t("unknown_user", "Unknown User")
  end

  def assessment_url
    artifact.try(:url)
  end

  def can_read_assessor_name?(user, session)
    return false unless user
    return true if assessor_id == user.id

    !!rubric_association&.context&.grants_any_right?(user, session, :manage_grades, :view_all_grades)
  end

  def filter_attributes_for_user(hash, user, session)
    return if can_read_assessor_name?(user, session)

    hash.delete("assessor")
    hash.delete("assessor_id")
    hash.delete("assessor_name")
  end

  def ratings
    data
  end

  def related_group_submissions_and_assessments
    if assessment_type == "grading" && active_rubric_association? && rubric_association.association_object.is_a?(Assignment) && !rubric_association.association_object.grade_group_students_individually
      students = rubric_association.association_object.group_students(user).last
      students.map do |student|
        submission = rubric_association.association_object.find_asset_for_assessment(rubric_association, student).first
        { submission:,
          rubric_assessments: submission.rubric_assessments
                              .where.not(rubric_association: nil)
                                        .map { |ra| ra.as_json(methods: :assessor_name) } }
      end
    else
      []
    end
  end

  def set_root_account_id
    self.root_account_id ||= rubric&.root_account_id
  end

  def active_rubric_association?
    !!rubric_association&.active?
  end
end
