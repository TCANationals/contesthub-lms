# frozen_string_literal: true

#
# Copyright (C) 2013 - present Instructure, Inc.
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

# Dashboard activity and essential account email are independent delivery paths.
class NotificationMessageCreator
  include LocaleSelection

  PENDING_DUPLICATE_MESSAGE_WINDOW = 6.hours

  attr_accessor :notification, :asset, :to_user_channels, :message_data
  attr_reader :account

  # Options can include:
  #  :to_list - A list of Users, User IDs, and CommunicationChannels to send to
  #  :data - Options merged with Message options
  def initialize(notification, asset, options = {})
    @notification = notification
    @asset = asset
    @email = notification.security_email?
    @dashboard = notification.dashboard_activity?
    @to_user_channels = user_channels(options[:to_list]) if @email || @dashboard
    @message_data = options[:data]
    root_account_id = @message_data&.dig(:root_account_id)
    @account = Account.find_cached(root_account_id) if root_account_id
  end

  # Public: create and dispatch a message
  # for this notification, associated with the given asset, sent to the given recipients
  #
  # asset - what the message applies to. An assignment, a discussion, etc.
  # to_list - a list of who to send the message to. the list can contain Users, User ids, or CommunicationChannels
  # options - a hash of extra options to merge with the options used to build the Message
  #
  # Returns a list of the messages dispatched immediately
  def create_message
    return [] unless @email || @dashboard

    dashboard_messages = []
    immediate_messages = []

    @to_user_channels.each do |user, channels|
      # asset_applied_to is used for the asset (ie assignment, announcement)
      # to filter users out that do not apply to the notification like when a due
      # date is different for a specific user when using variable due dates.
      next unless (asset = asset_applied_to(user))

      user_locale = infer_locale(user:, context: user_asset_context(asset), ignore_browser_locale: true)
      I18n.with_locale(user_locale) do
        if @email
          channels.each do |channel|
            next unless channel.path_type == CommunicationChannel::TYPE_EMAIL

            channel.set_root_account_ids(persist_changes: true, log: true)
            immediate_messages << build_immediate_message_for(user, channel)
          end
        end
        dashboard_messages << build_dashboard_message_for(user) if @dashboard && !user.pre_registered?
      end
    end
    dispatch_immediate_messages(immediate_messages) unless immediate_messages.empty?
    dispatch_dashboard_messages(dashboard_messages)
    immediate_messages.concat(dashboard_messages)
  end

  private

  def build_immediate_message_for(user, channel)
    message_options = message_options_for(user)
    message = user.messages.build(message_options.merge(communication_channel: channel, to: channel.path))
    message&.parse!(root_account: @account)
    message.workflow_state = "bounced" if channel.bouncing?
    message
  end

  def dispatch_immediate_messages(messages)
    Message.transaction do
      # Cancel any that haven't been sent out for the same purpose
      cancel_pending_duplicate_messages if Rails.env.production? || ENV["RAILS_LOAD_CANCEL_PENDING_DUPLICATE_MESSAGES"]
      messages.each do |message|
        message.stage_without_dispatch!
        message.save!
      end
    end
    # we filter out bounced messages now that they have been saved.
    messages.select!(&:staged?)
    MessageDispatcher.batch_dispatch(messages)
    messages
  end

  def build_dashboard_message_for(user)
    message = user.messages.build(message_options_for(user).merge(to: "dashboard"))
    message.parse!(root_account: @account)
    message
  end

  def dispatch_dashboard_messages(messages)
    messages.each do |message|
      message.infer_defaults
      message.create_stream_items
    end
    messages
  end

  def user_channels(to_list)
    recipients = {}
    users_from_to_list(to_list).each do |user|
      recipients[user] = if @email
                           user.communication_channels.select do |channel|
                             channel.path_type == CommunicationChannel::TYPE_EMAIL && (channel.active? || user.email_channel == channel)
                           end
                         else
                           []
                         end
    end
    communication_channels_from_to_list(to_list).each do |channel|
      channels = recipients[channel.user] ||= []
      channels << channel if @email && !channels.include?(channel)
    end
    recipients
  end

  def users_from_to_list(to_list)
    to_list = [to_list] unless to_list.is_a? Enumerable

    to_users = []
    to_users += User.find(to_list.grep(Numeric).uniq)
    to_users += to_list.grep(User)
    to_users.uniq!

    to_users
  end

  def communication_channels_from_to_list(to_list)
    to_list = [to_list] unless to_list.is_a? Enumerable
    to_list.grep(CommunicationChannel).uniq
  end

  def asset_applied_to(user)
    if asset.respond_to?(:filter_asset_by_recipient)
      asset.filter_asset_by_recipient(@notification, user)
    else
      asset
    end
  end

  def message_options_for(user)
    user_asset = asset_applied_to(user)

    message_options = {
      subject: @notification.subject,
      notification: @notification,
      notification_name: @notification.name,
      user:,
      context: user_asset,
    }

    # can't just merge these because nil values need to be overwritten in a later merge
    message_options[:delay_for] = @notification.delay_for if @notification.delay_for
    message_options[:data] = @message_data if @message_data
    message_options
  end

  def user_asset_context(user_asset)
    if user_asset.is_a?(Context)
      user_asset
    elsif user_asset.respond_to?(:context)
      user_asset.context
    end
  end

  def cancel_pending_duplicate_messages
    first_start_time = start_time = PENDING_DUPLICATE_MESSAGE_WINDOW.ago
    final_end_time = Time.now.utc
    first_partition = Message.infer_partition_table_name("created_at" => first_start_time)

    @to_user_channels.each_key do |user|
      # a user's messages exist on the user's shard
      user.shard.activate do
        loop do
          end_time = start_time + 7.days
          end_time = final_end_time if end_time > final_end_time
          scope = Message
                  .in_partition("created_at" => start_time)
                  .where(notification_id: @notification)
                  .for(@asset)
                  .by_name(@notification.name)
                  .for_user(@to_user_channels.keys)
                  .cancellable
          start_partition = Message.infer_partition_table_name("created_at" => start_time)
          end_partition = Message.infer_partition_table_name("created_at" => end_time)
          if first_partition == start_partition &&
             start_partition == end_partition
            scope = scope.where(created_at: start_time..end_time)
            break_this_loop = true
          elsif start_time == first_start_time
            scope = scope.where("created_at>=?", start_time)
          elsif start_partition == end_partition
            scope = scope.where("created_at<=?", end_time)
            break_this_loop = true
            # else <no conditions; we're addressing the entire partition>
          end

          if Message.connection.table_exists?(start_partition)
            effected_record_count = scope.update_all(workflow_state: "cancelled")
            InstStatsd::Statsd.count("cancelled_duplicated_messages", effected_record_count)
          end

          break if break_this_loop

          start_time = end_time
        end
      end
    end
  end

end
