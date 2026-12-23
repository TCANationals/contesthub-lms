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

class GroupMembership < ApplicationRecord
  include Workflow
  extend RootAccountResolver

  belongs_to :group
  belongs_to :user

  validates :group_id, :user_id, :workflow_state, :uuid, presence: true
  validates :workflow_state, inclusion: { in: %w[accepted deleted] }
  before_validation :assign_uuid
  validate :validate_within_group_limit

  before_save :capture_old_group_id

  after_save :ensure_mutually_exclusive_membership
  after_save :touch_groups
  after_save :invalidate_user_membership_cache
  after_commit :update_cached_due_dates
  after_destroy :touch_groups
  after_destroy :invalidate_user_membership_cache

  scope :include_user, -> { preload(:user) }

  scope :active, -> { where(group_memberships: { workflow_state: "accepted" }) }
  scope :active_for_context_and_users, lambda { |context, users|
    joins(:group).active.where(user_id: users, groups: { context_id: context, workflow_state: "available" })
  }

  scope :for_assignments, lambda { |ids|
    active.joins(group: { group_category: :assignments })
          .merge(Group.active)
          .merge(GroupCategory.active)
          .merge(Assignment.active).where(assignments: { id: ids })
  }

  scope :for_collaborative_groups, -> { joins(:group).merge(Group.collaborative) }
  scope :for_non_collaborative_groups, -> { joins(:group).merge(Group.non_collaborative) }

  scope :for_students, ->(ids) { where(user_id: ids) }

  resolves_root_account through: :group

  alias_method :context, :group

  def assign_uuid
    self.uuid ||= CanvasSlug.generate_securish_uuid
  end
  protected :assign_uuid

  def ensure_mutually_exclusive_membership
    return unless group
    return if deleted?

    GroupMembership.active.where(group_id: group.peer_groups, user_id:).destroy_all
  end
  protected :ensure_mutually_exclusive_membership

  def validate_within_group_limit
    if new_record? && group.full?
      errors.add(:group_id, t("errors.group_full", "The group is full."))
    end
  end
  protected :validate_within_group_limit

  attr_accessor :old_group_id

  def capture_old_group_id
    self.old_group_id = group_id_was if group_id_changed?
    true
  end
  protected :capture_old_group_id

  def update_cached_due_dates
    return unless update_cached_due_dates?

    assignments = []
    wiki_pages = []
    quizzes = []
    context_modules = []

    if group.non_collaborative
      overrides = AssignmentOverride.active.where(set_type: "Group", set_id: group.id)
      assignments += overrides.where.not(assignment_id: nil).pluck(:assignment_id)
      wiki_pages += overrides.where.not(wiki_page_id: nil).pluck(:wiki_page_id)
      quizzes += overrides.where.not(quiz_id: nil).pluck(:quiz_id)
      context_modules += overrides.where.not(context_module_id: nil).pluck(:context_module_id)
    else
      assignments += Assignment.where(context_type: group.context_type, context_id: group.context_id)
                                        .where(group_category_id: group.group_category_id).pluck(:id)
    end

    process_cache_for_assignments(assignments)

    RequestCache.clear if RequestCache.instance_variable_get(:@enabled)

    process_cache_for_wiki_pages(wiki_pages)
    process_cache_for_quizzes(quizzes)
    process_cache_for_context_modules(context_modules)

    User.touch_and_clear_cache_keys([user], :groups, :todo_list, :submissions, :potential_unread_submission_ids)
  end

  def touch_groups
    groups_to_touch = [group_id]
    groups_to_touch << old_group_id if old_group_id
    Group.where(id: groups_to_touch).touch_all
  end
  protected :touch_groups

  workflow do
    state :accepted
    state :deleted
  end
  alias_method :active?, :accepted?

  def self.serialization_excludes
    [:uuid]
  end

  # true iff 'active' and the pair of user and group's course match one of the
  # provided enrollments
  def active_given_enrollments?(enrollments)
    accepted? && (!group.context.is_a?(Course) ||
     enrollments.any? { |e| e.user == user && e.course == group.context })
  end

  def invalidate_user_membership_cache
    user.clear_cache_key(:groups, :todo_list, :submissions, :potential_unread_submission_ids)
  end

  alias_method :destroy_permanently!, :destroy
  def destroy
    self.workflow_state = "deleted"
    save!
  end

  set_policy do
    given do |user, session|
      user && self.user && group && !group.non_collaborative? &&
        group.grants_right?(user, session, :manage) && group.eligible_member?(self.user)
    end
    can :create

    # user can read group membership if they can read its group's roster
    given { |user, session| user && group && !group.non_collaborative? && group.grants_right?(user, session, :read_roster) }
    can :read

    given { |user, session| user && group && !group.non_collaborative? && group.grants_right?(user, session, :manage) }
    can :delete

    ##################### Non-Collaborative Group Permission Block ##########################
    # Permissions for non-collaborative group memberships
    given { |user| user && group&.non_collaborative? }
    use_additional_policy do
      given { |user, session| group.grants_right?(user, session, :create) }
      can :create

      given { |user, session| group.grants_right?(user, session, :read) }
      can :read

      given { |user, session| group.grants_right?(user, session, :update) }
      can :update

      given { |user, session| group.grants_right?(user, session, :delete) }
      can :delete
    end
  end

  def self.invalidate_visibility_caches_for_group(group, user_ids)
    return unless group.non_collaborative? && group.context_type == "Course"

    overrides = AssignmentOverride.active.where(set_type: "Group", set_id: group.id)
    wiki_pages = overrides.where.not(wiki_page_id: nil).pluck(:wiki_page_id)
    quizzes = overrides.where.not(quiz_id: nil).pluck(:quiz_id)
    context_modules = overrides.where.not(context_module_id: nil).pluck(:context_module_id)

    Array(user_ids).each do |user_id|
      process_wiki_page_visibility_cache(group, user_id, wiki_pages)
      process_quiz_visibility_cache(group, user_id, quizzes)
      process_module_visibility_cache(group, user_id, context_modules)
    end
  end

  def self.process_wiki_page_visibility_cache(group, user_id, wiki_pages)
    return if wiki_pages.empty?

    WikiPage.where(id: wiki_pages).touch_and_clear_cache_keys(:availability)
    active_ids = WikiPage.where(context_type: "Course", context_id: group.context_id, workflow_state: "active").pluck(:id)
    invalidate_visibility_cache(
      group:,
      user_id:,
      service_class: WikiPageVisibility::WikiPageVisibilityService,
      id_sets: [wiki_pages, active_ids].uniq,
      id_param: :wiki_page_ids
    )
  end
  private_class_method :process_wiki_page_visibility_cache

  def self.process_quiz_visibility_cache(group, user_id, quizzes)
    return if quizzes.empty?

    Quizzes::Quiz.where(id: quizzes).touch_and_clear_cache_keys(:availability)
    active_ids = Quizzes::Quiz.where(context_type: "Course", context_id: group.context_id, workflow_state: "available").pluck(:id)
    invalidate_visibility_cache(
      group:,
      user_id:,
      service_class: QuizVisibility::QuizVisibilityService,
      id_sets: [quizzes, active_ids].uniq,
      id_param: :quiz_ids
    )
  end
  private_class_method :process_quiz_visibility_cache

  def self.process_module_visibility_cache(group, user_id, context_modules)
    return if context_modules.empty?

    ContextModule.where(id: context_modules).touch_and_clear_cache_keys(:availability)
    active_ids = ContextModule.where(context_type: "Course", context_id: group.context_id, workflow_state: "active").pluck(:id)
    invalidate_visibility_cache(
      group:,
      user_id:,
      service_class: ModuleVisibility::ModuleVisibilityService,
      id_sets: [context_modules, active_ids].uniq,
      id_param: :context_module_ids
    )
  end
  private_class_method :process_module_visibility_cache

  def self.invalidate_visibility_cache(group:, user_id:, service_class:, id_sets:, id_param:)
    [true, false].each do |include_concluded|
      id_sets.each do |ids|
        service_class.invalidate_cache(
          :course_ids => [group.context_id],
          :user_ids => [user_id],
          id_param => ids,
          :include_concluded => include_concluded
        )
      end

      service_class.invalidate_cache(
        course_ids: [group.context_id],
        user_ids: [user_id],
        include_concluded:
      )
    end
  end
  private_class_method :invalidate_visibility_cache

  private

  def update_cached_due_dates?
    workflow_state_changed = previous_changes.key?(:workflow_state)

    workflow_state_changed && group.group_category_id && group.context_type == "Course"
  end

  def process_cache_for_assignments(assignments)
    return if assignments.empty?

    Submission.active.where(user_id: user.id, assignment_id: assignments)
              .update_all(workflow_state: :deleted, updated_at: Time.zone.now)

    AbstractAssignment.where(id: assignments).touch_and_clear_cache_keys(:availability)

    published_assignment_ids = Assignment.where(context_id: group.context_id, workflow_state: "published").pluck(:id)
    assignment_id_sets = [assignments, published_assignment_ids].uniq

    self.class.send(:invalidate_visibility_cache,
                    group:,
                    user_id: user.id,
                    service_class: AssignmentVisibility::AssignmentVisibilityService,
                    id_sets: assignment_id_sets,
                    id_param: :assignment_ids)

    SubmissionLifecycleManager.recompute_users_for_course(user.id, group.context_id, assignments)
  end

  def process_cache_for_wiki_pages(wiki_pages)
    self.class.send(:process_wiki_page_visibility_cache, group, user.id, wiki_pages)
  end

  def process_cache_for_quizzes(quizzes)
    self.class.send(:process_quiz_visibility_cache, group, user.id, quizzes)
  end

  def process_cache_for_context_modules(context_modules)
    self.class.send(:process_module_visibility_cache, group, user.id, context_modules)
  end
end
