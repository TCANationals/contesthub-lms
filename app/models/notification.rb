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

class Notification < Switchman::UnshardedRecord
  include TextHelper

  TYPES_TO_SHOW_IN_FEED = [
    # Assignment
    "Assignment Created",
    "Assignment Changed",
    "Assignment Due Date Changed",
    "Assignment Due Date Override Changed",

    # Submissions / Grading
    "Assignment Graded",
    "Assignment Submitted Late",
    "Grade Weight Changed",
    "Group Assignment Submitted Late",

    # Testing
    "Show In Feed",
  ].freeze

  SECURITY_EMAIL_NAMES = [
    "Forgot Password",
    "Pseudonym Suspended After Failed Login",
    "Confirm Email Communication Channel",
    "Manually Created Access Token Created",
    "Access Token Created On Behalf Of User",
    "Access Token Deleted",
    "2fa"
  ].freeze

  has_many :messages
  before_save :infer_default_content

  validates :name, uniqueness: true

  after_create { self.class.reset_cache! }

  def self.all_cached
    @all ||= all.to_a.each(&:readonly!)
  end

  def self.find(id)
    (@all_by_id ||= all_cached.index_by(&:id))[id.to_i] or raise ActiveRecord::RecordNotFound
  end

  def self.reset_cache!
    @all = nil
    @all_by_id = nil
    if ::Rails.env.test? && !@checked_partition && !ActiveRecord::Base.in_migration
      Messages::Partitioner.process # might have fallen out of date - but we should only check if we're actually running notification specs
      @checked_partition = true
    end
  end

  def duplicate
    notification = clone
    notification.id = id
    notification.send(:remove_instance_variable, :@new_record)
    notification
  end

  def infer_default_content
    self.subject ||= t(:no_subject, "No Subject")
  end
  protected :infer_default_content

  # Public: create and dispatch a message
  #  for this notification, associated with the given asset, sent to the given recipients
  #
  # asset - what the message applies to. An assignment, etc.
  # to_list - a list of who to send the message to. the list can contain Users, User ids, or communication channels
  # options - a hash of extra options to merge with the options used to build the Message
  #
  def create_message(asset, to_list, options = {})
    preload_asset_roles_if_needed(asset)

    NotificationMessageCreator.new(self, asset, options.merge(to_list:)).create_message
  end

  TYPES_TO_PRELOAD_CONTEXT_ROLES = ["Assignment Created", "Assignment Due Date Changed"].freeze
  def preload_asset_roles_if_needed(asset)
    if TYPES_TO_PRELOAD_CONTEXT_ROLES.include?(name)
      case asset
      when Assignment
        ActiveRecord::Associations.preload(asset, :assignment_overrides)
        asset.context.preload_user_roles!
      when AssignmentOverride
        ActiveRecord::Associations.preload(asset.assignment, :assignment_overrides)
        asset.assignment.context.preload_user_roles!
      end
    end
  end

  def self.types_to_show_in_feed
    TYPES_TO_SHOW_IN_FEED
  end

  def show_in_feed?
    category == "TestImmediately" || Notification.types_to_show_in_feed.include?(name)
  end

  NON_DASHBOARD_CATEGORIES = %w[Migration Registration Summaries Alert].freeze

  def dashboard?
    NON_DASHBOARD_CATEGORIES.exclude?(category)
  end

  def dashboard_activity?
    dashboard? && show_in_feed?
  end

  def security_email?
    SECURITY_EMAIL_NAMES.include?(name)
  end

  def display_category
    category
  end
  def type_name
    category
  end

end
