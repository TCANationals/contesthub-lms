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

class Group < ApplicationRecord
  include Context
  include Workflow

  cattr_accessor :MAX_VARIANTS_PER_TAG_CATEGORY
  self.MAX_VARIANTS_PER_TAG_CATEGORY = 10

  validates :context_id, :context_type, :account_id, :root_account_id, :workflow_state, :uuid, presence: true

  validates :sis_source_id, uniqueness: { scope: :root_account }, allow_nil: true

  attr_readonly :non_collaborative
  validate :validate_non_collaborative_constraints

  # use to skip queries in can_participate?, called by policy block
  attr_accessor :can_participate

  has_many :group_memberships, -> { where("group_memberships.workflow_state='accepted'") }, dependent: :destroy
  has_many :users, -> { where("users.workflow_state<>'deleted'") }, through: :group_memberships
  has_many :participating_group_memberships, -> { where(workflow_state: "accepted") }, class_name: "GroupMembership"
  has_many :participating_users, source: :user, through: :participating_group_memberships
  belongs_to :context, polymorphic: [:course, { context_account: "Account" }]
  belongs_to :group_category
  belongs_to :account
  belongs_to :root_account, class_name: "Account", inverse_of: :all_groups
  has_many :assignment_overrides, as: :set, dependent: :destroy
  has_many :attachments, as: :context, inverse_of: :context, dependent: :destroy, extend: Attachment::FindInContextAssociation
  has_many :active_images, -> { where("attachments.file_state<>'deleted' AND attachments.content_type LIKE 'image%'").order("attachments.display_name").preload(:thumbnail) }, as: :context, inverse_of: :context, class_name: "Attachment"
  has_many :active_assignments, -> { where("assignments.workflow_state<>'deleted'") }, as: :context, inverse_of: :context, class_name: "Assignment"
  has_many :all_attachments, as: "context", class_name: "Attachment"
  has_many :folders, -> { order("folders.name") }, as: :context, inverse_of: :context, dependent: :destroy
  has_many :active_folders, -> { where("folders.workflow_state<>'deleted'").order("folders.name") }, class_name: "Folder", as: :context, inverse_of: :context
  has_many :submissions_folders, -> { where.not(folders: { submission_context_code: nil }) }, as: :context, inverse_of: :context, class_name: "Folder"
  has_many :messages, as: :context, inverse_of: :context, dependent: :destroy
  has_many :media_objects, as: :context, inverse_of: :context
  has_many :content_migrations, as: :context, inverse_of: :context
  has_many :content_exports, as: :context, inverse_of: :context
  has_many :usage_rights, as: :context, inverse_of: :context, class_name: "UsageRights", dependent: :destroy
  belongs_to :avatar_attachment, class_name: "Attachment"
  has_many :favorites, as: :context, inverse_of: :context, dependent: :destroy

  before_validation :ensure_defaults
  before_save :update_max_membership_from_group_category

  after_save :touch_context, if: :saved_change_to_workflow_state?

  after_update :clear_cached_short_name, if: :saved_change_to_name?

  delegate :time_zone, to: :context
  delegate :usage_rights_required?, to: :context
  include StickySisFields

  are_sis_sticky :name

  validates_each :name do |record, attr, value|
    if value.blank?
      record.errors.add attr, t(:name_required, "Name is required")
    elsif value.length > maximum_string_length
      record.errors.add attr, t(:name_too_long, "Enter a shorter group name")
    end
  end

  validates_each :max_membership do |record, attr, value|
    next if value.nil?

    record.errors.add attr, t(:greater_than_1, "Must be greater than 1") unless value.to_i > 1
  end

  def includes_user?(user, membership_scope = group_memberships)
    return false if user.nil? || user.new_record?

    membership_scope.where(user_id: user).exists?
  end

  alias_method :participating_users_association, :participating_users

  def participating_users(user_ids = nil)
    if user_ids
      participating_users_association.where(id: user_ids)
    else
      participating_users_association
    end
  end

  def participating_users_in_context(user_ids = nil, sort: false, include_inactive_users: false)
    users = participating_users(user_ids)
    users = users.order_by_sortable_name if sort
    return users unless !include_inactive_users && (context.is_a? Course)

    User.where(id: context.enrollments.active_or_pending_by_date.where(user_id: users.pluck(:id)).select(:user_id))
  end

  def all_real_students
    return context.all_real_students.where(users: { id: group_memberships.select(:user_id) }) if context.respond_to? :all_real_students

    users
  end

  def all_real_student_enrollments
    return context.all_real_student_enrollments.where(user_id: group_memberships.select(:user_id)) if context.respond_to? :all_real_student_enrollments

    group_memberships
  end

  def full?
    limit = max_membership || group_category&.group_limit
    limit && participating_users.size >= limit
  end

  def update_max_membership_from_group_category
    if (!max_membership || max_membership == 0) && group_category&.group_limit
      self.max_membership = group_category.group_limit
    end
  end

  def participants(_opts = {})
    participating_users.distinct.all
  end

  def context_code
    raise "DONT USE THIS, use .short_name instead" unless Rails.env.production?
  end

  def inactive?
    context.deleted? || (context.is_a?(Course) && context.inactive?)
  end

  def context_available?
    return false unless context

    case context
    when Course
      context.available? && (!context.respond_to?(:concluded?) || !context.concluded?)
    else
      true
    end
  end

  def membership_for_user(user)
    group_memberships.where(user_id: user).first if user
  end

  def has_member?(user)
    return false unless user.present?

    if group_memberships.loaded?
      group_memberships.to_a.find { |gm| gm.accepted? && gm.user_id == user.id }
    else
      participating_group_memberships.where(user_id: user).first
    end
  end

  def submission?
    if context_type == "Course"
      assignments = Assignment.for_group_category(group_category_id).active
      return Submission.active.where(group_id: id, assignment_id: assignments).exists?
    end
    false
  end

  def short_name
    name
  end

  def self.ids_by_student_by_assignment(student_ids, assignment_ids)
    GroupMembership.for_assignments(assignment_ids)
                   .for_students(student_ids)
                   .pluck("assignments.id", "group_memberships.group_id", "group_memberships.user_id")
                   .each_with_object({}) do |(assignment_id, group_id, user_id), acc|
                     acc[assignment_id] ||= {}
                     acc[assignment_id][user_id] = group_id
                   end
  end

  def self.find_all_by_context_code(codes)
    ids = codes.filter_map { |c| c.match(/\Agroup_(\d+)\z/)&.[](1) }
    Group.find(ids)
  end

  # Returns a Set of group IDs that should be hidden from the given user
  # due to course section restrictions.
  def self.ids_hidden_by_section_restriction(candidate_group_ids, user, course)
    return Set.new if candidate_group_ids.empty?

    membership_pairs = GroupMembership.active
                                      .joins(:user)
                                      .where(group_id: candidate_group_ids)
                                      .where("users.workflow_state<>'deleted'")
                                      .pluck(:group_id, :user_id)

    user_member_group_ids = membership_pairs.filter_map { |(gid, uid)| gid if uid == user.id }.to_set

    group_member_scope = GroupMembership.active
                                        .joins(:user)
                                        .where(group_id: candidate_group_ids)
                                        .where("users.workflow_state<>'deleted'")
                                        .select(:user_id)

    enrolled_user_ids = course.enrollments
                              .active_or_pending
                              .where(user_id: group_member_scope)
                              .distinct
                              .pluck(:user_id)
                              .to_set
    enrolled_user_ids << user.id

    members_by_group = Hash.new { |h, k| h[k] = Set.new }
    membership_pairs.each do |(gid, uid)|
      members_by_group[gid] << uid if enrolled_user_ids.include?(uid)
    end
    # The viewer must appear in every group's set because the section check
    # asks: "is there a section common to all members AND the viewer?"
    candidate_group_ids.each { |gid| members_by_group[gid] << user.id }

    student_section_pairs = Enrollment
                            .where(
                              type: %w[StudentEnrollment StudentViewEnrollment],
                              course_section_id: course.course_sections.active.select(:id),
                              user_id: enrolled_user_ids
                            )
                            .merge(Enrollment.active_or_pending)
                            .pluck(:user_id, :course_section_id)

    sections_by_user = Hash.new { |h, k| h[k] = Set.new }
    student_section_pairs.each { |(uid, sid)| sections_by_user[uid] << sid }

    hidden = Set.new
    candidate_group_ids.each do |gid|
      next if user_member_group_ids.include?(gid)

      hidden << gid unless shares_any_section?(members_by_group[gid], sections_by_user)
    end
    hidden
  end

  def self.shares_any_section?(user_ids, sections_by_user)
    common_sections = user_ids.map { |uid| sections_by_user[uid] }.reduce(:&)
    common_sections&.any? || false
  end
  private_class_method :shares_any_section?

  def self.not_in_group_sql_fragment(groups)
    return nil if groups.empty?

    sanitize_sql([<<~SQL.squish, groups])
      NOT EXISTS (SELECT * FROM #{GroupMembership.quoted_table_name} gm
      WHERE gm.user_id = users.id AND
      gm.workflow_state != 'deleted' AND
      gm.group_id IN (?))
    SQL
  end

  workflow do
    state :available
    state :deleted
  end

  def active?
    available?
  end

  alias_method :destroy_permanently!, :destroy
  def destroy
    self.workflow_state = "deleted"
    self.deleted_at = Time.now.utc

    if non_collaborative?
      remove_active_overrides
    end

    save
  end

  def restore
    self.workflow_state = "available"
    self.deleted_at = nil
    save!
  end

  Bookmarker = BookmarkedCollection::SimpleBookmarker.new(Group, :name, :id)

  scope :active, -> { where("groups.workflow_state<>'deleted'") }
  scope :context_active, lambda {
    left_joins(:course).where(
      "courses.workflow_state IS NULL OR courses.workflow_state NOT IN ('deleted', 'completed')"
    )
  }
  scope :collaborative, -> { where(non_collaborative: false) }
  scope :non_collaborative, -> { where(non_collaborative: true) }
  scope :by_name, -> { order(Bookmarker.order_by) }
  scope :uncategorized, -> { where(groups: { group_category_id: nil }) }

  def full_name
    res = before_label(name) + " "
    res += context.try(:course_code) || context.name if context
    res
  end

  # this method is idempotent
  def add_user(user, workflow_state = "accepted")
    return nil unless user

    member = nil
    GroupMembership.unique_constraint_retry do
      member = group_memberships.find_or_create_by(user:) do |membership|
        membership.workflow_state = workflow_state
      end
    end
    # permissions for this user in the group are probably different now
    clear_permissions_cache(user)
    member
  end

  def set_users(users)
    user_ids = users.map(&:id)
    memberships = []
    transaction do
      group_memberships.where.not(user_id: user_ids).destroy_all
      users.each do |user|
        memberships << add_user(user)
      end
    end
    memberships
  end

  def broadcast_data
    if context_type == "Course"
      { course_id: context_id, root_account_id: }
    else
      {}
    end
  end

  def bulk_add_users_to_differentiation_tag(user_ids, options = {})
    # filter out duplicate user_ids, a user can only be in a differentiation tag once
    user_ids = user_ids.uniq
    return [] if user_ids.empty?

    old_group_memberships = group_memberships.where(user_id: user_ids).to_a
    bulk_upsert_group_memberships(user_ids, options)
    all_group_memberships = group_memberships.where(user_id: user_ids)
    all_group_memberships - old_group_memberships
  end

  def bulk_upsert_group_memberships(user_ids, options = {})
    return if user_ids.empty?

    current_time = Time.zone.now
    base_options = {
      group_id: id,
      workflow_state: "accepted",
      created_at: current_time,
      updated_at: current_time,
      root_account_id:
    }.merge(options)

    upsert_data = user_ids.map do |user_id|
      base_options.merge(user_id:, uuid: CanvasSlug.generate_securish_uuid)
    end

    upsert_data.each_slice(1000) do |batch|
      GroupMembership.upsert_all(
        batch,
        unique_by: [:group_id, :user_id]
      )
    end
  end

  def bulk_add_users_to_group(users, options = {})
    return if users.empty?

    user_ids = users.map(&:id)
    old_group_memberships = group_memberships.where(user_id: user_ids).to_a
    bulk_insert_group_memberships(users, options)
    all_group_memberships = group_memberships.where(user_id: user_ids)
    new_group_memberships = all_group_memberships - old_group_memberships
    new_group_memberships.sort_by!(&:user_id)
    users.sort_by!(&:id)
    User.clear_cache_keys(user_ids, :groups)
    users.each { |user| clear_permissions_cache(user) }

    if context_available?
      notification_name = options[:notification_name] || "New Context Group Membership"
      notification = BroadcastPolicy.notification_finder.by_name(notification_name)

      users.each_with_index do |user, index|
        BroadcastPolicy.notifier.delay(priority: Delayed::LOW_PRIORITY)
                       .send_notification(
                         new_group_memberships[index],
                         notification_name.parameterize.underscore.to_sym,
                         notification,
                         [user],
                         broadcast_data
                       )
      end
    end
    new_group_memberships
  end

  def bulk_insert_group_memberships(users, options = {})
    current_time = Time.zone.now
    options = {
      group_id: id,
      workflow_state: "accepted",
      created_at: current_time,
      updated_at: current_time,
      root_account_id:
    }.merge(options)
    GroupMembership.bulk_insert(users.map do |user|
      options.merge({ user_id: user.id, uuid: CanvasSlug.generate_securish_uuid })
    end)
  end

  def peer_groups
    return Group.none unless group_category

    group_category.groups.where.not(id: id)
  end

  def ensure_defaults
    self.name ||= CanvasSlug.generate_securish_uuid
    self.uuid ||= CanvasSlug.generate_securish_uuid
    self.group_category ||= context.group_categories.active.find_or_create_by!(name: t("Teams")) if context
    self.non_collaborative = group_category.non_collaborative if group_category && !non_collaborative_changed?
    set_default_account
  end
  private :ensure_defaults

  def set_default_account
    case context
    when Course
      self.account = context.account
    when Account
      self.account = context
    end
  end

  # update root account when account changes
  def account=(new_account)
    self.account_id = new_account.id
  end

  def account_id=(new_account_id)
    super
    if account_id_changed?
      self.root_account = reload_account&.root_account
    end
  end

  # if you modify this set_policy block, note that we've denormalized this
  # permission check for efficiency -- see User#cached_contexts
  set_policy do
    given { |user| !non_collaborative? && user && can_participate?(user) && has_member?(user) }
    can :participate, :manage_files_add, :manage_files_edit, :manage_files_delete

    given { |user, session| !non_collaborative? && (context.is_a?(Account) || context&.grants_right?(user, session, :read) || false) }

    use_additional_policy do
      given { |user| user && has_member?(user) }
      can %i[
        read
        read_roster
        view_unpublished_items
        read_files
      ]

      given { |user, session| context&.grants_right?(user, session, :participate_as_student) }
      can :participate_as_student

      given do |user, session|
        context.grants_right?(user, session, :manage_groups_add)
      end
      can %i[read read_files create]

      # permissions to update a group and manage actions within the context of a group
      given do |user, session|
        context.grants_right?(user, session, :manage_groups_manage)
      end
      can %i[
        read
        update
        manage
        allow_course_admin_actions
        manage_files_add
        manage_files_edit
        manage_files_delete
        manage_students
        read_roster
        view_unpublished_items
        read_files
      ]

      given do |user, session|
        context.grants_right?(user, session, :manage_groups_delete)
      end
      can %i[read read_files delete]

      given { |user, session| context&.grants_right?(user, session, :read_as_admin) }
      can %i[read_as_admin read read_roster read_files]

      given { |user, session| context&.grants_right?(user, session, :read_sis) }
      can :read_sis

      given { |user, session| context&.grants_right?(user, session, :view_user_logins) }
      can :view_user_logins

      given { |user, session| context&.grants_right?(user, session, :read_email_addresses) }
      can :read_email_addresses
    end

    ##################### Non-Collaborative Group Permission Block ##########################
    # Permissions for non-collaborative groups
    # Conditions:
    # - The group is non-collaborative (`non_collaborative?`)
    # - The context grants read permission
    # - The context grants any manage_tag rights
    given { |user, session| non_collaborative? && context&.grants_right?(user, session, :read) && context.grants_any_right?(user, session, *RoleOverride::GRANULAR_MANAGE_TAGS_PERMISSIONS) }
    use_additional_policy do
      # Base permissions for non-collaborative groups
      given { |user| user }
      can :read,
          :read_roster

      # Permission to manage/update the group
      # Conditions:
      # - A valid user is present
      # - The context grants manage_tags_manage right
      given { |user, session| user && context&.grants_right?(user, session, :manage_tags_manage) }
      can :update,
          :manage,
          :allow_course_admin_actions,
          :manage_students

      # Permission to delete the group
      # Conditions:
      # - A valid user is present
      # - The context grants manage_tags_manage right
      given { |user, session| user && context.grants_right?(user, session, :manage_tags_delete) }
      can :delete

      # Permission to create the group
      # Conditions:
      # - A valid user is present
      # - The context grants manage_tags_add right
      given { |user, session| user && context.grants_right?(user, session, :manage_tags_add) }
      can :create

      given { |user, session| context&.grants_right?(user, session, :read_as_admin) }
      can :read_as_admin

      given { |user, session| context&.grants_right?(user, session, :read_sis) }
      can :read_sis

      given { |user, session| context&.grants_right?(user, session, :view_user_logins) }
      can :view_user_logins

      given { |user, session| context&.grants_right?(user, session, :read_email_addresses) }
      can :read_email_addresses
    end
  end

  def users_visible_to(user, opts = {})
    return users.none unless grants_right?(user, :read)

    opts[:include_inactive] ? users : participating_users_in_context
  end

  # Helper needed by several permissions, use grants_right?(user, :participate)
  def can_participate?(user)
    return true if can_participate
    return false unless user.present? && context.present?

    case context
    when Course
      return context.enrollments.not_fake.where(user_id: user.id).active_by_date.exists?
    when Account
      return context.root_account.user_account_associations.where(user_id: user.id).exists?
    end
    false
  end

  def eligible_member?(user)
    if context.is_a?(Course)
      context.enrollments.not_fake.except(:preload).where(user_id: user.id).exists?
    else
      can_participate?(user)
    end
  end

  def is_a_context?
    true
  end

  def members_json_cached
    Rails.cache.fetch(["group_members_json", self].cache_key) do
      users.map { |u| u.group_member_json(context) }
    end
  end

  def members_count_cached
    Rails.cache.fetch(["group_members_count", self].cache_key) do
      members_json_cached.length
    end
  end

  def members_count
    participating_group_memberships.count
  end

  def quota
    storage_quota || account.default_group_storage_quota || self.class.default_storage_quota
  end

  def self.default_storage_quota
    Setting.get("group_default_quota", 50.decimal_megabytes.to_s).to_i
  end

  def storage_quota_mb
    quota / 1.decimal_megabytes
  end

  def storage_quota_mb=(val)
    self.storage_quota = val.try(:to_i).try(:decimal_megabytes)
  end

  def self.serialization_excludes
    [:uuid]
  end

  def allow_media_comments?
    true
  end

  def as_json(options = nil)
    json = super
    if json && json["group"]
      # remove anything coming automatically from deprecated db column
      json["group"].delete("category")
      if self.group_category
        # put back version from association
        json["group"]["group_category"] = self.group_category.name
      end
    end
    json
  end

  def associated_shards
    [Shard.default]
  end

  # Public: Determine whether a feature is enabled, deferring to the group's context.
  #
  # Returns a boolean.
  def feature_enabled?(feature)
    # shouldn't matter, but most specs create anonymous (contextless) groups :(
    return false if context.nil?

    context.feature_enabled?(feature)
  end

  def grading_periods?
    !!context.try(:grading_periods?)
  end

  def content_exports_visible_to(user)
    content_exports.where(user_id: user)
  end

  def account_chain(include_site_admin: false, include_federated_parent: false)
    @account_chain ||= Account.account_chain(account_id).freeze

    # This implicitly includes add_federated_parent_to_chain
    if include_site_admin
      return @account_chain_with_site_admin ||= Account.add_site_admin_to_chain!(@account_chain.dup).freeze
    end

    if include_federated_parent
      return @account_chain_with_federated_parent ||= Account.add_federated_parent_to_chain!(@account_chain.dup).freeze
    end

    @account_chain
  end

  def sortable_name
    name
  end

  ##
  # Returns a boolean describing if the user passed in has marked this group
  # as a favorite.
  def favorite_for_user?(user)
    user.favorites.where(context_type: "Group", context_id: self).exists?
  end

  def submissions_folder(_course = nil)
    return @submissions_folder if @submissions_folder

    Folder.unique_constraint_retry do
      @submissions_folder = folders.where(parent_folder_id: Folder.root_folders(self).first, submission_context_code: "root")
                                   .first_or_create!(name: I18n.t("Submissions"))
    end
  end

  def grading_standard_or_default
    if context.respond_to?(:grading_standard_or_default)
      context.grading_standard_or_default
    else
      GradingStandard.default_instance
    end
  end

  def block_content_editor_enabled?
    if context.is_a?(Course)
      context.block_content_editor_enabled?
    else
      false
    end
  end

  private

  def remove_active_overrides
    assignment_overrides&.each(&:destroy)
  end

  def validate_non_collaborative_constraints
    if non_collaborative?
      errors.add(:base, "Non-collaborative groups must belong to a course") unless context_type == "Course"
      errors.add(:base, "Variant limit reached for tag") if (new_record? || group_category_id_changed?) && Group.active.non_collaborative.where(group_category_id:).count >= self.MAX_VARIANTS_PER_TAG_CATEGORY
      errors.add(:base, "You have reached the tag limit for this course") if new_record? && self.group_category.max_diff_tag_validation_count >= GroupCategory.MAX_DIFFERENTIATION_TAG_PER_COURSE
    end

    if group_category && non_collaborative != group_category.non_collaborative
      errors.add(:base, "Group non_collaborative status must match its category")

    end
  end
end
