# frozen_string_literal: true

#
# Copyright (C) 2025 - present Instructure, Inc.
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

module Loaders
  module SubmissionLoaders
    class HasUnreadRubricAssessmentLoader < GraphQL::Batch::Loader
      def perform(submission_ids)
        return if submission_ids.empty?

        # Get submission IDs that have at least one unread rubric assessment
        # Using SELECT DISTINCT is much faster than loading all content_participations
        submissions_with_unread = ContentParticipation
                                  .where(content_id: submission_ids, content_type: "Submission")
                                  .where(workflow_state: "unread", content_item: "rubric")
                                  .distinct
                                  .pluck(:content_id)
                                  .to_set

        submission_ids.each do |id|
          fulfill(id, submissions_with_unread.include?(id))
        end
      end
    end
  end
end
