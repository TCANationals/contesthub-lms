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

# Assocates a rubric with an "association", or idea.  An assignment, for example.
# RubricAssessments, then, are concrete assessments of the artifacts associated
# with this idea, such as assignment submissions.
# The other purpose of this class is just to make rubrics reusable.
class RubricAssociation < ApplicationRecord
  include Canvas::SoftDeletable

  attr_accessor :skip_updating_points_possible, :skip_updating_rubric_association_count
  attr_writer :updating_user

  belongs_to :rubric
  belongs_to :association_object,
             polymorphic: %i[account course assignment],
             foreign_type: :association_type,
             foreign_key: :association_id,
             polymorphic_prefix: :association

  belongs_to :context, polymorphic: [:course, :account]
  has_many :rubric_assessments

  has_a_broadcast_policy

  validates :purpose, :rubric_id, :association_id, :association_type, :context_id, :context_type, presence: true
  validates :workflow_state, inclusion: { in: ["active", "deleted"] }

  before_create :set_root_account_id
  before_save :update_assignment_points
  before_save :update_values
  after_create :update_rubric
  before_save :update_old_rubric
  after_destroy :update_rubric
  after_save :assert_uniqueness

  before_create :touch_association
  before_update :touch_association, if: :will_save_change_to_rubric_id? # apparently we change the rubric sometimes
  before_destroy :touch_association
  serialize :summary_data

  ValidAssociationModels = {
    "Course" => ::Course,
    "Assignment" => ::Assignment,
    "Account" => ::Account,
  }.freeze

  # takes params[:association_type] and params[:association_id] and finds the
  # valid association object, if possible. Valid types are listed in
  # ValidAssociationModels. This doesn't verify the user has access to the
  # object.
  def self.get_association_object(params)
    return nil unless params

    a_type = params.delete(:association_type)
    a_id = params.delete(:association_id)
    return @context if a_type == @context.class.to_s && a_id == @context.id

    klass = ValidAssociationModels[a_type]
    return nil unless klass

    klass.where(id: a_id).first if a_id.present? # authorization is checked in the calling method
  end

  def restore
    self.workflow_state = "active"
    save
  end

  def course_broadcast_data
    context.broadcast_data if context.is_a?(Course)
  end

  set_broadcast_policy do |p|
    p.dispatch :rubric_association_created
    p.to { context.respond_to?(:students) ? context.students : [] }

    p.whenever do |record|
      record.previously_new_record? && !record.context.is_a?(Course)
    end
    p.data { course_broadcast_data }
  end

  scope :active, -> { where("rubric_associations.workflow_state<>'deleted'") }
  scope :bookmarked, -> { where(bookmarked: true) }
  scope :for_purpose, ->(purpose) { where(purpose:) }
  scope :for_grading, -> { where(purpose: "grading") }
  scope :for_context_codes, ->(codes) { where(context_code: codes) }
  scope :include_rubric, -> { preload(:rubric) }
  scope :before, ->(date) { where("rubric_associations.created_at<?", date) }

  def assert_uniqueness
    if purpose == "grading"
      RubricAssociation.where(association_id:, association_type:, purpose: "grading").each do |ra|
        next if ra == self

        ra.rubric_assessments.update_all(rubric_association_id: nil)
        ra.destroy_permanently!
      end
    end
  end

  def assignment
    if association_object.is_a?(Assignment)
      association_object
    else
      nil
    end
  end

  def touch_association
    if association_type == "Assignment"
      self.class.connection.after_transaction_commit do
        association_object.touch
      end
    end
  end

  def update_old_rubric
    if rubric_id_changed? && rubric_id_was && rubric_id_was != rubric_id
      rubric = Rubric.find(rubric_id_was)
      rubric.destroy if rubric.rubric_associations.count == 0 && rubric.rubric_assessments.count == 0
    end
  end

  def context_name
    @cached_context_name ||= shard.activate do
      Rails.cache.fetch(["short_name_lookup", context_code].cache_key) do
        context.short_name
      end
    end
  end

  def update_values
    self.bookmarked = true if purpose == "bookmark" || bookmarked.nil?
    self.context_code ||= context_type && "#{context_type.underscore}_#{context_id}"
    self.title ||= association_object.try(:title) || association_object.try(:name)
    self.workflow_state ||= "active"
  end
  protected :update_values

  def user_can_assess_for?(assessor: nil, assessee: nil, assessment_type: nil)
    raise "assessor and assessee required" unless assessor && assessee

    context.grants_right?(assessor, :manage_grades) ||
      user_can_self_assess_for?(assessor:, assessee:, assessment_type:)
  end

  def user_can_self_assess_for?(assessor: nil, assessee: nil, assessment_type: nil)
    assessment_type == "self_assessment" &&
      assignment&.rubric_self_assessment_enabled? &&
      assessor == assessee &&
      rubric_assessments.where(assessment_type: "self_assessment", user_id: assessor).empty?
  end

  set_policy do
    given { |user, session| context.grants_right?(user, session, :manage_rubrics) }
    can :update and can :delete and can :manage

    given { |user, session| context.grants_right?(user, session, :participate_as_student) }
    can :submit

    given { |user, session| context.grants_right?(user, session, :view_all_grades) }
    can :view_rubric_assessments
  end

  def update_assignment_points
    return unless use_for_grading && !skip_updating_points_possible && association_object.respond_to?(:points_possible=)
    return unless rubric&.points_possible && association_object.points_possible != rubric.points_possible
    return if rubric.reference_only?

    association_object.points_possible = rubric.points_possible
    association_object.save
  end
  protected :update_assignment_points

  def update_rubric
    return if skip_updating_rubric_association_count

    rubric.update_association_count
  end
  protected :update_rubric

  def unsubmitted_users
    context.students - rubric_assessments.map(&:user)
  end

  def self.generate(current_user, rubric, context, params)
    raise "context required" unless context

    association_object = params.delete :association_object
    if (association_id = params.delete(:id)) && association_id.present?
      association = RubricAssociation.where(id: association_id).first
    end
    association = nil unless association && association.context == context && association.association_object == association_object
    raise "association required" unless association || association_object

    # Update/create the association -- this is what ties the rubric to an entity
    update_if_existing = params.delete(:update_if_existing)
    if params[:hide_points] == "1"
      params[:use_for_grading] = "0"
      params[:hide_score_total] = "0"
    end
    association ||= rubric.associate_with(
      association_object,
      context,
      current_user:,
      use_for_grading: params[:use_for_grading] == "1",
      purpose: params[:purpose],
      update_if_existing:
    )
    association.rubric = rubric
    association.context = context
    association.skip_updating_points_possible = params.delete :skip_updating_points_possible
    association.update(params)
    association.association_object = association_object
    association
  end

  def assessments_unique_per_asset?(assessment_type)
    association_object.is_a?(Assignment) && purpose == "grading" && assessment_type.to_s == "grading"
  end

  def assess(opts = {})
    artifact = opts[:artifact]
    if artifact.is_a?(Submission) && assessments_unique_per_asset?(opts.dig(:assessment, :assessment_type))
      # Serialize even legacy first writes so they cannot create duplicate
      # grading assessments while another grader is checking the same asset.
      artifact.with_grading_revision(opts[:grading_revision], serialize_creation: true) do
        assessment = perform_assessment(opts)
        artifact.reload
        assessment
      end
    else
      perform_assessment(opts)
    end
  end

  def perform_assessment(opts)
    association = self
    params = opts[:assessment]
    raise "User required for assessing" unless opts[:user]
    raise "Assessor required for assessing" unless opts[:assessor]
    raise "Artifact required for assessing" unless opts[:artifact]
    raise "Assessment type required for assessing" unless params[:assessment_type]

    if opts[:artifact].is_a?(Quizzes::QuizSubmission)
      opts[:artifact] = association_object.find_or_create_submission(opts[:artifact].user)
    end

    if assessments_unique_per_asset?(params[:assessment_type]) && !association_object.grade_group_students_individually
      group, students_to_assess = association_object.group_students(opts[:artifact].student)
      if group
        artifacts_to_assess = students_to_assess.map do |student|
          association_object.find_asset_for_assessment(self, student).first
        end
      else
        artifacts_to_assess = [opts[:artifact]]
      end
    else
      artifacts_to_assess = [opts[:artifact]]
    end

    ratings = []
    score = nil
    replace_ratings = false
    rubric.criteria_object.each do |criterion|
      data = params[:"criterion_#{criterion.id}"]
      rating = {}
      next unless data

      replace_ratings = true
      has_score = data[:points].present?
      rating[:id] = data[:rating_id]
      rating[:points] = data[:points].to_f if has_score

      if !has_score && opts[:get_score_from_rating] && !association.hide_points
        rating[:points] = criterion.ratings.find { |r| r.description == data[:description] }&.points
      end

      rating[:criterion_id] = criterion.id
      if criterion.ignore_for_scoring
        rating[:ignore_for_scoring] = true
      elsif has_score
        score ||= 0
        score += rating[:points]
      end
      rating[:description] = data[:description]
      rating[:comments_enabled] = true
      rating[:comments] = data[:comments]
      criterion.ratings.each_with_index do |r, index|
        next unless ((r.points.to_f - rating[:points].to_f).abs < Float::EPSILON) ||
                    (criterion.criterion_use_range && r.points.to_f > rating[:points].to_f && criterion.ratings[index + 1].try(:points).to_f < rating[:points].to_f)

        rating[:description] ||= r.description
        rating[:id] ||= r.id
      end
      save_comment = data[:save_comment] == "1" && params[:assessment_type].to_s == "grading"
      if rating[:comments].present? && save_comment
        self.summary_data ||= {}
        self.summary_data[:saved_comments] ||= {}
        self.summary_data[:saved_comments][criterion.id.to_s] ||= []
        self.summary_data[:saved_comments][criterion.id.to_s] << rating[:comments]
        # TODO: i18n
        self.summary_data[:saved_comments][criterion.id.to_s] = self.summary_data[:saved_comments][criterion.id.to_s].select { |desc| desc.present? && desc != "No Details" }.uniq.sort
        self.skip_updating_points_possible = true
        save
      end
      rating[:description] = t("no_details", "No details") if rating[:description].blank?
      ratings << rating
    end
    assessment_to_return = nil
    artifacts_to_assess.each do |artifact|
      assessment = nil
      if assessments_unique_per_asset?(params[:assessment_type])
        # Unless it's for grading, in which case assessments are unique per artifact (the assessor can change, depending on if the teacher/TA updates it)
        assessment = association.rubric_assessments.where(artifact_id: artifact, artifact_type: artifact.class.to_s, assessment_type: params[:assessment_type]).first
        # Update the assessor in case it did change
        assessment&.assessor = opts[:assessor]
      else
        # Assessments are unique per artifact/assessor/assessment_type.
        assessment = association.rubric_assessments.where(artifact_id: artifact, artifact_type: artifact.class.to_s, assessor_id: opts[:assessor], assessment_type: params[:assessment_type]).first
      end
      assessment ||= association.rubric_assessments.build(assessor: opts[:assessor], artifact:, user: artifact.student, rubric:, assessment_type: params[:assessment_type])
      assessment.score = score if replace_ratings
      assessment.data = ratings if replace_ratings

      assessment.set_graded_anonymously if opts[:graded_anonymously]
      assessment.hide_points = association.hide_points
      assessment.save
      assessment_to_return = assessment if assessment.artifact == opts[:artifact]
    end
    assessment_to_return
  end
  private :perform_assessment

  def restrict_quantitative_data?(user = nil, check_extra_permissions: false)
    return false if user.nil? || assignment.nil?

    assignment.restrict_quantitative_data?(user, check_extra_permissions:)
  end

  def hide_points(user = nil, check_extra_permissions: false)
    return true if restrict_quantitative_data?(user, check_extra_permissions:)

    super()
  end

  private

  def set_root_account_id
    self.root_account_id ||=
      if context_type == "Account" && context.root_account?
        context.id
      else
        context&.root_account_id
      end
  end
end
