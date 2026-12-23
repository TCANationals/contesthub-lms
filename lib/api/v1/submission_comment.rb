# frozen_string_literal: true

#
# Copyright (C) 2015 - present Instructure, Inc.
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

module Api::V1::SubmissionComment
  COMMENT_JSON_ATTRIBUTES = %i[
    attempt
    author_id
    author_name
    cached_attachments
    comment
    created_at
    draft
    group_comment_id
    id
    media_comment_id
    media_comment_type
  ].freeze

  def submission_comment_json(submission_comment, user, use_html_comment: false)
    sc_hash = submission_comment.as_json(
      include_root: false,
      only: %w[id author_id author_name created_at edited_at comment attempt]
    )

    unless use_html_comment
      comment = sc_hash.delete("comment")
      sc_hash["comment"] = Nokogiri::HTML(comment).text
    end

    if submission_comment.media_comment?
      sc_hash["media_comment"] = media_comment_json(submission_comment.media_comment_id)
    end

    unless submission_comment.attachments.blank?
      sc_hash["attachments"] = submission_comment.attachments.map do |a|
        attachment_json(a, user, { location: submission_comment.asset_string })
      end
    end
    if submission_comment.grants_right?(user, :read_author)
      sc_hash["author"] = user_display_json(submission_comment.author, submission_comment.context)
    else
      sc_hash.delete("avatar_path")
      sc_hash.delete("author_id")
      sc_hash["author_name"] = I18n.t("Anonymous User")
      sc_hash["author"] = {}
    end
    sc_hash
  end

  def submission_comments_json(submission_comments, user, use_html_comment: false)
    submission_comments.map { |submission_comment| submission_comment_json(submission_comment, user, use_html_comment:) }
  end

  def legacy_submission_comment_json(comment, user)
    json = comment.as_json(include_root: false, only: COMMENT_JSON_ATTRIBUTES)
    unless comment.grants_right?(user, :read_author)
      json.delete(:avatar_path)
      json.delete(:author_id)
      json[:author_name] = I18n.t("Anonymous User")
      json[:cached_attachments] = comment.cached_attachments.map { |file| ::SubmissionComment.feedback_attachment_json(file) }
    end
    json
  end

  def visible_submission_comments_json(assignment:, submission_comments:, current_user:, course:, avatars:)
    unless assignment.user_can_read_grades?(current_user)
      return submission_comments.map { |comment| legacy_submission_comment_json(comment, current_user) }
    end

    display_avatars = avatars && !assignment.grade_as_group?
    comment_methods = display_avatars ? [:avatar_path] : []

    submission_comments.map do |comment|
      # workaround to avoid N+1 query problem in SubmissionComment#serialization_methods
      if !comment.association(:root_account).loaded? && course.association(:root_account).loaded? && course.root_account.present?
        comment.root_account = course.root_account
      end

      json = comment.as_json(include_root: false, methods: comment_methods, only: COMMENT_JSON_ATTRIBUTES)
      json[:publishable] = comment.publishable_for?(current_user)
      json
    end
  end
end
