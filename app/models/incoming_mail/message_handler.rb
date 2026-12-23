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

module IncomingMail
  class MessageHandler
    def handle(_outgoing_from_address, body, html_body, incoming_message, tag)
      secure_id, original_message_id, timestamp = parse_tag(tag)
      return unless original_message_id

      original_message = get_original_message(original_message_id, timestamp)
      return unless original_message&.notification_id
      return unless valid_secure_id?(original_message_id, secure_id)

      original_message.shard.activate do
        context = original_message.context
        user = original_message.user
        raise IncomingMail::Errors::UnknownAddress unless valid_user_and_context?(context, user)
        raise IncomingMail::Errors::UserSuspended if user.suspended?

        raise IncomingMail::Errors::UnknownSender unless sent_from_channel(user, incoming_message)
        raise IncomingMail::Errors::MessageTooLong if body.length > ActiveRecord::Base.maximum_text_length
        raise IncomingMail::Errors::BlankMessage if body.blank?

        # Check if html_body is too long, if yes, set html_body to nil so that the plain text is used instead
        if html_body.length > ActiveRecord::Base.maximum_text_length
          html_body = nil
        end

        Rails.cache.fetch(["incoming_mail_reply_from", context, incoming_message.message_id].cache_key, expires_in: 7.days) do
          context.reply_from({
                               purpose: "general",
                               user:,
                               subject: IncomingMailProcessor::IncomingMessageProcessor.utf8ify(incoming_message.subject, incoming_message.header[:subject].try(:charset)),
                               html: html_body,
                               text: body
                             })
          true
        end
      rescue IncomingMail::Errors::ReplyFrom => e
        InstStatsd::Statsd.distributed_increment("incoming_mail_processor.message_processing_error.#{e.class.name.demodulize.underscore}")
      rescue => e
        Canvas::Errors.capture_exception("IncomingMailProcessor", e)
      end
    end

    private

    def valid_secure_id?(original_message_id, secure_id)
      options = {}
      options[:truncate] = 16 if secure_id.length == 16
      Canvas::Security.verify_hmac_sha1(secure_id, original_message_id, options)
    end

    def valid_user_and_context?(context, user)
      user && context.respond_to?(:reply_from)
    end

    def sent_from_channel(user, incoming_message)
      from_addresses = ((incoming_message.from || []) + (incoming_message.reply_to || [])).uniq
      user && from_addresses.lazy.map { |addr| user.communication_channels.active.email.by_path(addr).first }.first
    end

    def parse_tag(tag)
      match = tag.match(/^(\h+)-([0-9~]+)(?:-([0-9]+))?$/)
      [match[1], match[2], match[3]] if match
    end

    def get_original_message(original_message_id, timestamp)
      if timestamp
        Message.where(id: original_message_id).at_timestamp(timestamp).first
      else
        Message.where(id: original_message_id).first
      end
    end

  end
end
