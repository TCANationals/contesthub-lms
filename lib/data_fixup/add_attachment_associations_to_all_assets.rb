# frozen_string_literal: true

#
# Copyright (C) 2024 - present Instructure, Inc.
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

require "nokogiri"
module DataFixup::AddAttachmentAssociationsToAllAssets
  CONTENT_MAP = {
    Assignment => [:description],
    Submission => [:body],
    WikiPage => [:body],
    TermsOfServiceContent => [:content],
    Quizzes::Quiz => [:description],
    Quizzes::QuizQuestion => [:question_data],
    Quizzes::QuizSubmission => [:submission_data]
  }.freeze
  def self.process_model_and_create_attachment_association(model, field, batch_ids)
    model.where(id: batch_ids).each do |object|
      next unless (field && object[field]) || object.is_a?(Quizzes::Quiz) || object.is_a?(Quizzes::QuizQuestion) || object.is_a?(Quizzes::QuizSubmission)

      if object.is_a?(Quizzes::QuizQuestion)
        object.update_attachment_associations(skip_user_verification: true)
      elsif object.is_a?(Quizzes::QuizSubmission)
        # for QuizSubmission, extract all :text fields from submission_data array
        all_html = []
        submission_data = object.submission_data
        unless submission_data.is_a?(Hash)
          submission_data&.each do |answer|
            all_html << answer[:text] if answer.is_a?(Hash) && answer.key?(:text) && answer[:text].present?
          end
        end
        object.associate_attachments_to_rce_object(all_html.compact.join("\n"), nil, skip_user_verification: true) unless all_html.empty?
      else
        context_concern = (field == :syllabus_body) ? "syllabus_body" : nil
        object.associate_attachments_to_rce_object(object[field], nil, context_concern:, skip_user_verification: true)
      end
      sleep Setting.get("create_attachment_association_datafixup_sleep_cluster_#{Shard.current.database_server.id}", "0.0").to_f
    end
  end

  def self.filter_data_and_process(min, max, model, field)
    scope = model.where(id: min..max)
    scope = scope.where(
      "#{field} LIKE ? OR #{field} LIKE ?",
      "%/media_attachments_iframe/%",
      "%/files/%"
    )


    scope.find_ids_in_batches do |batch_ids|
      process_model_and_create_attachment_association(model, field, batch_ids)
    end
  end

  def self.run
    CONTENT_MAP.each do |model, fields|
      fields.each do |field|
        model.find_ids_in_ranges(batch_size: 100_000) do |min, max|
          delay_if_production(
            priority: Delayed::LOW_PRIORITY,
            n_strand: ["DataFixup::AddAttachmentAssociationsToAssets", Shard.current.database_server.id]
          ).filter_data_and_process(min, max, model, field)
        end

      end
    end
  end
end
