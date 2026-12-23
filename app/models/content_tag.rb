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
class ContentTag < ApplicationRecord

  TABLED_CONTENT_TYPES = ["Attachment",
                          "Assignment",
                          "WikiPage",
                          "Quizzes::Quiz",
                          "Rubric",
                          "AssessmentQuestionBank"].freeze
  TABLELESS_CONTENT_TYPES = ["ContextModuleSubHeader", "ExternalUrl"].freeze
  CONTENT_TYPES = (TABLED_CONTENT_TYPES + TABLELESS_CONTENT_TYPES).freeze

  include Workflow
  include SearchTermHelper

  belongs_to :content, polymorphic: [], exhaustive: false
  validates :content_type, inclusion: { allow_nil: true, in: CONTENT_TYPES }
  belongs_to :context, polymorphic:
      [:course,
       :assignment,
       :account,
       { quiz: "Quizzes::Quiz" }]
  belongs_to :context_module
  belongs_to :root_account, class_name: "Account"

  # This allows bypassing loading context for validation if we have
  # context_id and context_type set, but still allows validating when
  # context is not yet saved.
  validates :context, presence: { unless: proc { |tag| tag.context_id && tag.context_type } }
  validates :workflow_state, presence: true
  validates :comments, length: { maximum: maximum_text_length, allow_blank: true }
  before_save :default_values
  before_save :set_root_account
  before_save :update_could_be_locked
  after_save :touch_context_module_after_transaction
  after_save :update_module_item_submissions

  include CustomValidations

  validates_as_url :url


  acts_as_list scope: :context_module

  set_policy do
    given do |user, session|
      user && context&.grants_right?(user, session, :manage_course_content_delete)
    end
    can :delete
  end

  workflow do
    state :active do
      event :unpublish, transitions_to: :unpublished
    end
    state :unpublished do
      event :publish, transitions_to: :active
    end
    state :deleted
  end

  alias_method :published?, :active?

  scope :active, -> { where(workflow_state: "active") }
  scope :not_deleted, -> { where("content_tags.workflow_state<>'deleted'") }
  scope :nondeleted, -> { not_deleted }
  scope :content_type, ->(type) { where(content_type: type) }
  scope :not_deleted_assignments, -> { content_type("Assignment").not_deleted }
  scope :assignments_for_modules, ->(modules) { not_deleted_assignments.where(context_module_id: modules) }
  scope :assignments_for_module_items, ->(module_items) { not_deleted_assignments.where(id: module_items) }

  attr_accessor :skip_touch

  def touch_context_module
    return true if skip_touch.present? || context_module_id.nil?

    ContentTag.touch_context_modules([context_module_id])
  end

  def touch_context_module_after_transaction
    self.class.connection.after_transaction_commit do
      touch_context_module
    end
  end
  private :touch_context_module_after_transaction

  def self.touch_context_modules(ids = [])
    if ids.length == 1
      ContextModule.where(id: ids).not_recently_touched.update_all(updated_at: Time.now.utc)
    elsif ids.empty?
      # do nothing
    else
      ContextModule.where(id: ids).not_recently_touched.touch_all
    end
    true
  end

  def self.polymorphic_class_for(name)
    return nil if TABLELESS_CONTENT_TYPES.include?(name)

    super
  end

  def default_values
    self.title ||= content.try(:title)
    self.title ||= content.try(:name)
    self.title ||= content.try(:display_name)
    self.title ||= t(:no_title, "No title")
    self.comments ||= ""
    self.comments = "" if self.comments == "Comments"
    self.context_code = "#{context_type.to_s.underscore}_#{context_id}"
  end
  protected :default_values

  def context_code
    super || (context_type && "#{context_type.to_s.underscore}_#{context_id}")
  end

  def context_name
    context.try(:name).to_s
  end

  def update_could_be_locked
    ContentTag.update_could_be_locked([self]) unless skip_touch.present?
    true
  end

  def self.update_could_be_locked(tags = [])
    content_ids = {}
    tags.each do |t|
      (content_ids[t.content_type] ||= []) << t.content_id if t.content_type && t.content_id
    end
    content_ids.each do |type, ids|
      next if TABLELESS_CONTENT_TYPES.include?(type)

      klass = type.constantize
      next unless klass < ActiveRecord::Base

      next unless klass.new.respond_to?(:could_be_locked=)

      ids.sort.each_slice(1000) do |slice|
        klass.where(id: slice).update_all_locked_in_order(could_be_locked: true)
      end
    end
  end

  def confirm_valid_module_requirements
    context_module&.confirm_valid_requirements
  end

  def scoreable?
    content_type_quiz? || graded?
  end

  def graded?
    return true if content_type == "Assignment"
    return false unless can_have_assignment?

    content && !content.assignment_id.nil?
  end

  def duplicate_able?
    case content_type_class
    when "assignment"
      content&.can_duplicate?
    when "wiki_page"
      true
    else
      false
    end
  end

  def show_assign_to?
    ["Assignment", "Quizzes::Quiz", "WikiPage"].include?(content_type)
  end

  COURSE_COPY_SELECTIONS = {
    "Assignment" => "assignments",
    "Attachment" => "attachments",
    "WikiPage" => "pages",
    "Quizzes::Quiz" => "quizzes",
    "ContextModule" => "modules",
    "ContentTag" => "module_items"
  }.freeze

  def course_copy_selection
    COURSE_COPY_SELECTIONS[content_type] if content_id.to_i.positive?
  end

  def content_type_class
    case content_type
    when "Assignment"
      content&.submission_types == "online_quiz" ? "quiz" : "assignment"
    when "Quizzes::Quiz"
      "quiz"
    else
      content_type.underscore
    end
  rescue
    (content_type || "").underscore
  end

  def item_class
    (content_type || "").gsub(/\A[A-Za-z]+::/, "") + "_" + content_id.to_s
  end

  def can_have_assignment?
    ["Assignment", "Quizzes::Quiz"].include?(content_type)
  end

  def assignment
    if content_type == "Assignment"
      content
    elsif can_have_assignment?
      content&.assignment
    else
      nil
    end
  end

  def content
    TABLELESS_CONTENT_TYPES.include?(content_type) ? nil : super
  end

  def content_or_self
    content || self
  end

  def asset_safe_title(column)
    name = self.title.to_s
    if (limit = content.class.try(:columns_hash)[column].try(:limit)) && name.length > limit
      name = name[0, limit][/.{0,#{limit}}/mu]
    end
    name
  end

  def self.asset_workflow_state(asset)
    if asset.respond_to?(:published?)
      if asset.respond_to?(:deleted?) && asset.deleted?
        "deleted"
      elsif asset.published?
        "active"
      else
        "unpublished"
      end
    elsif asset.respond_to?(:workflow_state)
      workflow_state = asset.workflow_state.to_s
      if %w[active available published].include?(workflow_state)
        "active"
      elsif ["unpublished", "deleted"].include?(workflow_state)
        workflow_state
      end
    else
      nil
    end
  end

  def asset_workflow_state
    ContentTag.asset_workflow_state(content)
  end

  def asset_context_matches?
    content.respond_to?(:context) && content.context == context
  end

  def update_asset_name!(user = nil)
    return unless sync_title_to_asset_title?
    return unless asset_context_matches?

    # Assignment proxies name= and name to title= and title, which breaks the asset_safe_title logic
    if content.respond_to?(:name=) && content.respond_to?(:name) && !content.is_a?(Assignment)
      content.name = asset_safe_title("name")
    elsif content.respond_to?(:title=)
      content.title = asset_safe_title("title")
    elsif content.respond_to?(:display_name=)
      content.display_name = asset_safe_title("display_name")
    end
    if content.changed?
      content.user = user if user && content.is_a?(WikiPage)
      content.save
    end
  end

  def update_asset_workflow_state!(user: nil)
    return unless sync_workflow_state_to_asset?
    return unless asset_context_matches?
    return unless content.respond_to?(:publish!)

    # update the asset and also update _other_ content tags that point at it
    if unpublished? && content.published? && content.can_unpublish?
      content.user = user if user && content.is_a?(WikiPage)
      content.unpublish!
      self.class.update_for(content, exclude_tag: self)
    elsif active? && !content.published?
      content.user = user if user && content.is_a?(WikiPage)
      content.publish!
      self.class.update_for(content, exclude_tag: self)
    end
  end

  def self.delete_for(asset)
    ContentTag.where(content_id: asset, content_type: asset.class.to_s).each(&:destroy)
    ContentTag.where(context_id: asset, context_type: asset.class.to_s).each(&:destroy)
  end

  alias_method :destroy_permanently!, :destroy
  def destroy
    context_module&.remove_completion_requirement(id)

    self.workflow_state = "deleted"
    save!

    update_module_item_submissions(change_of_module: false)

    true
  end

  def locked_for?(user, opts = {})
    return false unless context_module && !context_module.deleted?

    context_module.locked_for?(user, opts.merge({ tag: self }))
  end

  def available_for?(user, opts = {})
    context_module.available_for?(user, opts.merge({ tag: self }))
  end

  def self.update_for(asset, exclude_tag: nil)
    tags = ContentTag.where(content_id: asset, content_type: asset.class.to_s).not_deleted
    tags = tags.where("content_tags.id<>?", exclude_tag.id) if exclude_tag
    tags = tags.select(%i[id content_type context_module_id]).to_a
    return if tags.empty?

    module_ids = tags.filter_map(&:context_module_id)

    # update title
    tag_ids = tags.select(&:sync_title_to_asset_title?).map(&:id)
    attr_hash = { updated_at: Time.now.utc }
    { display_name: :title, name: :title, title: :title }.each do |attr, val|
      attr_hash[val] = asset.send(attr) if asset.respond_to?(attr)
    end
    ContentTag.where(id: tag_ids).update_all(attr_hash) unless tag_ids.empty?

    # update workflow_state
    tag_ids = tags.select(&:sync_workflow_state_to_asset?).map(&:id)
    attr_hash = { updated_at: Time.now.utc }

    workflow_state = asset_workflow_state(asset)
    attr_hash[:workflow_state] = workflow_state if workflow_state
    ContentTag.where(id: tag_ids).update_all(attr_hash) if attr_hash[:workflow_state] && !tag_ids.empty?

    # update the module timestamp
    ContentTag.touch_context_modules(module_ids)
  end

  def sync_title_to_asset_title?
    content_type != "Attachment"
  end

  def sync_workflow_state_to_asset?
    content_type_quiz? || %w[Attachment Assignment WikiPage].include?(content_type)
  end

  def content_type_quiz?
    Quizzes::Quiz.class_names.include?(content_type)
  end

  def context_module_action(user, action, points = nil)
    GuardRail.activate(:primary) do
      context_module&.update_for(user, action, self, points)
    end
  end

  def progression_for_user(user)
    context_module.context_module_progressions.where(user_id: user.id).first
  end

  def content_asset_string
    @content_asset_string ||= "#{content_type.underscore}_#{content_id}"
  end

  def content_asset_string=(val)
    vals = val.split("_")
    id = vals.pop
    type = Context.asset_type_for_string(vals.join("_").classify)
    if type && id && id.to_i > 0
      self.content_type = type.to_s
      self.content_id = id
    end
  end

  def has_rubric_association?
    content.respond_to?(:rubric_association) && !!content.rubric_association&.active?
  end

  scope :for_tagged_url, ->(url, tag) { where(url:, tag:) }
  scope :for_context, lambda { |context|
    case context
    when Account
      where(context:).union(for_associated_courses(context))
    else
      where(context:)
    end
  }
  scope :for_associated_courses, lambda { |account|
    select("DISTINCT content_tags.*").joins("INNER JOIN
      #{CourseAccountAssociation.quoted_table_name} AS caa
      ON caa.course_id = content_tags.context_id AND content_tags.context_type = 'Course'
      AND caa.account_id = #{account.id}")
  }

  # Scopes For Differentiated Assignment Filtering:

  scope :visible_to_students_in_course_with_da, lambda { |user_ids, course_ids|
    differentiable_classes = ["Assignment", "Quiz", "Quizzes::Quiz", "WikiPage"]
    visible_module_ids = ModuleVisibility::ModuleVisibilityService
                         .modules_visible_to_students(user_ids:, course_ids:)
                         .map(&:context_module_id)
    scope = for_non_differentiable_classes(course_ids, differentiable_classes)
            .where(context_module_id: visible_module_ids)

    visible_page_ids = WikiPage.visible_to_students_in_course_with_da(user_ids, course_ids).select(:id)
    scope = scope.union(where(content_id: visible_page_ids, context_id: course_ids, context_type: "Course", content_type: "WikiPage"))

    scope.union(
      for_differentiable_assignments(user_ids, course_ids),
      for_differentiable_quizzes(user_ids, course_ids)
    )
  }

  scope :for_non_differentiable_classes, lambda { |course_ids, differentiable_classes|
    where(context_id: course_ids, context_type: "Course").where.not(content_type: differentiable_classes)
  }

  scope :for_differentiable_quizzes, lambda { |user_ids, course_ids|
    visible_quiz_ids = QuizVisibility::QuizVisibilityService.quizzes_visible_to_students(user_ids:, course_ids:).map(&:quiz_id)
    where(content_id: visible_quiz_ids, context_id: course_ids, context_type: "Course", content_type: ["Quiz", "Quizzes::Quiz"])
  }

  scope :for_differentiable_assignments, lambda { |user_ids, course_ids|
    visible_assignment_ids = AssignmentVisibility::AssignmentVisibilityService.assignments_visible_to_students(user_ids:, course_ids:).map(&:assignment_id)
    where(content_id: visible_assignment_ids, context_id: course_ids, context_type: "Course", content_type: "Assignment")
  }

  scope :can_have_assignment, -> { where(content_type: ["Assignment", "Quizzes::Quiz"]) }

  def visible_to_user?(user, opts = nil, session = nil)
    return false unless context_module

    opts ||= context_module.visibility_for_user(user, session)
    return false unless opts[:can_read]

    return true if opts[:can_read_as_admin]
    return false unless published?

    if assignment
      assignment.visible_to_user?(user)
    elsif content_type_quiz? || content_type == "WikiPage"
      content.visible_to_user?(user)
    else
      true
    end
  end

  def set_root_account
    return if root_account_id.present?

    self.root_account_id = case context
                           when Account
                             context.resolved_root_account_id
                           else
                             context&.root_account_id
                           end
  end

  def update_module_item_submissions(change_of_module: true)
    valid_types = ["Assignment", "Quizzes::Quiz"]

    return unless tag_type == "context_module" && valid_types.include?(content_type)

    if change_of_module
      return unless saved_change_to_context_module_id? && AssignmentOverride.active.where(context_module_id: saved_change_to_context_module_id).exists?
    end

    content.clear_cache_key(:availability)

    if content_type == "Assignment"
      SubmissionLifecycleManager.recompute(content, update_grades: true)
    elsif content.assignment
      content.assignment.clear_cache_key(:availability)
      SubmissionLifecycleManager.recompute(content.assignment, update_grades: true)
    end
  end

  def trigger_publish!(user: nil)
    enable_publish_at = context.root_account.feature_enabled?(:scheduled_page_publication)
    if unpublished? && (!content.respond_to?(:can_publish?) || content&.can_publish?)
      if content_type == "Attachment"
        content.set_publish_state_for_usage_rights
        content.save!
        publish if content.published?
      else
        publish unless enable_publish_at && content.respond_to?(:publish_at) && content.publish_at
      end
    end

    update_asset_workflow_state!(user:)
  end

  def trigger_unpublish!(user: nil)
    if published? && (!content.respond_to?(:can_unpublish?) || content&.can_unpublish?)
      if content_type == "Attachment"
        content.locked = true
        content.save!
      end
      unpublish
    end

    update_asset_workflow_state!(user:)
  end
end
