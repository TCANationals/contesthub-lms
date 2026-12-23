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

describe NotificationMessageCreator do
  describe "#create_message" do
    it "sends a password reset only to the requested channel" do
      user = user_with_pseudonym(active_all: true)
      channel = user.email_channel
      communication_channel(user, username: "secondary@example.com", active_cc: true)
      notification = notification_model(name: "Forgot Password", category: "Registration")
      messages = described_class.new(notification, channel, to_list: [channel]).create_message
      expect(messages.map(&:to)).to eq [channel.path]
      expect(messages.first.body).to include(channel.confirmation_code)
      expect(messages.first.html_body).not_to include("/profile/communication")
    end

    it "does not queue grades, submissions or invitations even with an explicit email recipient" do
      assignment_model
      channel = communication_channel(user_model, active_cc: true)
      expect(MessageDispatcher).not_to receive(:batch_dispatch)
      ["Submission Graded", "Submission Comment", "Assignment Submitted", "Enrollment Invitation"].each do |name|
        notification = notification_model(name:, category: "Registration")
        expect(described_class.new(notification, @assignment, to_list: [channel]).create_message).to be_empty
      end
    end

    it "creates stream items without emailing users" do
      assignment_model
      user_model(workflow_state: "registered")
      communication_channel_model.confirm!
      notification_model(name: "Show In Feed")
      allow_any_instance_of(Message).to receive(:get_template).and_return("template")
      expect(MessageDispatcher).not_to receive(:batch_dispatch)
      expect(@user.stream_item_instances.count).to eq 0
      NotificationMessageCreator.new(@notification, @assignment, to_list: @user).create_message
      expect(@user.stream_item_instances.count).to eq 1
      si = @user.stream_item_instances.first.stream_item
      expect(si.asset_type).to eq "Message"
      expect(si.asset_id).to be_nil
    end

  end

  describe "#cancel_pending_duplicate_messages" do
    context "partitions" do
      let(:subject) { NotificationMessageCreator.new(Notification.new(name: "Forgot Password", category: "Registration"), nil) }
      let(:count_of_updated_record) { 10 }

      def set_up_stubs(start_time, *conditions)
        scope = class_double(Message)
        expect(Message).to receive(:in_partition).ordered.with("created_at" => start_time).and_return(scope)
        expect(scope).to receive(:where).ordered.and_return(scope)
        expect(scope).to receive(:for).ordered.and_return(scope)
        expect(scope).to receive(:by_name).ordered.and_return(scope)
        expect(scope).to receive(:for_user).ordered.and_return(scope)
        expect(scope).to receive(:cancellable).ordered.and_return(scope)
        unless conditions.empty?
          expect(scope).to receive(:where).with(*conditions).ordered.and_return(scope)
        end
        allow(Message.connection).to receive(:table_exists?).and_return(true)
        expect(scope).to receive(:update_all).ordered.and_return(count_of_updated_record)
        expect(InstStatsd::Statsd).to receive(:count).with("cancelled_duplicated_messages", count_of_updated_record)

        user = User.create!
        to_user_channels = Hash.new([].freeze)
        to_user_channels[user] = user.communication_channels
        subject.instance_variable_set(:@to_user_channels, to_user_channels)
      end

      it "targets a single partition by default" do
        now = Time.parse("2020-08-26 12:00:00UTC")
        Timecop.freeze(now) do
          set_up_stubs(now - 6.hours, created_at: (now - 6.hours)..now)
          subject.send(:cancel_pending_duplicate_messages)
        end
        # now verify the in_partition calls will result in what we expect
        expect(Message.infer_partition_table_name("created_at" => now - 6.hours)).to eq "messages_2020_35"
      end

      it "targets both partitions if we cross the partition boundary" do
        now = Time.parse("2020-08-24 03:00:00UTC")
        Timecop.freeze(now) do
          set_up_stubs(now - 6.hours, "created_at>=?", now - 6.hours)
          set_up_stubs(now, "created_at<=?", now)
          subject.send(:cancel_pending_duplicate_messages)
        end
        # now verify the in_partition calls will result in what we expect
        expect(Message.infer_partition_table_name("created_at" => now - 6.hours)).to eq "messages_2020_34"
        expect(Message.infer_partition_table_name("created_at" => now)).to eq "messages_2020_35"
      end

      it "targets 3 partitions if it's really long" do
        now = Time.parse("2020-08-24 03:00:00UTC")
        duration = 1.week + 6.hours
        stub_const("NotificationMessageCreator::PENDING_DUPLICATE_MESSAGE_WINDOW", duration)
        Timecop.freeze(now) do
          set_up_stubs(now - duration, "created_at>=?", now - duration)
          set_up_stubs(now - 6.hours)
          set_up_stubs(now, "created_at<=?", now)
          subject.send(:cancel_pending_duplicate_messages)
        end
        # now verify the in_partition calls will result in what we expect
        expect(Message.infer_partition_table_name("created_at" => now - duration)).to eq "messages_2020_33"
        expect(Message.infer_partition_table_name("created_at" => now - 6.hours)).to eq "messages_2020_34"
        expect(Message.infer_partition_table_name("created_at" => now)).to eq "messages_2020_35"
      end
    end
  end

end
