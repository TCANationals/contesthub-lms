# frozen_string_literal: true

#
# Copyright (C) 2014 - present Instructure, Inc.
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

describe IncomingMail::MessageHandler do
  specs_require_sharding

  let(:outgoing_from_address) { "no-reply@example.com" }
  let(:body) { "Hello" }
  let(:html_body) { "Hello" }
  let(:original_message_id) { Shard.short_id_for(@shard1.global_id_for(42)) }
  let(:timestamp) { Time.zone.parse("2018-10-16").to_i.to_s }
  let(:secure_id) { "123abc" }
  let(:tag) { "#{secure_id}-#{original_message_id}-#{timestamp}" }
  let(:shard) do
    shard = instance_double(Switchman::Shard)
    allow(shard).to receive(:activate).and_yield
    shard
  end
  let_once(:user) do
    user_with_pseudonym
    communication_channel(@user, { username: "lucy@example.com", active_cc: true })
    @user
  end
  let(:context) { instance_double(SubmissionComment, reply_from: nil) }

  let(:original_message_attributes) do
    {
      notification_id: 1,
      shard:,
      context:,
      user:,
      global_id: 1,
      to: "lucy@example.com"
    }
  end

  let(:incoming_message_attributes) do
    {
      subject: "some subject",
      header: {
        subject: "subject"
      },
      from: ["lucy@example.com"],
      reply_to: ["lucy@example.com"],
      message_id: 1,
    }
  end

  let(:incoming_message) { instance_double(Mail::Message, incoming_message_attributes) }
  let(:original_message) { instance_double(Message, original_message_attributes) }

  before do
    allow(CanvasSecurity).to receive(:verify_hmac_sha1).and_return(true)
    allow_any_instance_of(Message).to receive(:save_using_update_all).and_return(true)
  end

  describe "#route" do
    it "activates the message's shard" do
      enable_cache do
        allow(subject).to receive(:get_original_message).with(original_message_id, timestamp).and_return(original_message)
        expect(shard).to receive(:activate)

        subject.handle(outgoing_from_address, body, html_body, incoming_message, tag)
      end
    end

    it "calls reply from on the message's context" do
      enable_cache do
        expect(context).to receive(:reply_from)
        allow(subject).to receive(:get_original_message).with(original_message_id, timestamp).and_return(original_message)
        subject.handle(outgoing_from_address, body, html_body, incoming_message, tag)
      end
    end

    it "is idempotent (via caching)" do
      enable_cache do
        expect(context).to receive(:reply_from).once
        allow(subject).to receive(:get_original_message).with(original_message_id, timestamp).and_return(original_message)
        subject.handle(outgoing_from_address, body, html_body, incoming_message, tag)
        subject.handle(outgoing_from_address, body, html_body, incoming_message, tag)
      end
    end

    it "Sets html to nil if it is too long but keeps the plain text" do
      # Set the max text length to 10
      allow(ActiveRecord::Base).to receive(:maximum_text_length).and_return(10)

      expected_reply_from_parameters = {
        purpose: "general",
        user: original_message.user,
        subject: IncomingMailProcessor::IncomingMessageProcessor.utf8ify(incoming_message.subject, incoming_message.header[:subject].try(:charset)),
        html: nil,
        text: "a"
      }

      expect(context).to receive(:reply_from).with(expected_reply_from_parameters)
      allow(subject).to receive(:get_original_message).with(original_message_id, timestamp).and_return(original_message)

      subject.handle(outgoing_from_address, "a", "b" * (ActiveRecord::Base.maximum_text_length + 1), incoming_message, tag)
    end

    context "when a reply from error occurs" do
      context "silent failures" do
        it "silently fails on no message notification id" do
          message = instance_double(Message, original_message_attributes.merge(notification_id: nil))
          allow(subject).to receive(:get_original_message).with(original_message_id, timestamp).and_return(message)
          expect(Mailer).not_to receive(:create_message)
          expect(message.context).not_to receive(:reply_from)

          subject.handle(outgoing_from_address, body, html_body, incoming_message, tag)
        end

        it "silently fails on invalid secure id" do
          allow(subject).to receive(:get_original_message).with(original_message_id, timestamp).and_return(original_message)
          allow(CanvasSecurity).to receive(:verify_hmac_sha1).and_return(false)
          expect(Mailer).not_to receive(:create_message)
          expect(original_message.context).not_to receive(:reply_from)

          subject.handle(outgoing_from_address, body, html_body, incoming_message, tag)
        end

        it "silently fails if the original message is missing" do
          expect(Message).to receive(:where).with(id: original_message_id).and_return(instance_double(ActiveRecord::Relation, first: nil))
          expect_any_instance_of(Message).not_to receive(:deliver)

          subject.handle(outgoing_from_address, body, html_body, incoming_message, "#{secure_id}-#{original_message_id}")
        end

        it "silently fails if the address tag is invalid" do
          expect(Message).not_to receive(:where)
          expect_any_instance_of(Message).not_to receive(:deliver)

          subject.handle(outgoing_from_address, body, html_body, incoming_message, "#{secure_id}-not-an-id")
        end

        it "silently fails if the message is not from one of the original recipient's email addresses" do
          allow(subject).to receive(:get_original_message).with(original_message_id, timestamp).and_return(original_message)
          expect_any_instance_of(Message).not_to receive(:deliver)
          expect(Mailer).not_to receive(:create_message)
          expect(original_message.context).not_to receive(:reply_from)
          message = instance_double(Mail::Message,
                                    incoming_message_attributes.merge(from: ["not_lucy@example.com"],
                                                                      reply_to: ["also_not_lucy@example.com"]))
          subject.handle(outgoing_from_address, body, html_body, message, tag)
        end

        it "raises BlankMessage for empty message" do
          message = instance_double(Message, original_message_attributes)
          allow(subject).to receive(:get_original_message).with(original_message_id, timestamp).and_return(message)
          expect(original_message.context).not_to receive(:reply_from)
          subject.handle(outgoing_from_address, " ", html_body, incoming_message, tag)
        end
      end

      it "does not send a bounce to an untrusted sender" do
        allow(subject).to receive(:get_original_message).with(original_message_id, timestamp).and_return(original_message)
        message = instance_double(Mail::Message, incoming_message_attributes.merge(from: ["stranger@example.com"], reply_to: []))
        expect { subject.handle(outgoing_from_address, body, html_body, message, tag) }.not_to change { ActionMailer::Base.deliveries.size }
      end
    end
  end
end
