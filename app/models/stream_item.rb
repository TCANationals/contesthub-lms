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

class StreamItem < ApplicationRecord
  serialize :data

  has_many :stream_item_instances
  has_many :users, through: :stream_item_instances
  belongs_to :context, polymorphic: %i[course account group assignment_override assignment]
  belongs_to :asset, polymorphic: %i[
    message
    submission
  ]
  validates :asset_type, :data, presence: true

  after_destroy :destroy_stream_item_instances
  attr_accessor :unread, :invalidate_immediately

  before_save :ensure_notification_category

  def ensure_notification_category
    if asset_type == "Message"
      self.notification_category ||= get_notification_category
    end
  end

  def get_notification_category
    self["data"]["notification_category"] || data.notification_category
  end

  def self.reconstitute_ar_object(type, data)
    return nil unless data

    data = data.with_indifferent_access
    type = data["type"] || type
    res = type.constantize.new

    case type
    when "Submission"
      data["body"] = nil
    end
    if data.key?("users")
      users = data.delete("users")
      users = users.map { |user| reconstitute_ar_object("User", user) }
      res.association(:users).target = users
    end
    data = res.class.attributes_builder.build_from_database(data) # @attributes is now an AttributeSet

    res.instance_variable_set(:@attributes, data)
    res.instance_variable_set(:@attributes_cache, {})
    res.instance_variable_set(:@new_record, false) if data["id"]

    # the after_find from NotificationPreloader won't get triggered
    if res.respond_to?(:preload_notification) && res["notification_id"]
      res.preload_notification
    end

    res
  end

  def data(viewing_user_id = nil)
    # reconstitute AR objects
    @ar_data ||= shard.activate do
      self.class.reconstitute_ar_object(asset_type, super())
    end
    res = @ar_data

    if viewing_user_id && res.respond_to?(:user_id)
      res.user_id ||= viewing_user_id
    end
    res
  end

  def prepare_user(user)
    res = user.attributes.slice("id", "name", "short_name")
    res["short_name"] ||= res["name"]
    res
  end

  def regenerate!(obj = nil)
    obj ||= asset
    return nil if asset_type == "Message" && asset_id.nil?

    if !obj || (obj.respond_to?(:workflow_state) && obj.workflow_state == "deleted")
      destroy
      return nil
    end
    res = generate_data(obj)
    save
    res
  end

  def self.delete_all_for(root_asset, asset)
    item = StreamItem.where(asset_type: root_asset.first, asset_id: root_asset.last).first
    # if this is a sub-message, regenerate instead of deleting
    if root_asset != asset
      item.try(:regenerate!)
      return
    end
    # Can't use delete_all here, since we need the destroy to fire and delete
    # the StreamItemInstances as well.
    item.try(:destroy)
  end

  def generate_data(object)
    self.context ||= object.try(:context) unless object.is_a?(Message)

    case object
    when Message
      res = object.attributes
      res["notification_category"] = object.notification_display_category
      if !object.context.is_a?(Context) && object.context_context
        self.context = object.context_context
      end
    when Submission
      res = object.attributes
      res.delete "body" # this can be pretty large, and we don't display it
      res["assignment"] = object.assignment.attributes.slice("id", "title", "due_at", "points_possible", "submission_types", "group_category_id")
      res[:course_id] = object.context.id
    else
      raise "Unexpected stream item type: #{object.class}"
    end
    if context_type
      res["context_short_name"] = Rails.cache.fetch(["short_name_lookup", "#{context_type.underscore}_#{context_id}"].cache_key) do
        self.context.try(:short_name) || ""
      end
    end
    res["type"] = object.class.to_s
    res["user_short_name"] = object.try(:user)&.short_name

    if self.class.new_message?(object)
      self.asset_type = "Message"
      self.asset_id = nil
    else
      self.asset = object
    end
    self.data = res
  end

  def self.generate_or_update(object)
    # we can't coalesce messages that weren't ever saved to the DB
    unless new_message?(object)
      item = object.stream_item
      # prepopulate the reverse association
      object.stream_item = item
      item&.regenerate!(object)
      return item if item
    end

    item = new
    item.generate_data(object)
    item.insert(on_conflict: -> { item = object.reload.stream_item })

    # prepopulate the reverse association
    # (mostly useful for specs that regenerate stream items
    #  multiple times without reloading the asset)
    object.stream_item = item unless new_message?(object)

    item
  end

  def self.generate_all(object, user_ids)
    user_ids ||= []
    user_ids.uniq!
    return [] if user_ids.empty?

    # Make the StreamItem
    object = root_object(object)
    res = StreamItem.generate_or_update(object)
    return [] if res.nil?

    l_context_type = res.context_type
    Shard.partition_by_shard(user_ids) do |user_ids_subset|
      # these need to be determined per shard
      # hence the local caching inside the partition block
      l_context_id = res.context_id
      stream_item_id = res.id

      # do the bulk insert in user id order to avoid locking problems on postges < 9.3 (foreign keys)
      user_ids_subset.sort!

      user_ids_subset.each_slice(500) do |sliced_user_ids|
        inserts = sliced_user_ids.map do |user_id|
          {
            stream_item_id:,
            user_id:,
            hidden: false,
            workflow_state: object_unread_for_user(object, user_id),
            context_type: l_context_type,
            context_id: l_context_id,
          }
        end
        # set the hidden flag if this submission is not posted
        if object.is_a?(Submission) && (!object.posted? || object.assignment.suppress_assignment?) && (owner_insert = inserts.detect { |i| i[:user_id] == object.user_id })
          owner_insert[:hidden] = true
        end

        StreamItemInstance.where(stream_item_id:, user_id: sliced_user_ids).delete_all
        StreamItemInstance.insert_all(inserts)

        # reset caches manually because the observer wont trigger off of the above mass inserts
        sliced_user_ids.each do |user_id|
          StreamItemCache.invalidate_recent_stream_items(user_id, l_context_type, l_context_id)
        end

        # touch all the users to invalidate the cache
        User.where(id: sliced_user_ids).touch_all_skip_locked
      end
    end

    [res]
  end

  def self.root_object(object)
    case object
    when SubmissionComment
      object.submission
    else
      object
    end
  end

  def self.object_unread_for_user(object, user_id)
    object.read_state(user_id) if object.is_a?(Submission)
  end

  def self.update_read_state_for_asset(asset, new_state, user_id)
    if (item = asset.stream_item)
      Shard.shard_for(user_id).activate do
        StreamItemInstance.where(user_id:, stream_item_id: item).first&.update_attribute(:workflow_state, new_state)
      end
    end
  end

  # call destroy_stream_items using a before_date based on the global setting
  def self.destroy_stream_items_using_setting
    ttl = Setting.get("stream_items_ttl", 4.weeks).to_i.seconds.ago
    # we pass false for the touch_users argument, on the assumption that these
    # stream items that we delete aren't visible on the user's dashboard anymore
    # anyway, so there's no need to invalidate all the caches.
    destroy_stream_items(ttl, touch_users: false)
  end

  # delete old stream items and the corresponding instances before a given date
  # returns the number of destroyed stream items
  def self.destroy_stream_items(before_date, touch_users: true)
    user_ids = Set.new
    count = 0

    scope = where("updated_at<?", before_date)
            .preload(:context)
            .limit(1000)
    scope = scope.preload(:stream_item_instances) if touch_users

    while true
      batch = scope.reload.to_a
      batch.each do |item|
        count += 1
        if touch_users
          user_ids.add(item.stream_item_instances.map(&:user_id))
        end

        # this will destroy the associated stream_item_instances as well
        item.invalidate_immediately = true
        item.destroy
      end
      break if batch.empty?
    end

    unless user_ids.empty?
      # touch all the users to invalidate the cache
      User.where(id: user_ids.to_a).touch_all
    end

    GuardRail.activate(:deploy) do
      Shard.current.database_server.unguard do
        StreamItem.vacuum
        StreamItemInstance.vacuum
        unless Rails.env.test?
          ActiveRecord::Base.connection_pool.disconnect!
        end
      end
    end

    count
  end

  scope :before, ->(id) { where("id<?", id).order(updated_at: :desc).limit(21) }
  scope :after, ->(start_at) { where("updated_at>?", start_at).order(updated_at: :desc).limit(21) }

  def associated_shards
    if self.context.try(:respond_to?, :associated_shards)
      self.context.associated_shards
    elsif data.respond_to?(:associated_shards)
      data.associated_shards
    else
      [shard]
    end
  end

  def self.new_message?(object)
    object.is_a?(Message) && object.new_record?
  end

  def destroy_stream_item_instances
    stream_item_instances.preload(:context).shard(self).activate do |scope|
      user_ids = scope.pluck(:user_id)
      if !invalidate_immediately && user_ids.count > 100
        StreamItemCache.delay_if_production(priority: Delayed::LOW_PRIORITY)
                       .invalidate_all_recent_stream_items(user_ids, context_type, context_id)
      else
        StreamItemCache.invalidate_all_recent_stream_items(user_ids, context_type, context_id)
      end
      scope.in_batches(of: 10_000).delete_all
      nil
    end
  end
end
