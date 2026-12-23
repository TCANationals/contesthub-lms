# frozen_string_literal: true

#
# Copyright (C) 2023 - present Instructure, Inc.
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

class Assignment < AbstractAssignment
  include Accessibility::Scannable

  validate :unpublish_ok?, if: -> { will_save_change_to_workflow_state?(to: "unpublished") }

  after_save :sync_stream_items_hidden, if: :saved_change_to_suppress_assignment?

  set_broadcast_policy do |p|
    p.dispatch :assignment_due_date_changed
    p.to do |assignment|
      # everyone who is _not_ covered by an assignment override affecting due_at
      # (the AssignmentOverride records will take care of notifying those users)
      excluded_ids = participants_with_overridden_due_at.to_set(&:id)
      BroadcastPolicies::AssignmentParticipants.new(assignment, excluded_ids).to
    end
    p.whenever do |assignment|
      BroadcastPolicies::AssignmentPolicy.new(assignment)
                                         .should_dispatch_assignment_due_date_changed?
    end
    p.data { course_broadcast_data }

    p.dispatch :assignment_changed
    p.to do |assignment|
      BroadcastPolicies::AssignmentParticipants.new(assignment).to
    end
    p.whenever do |assignment|
      BroadcastPolicies::AssignmentPolicy.new(assignment)
                                         .should_dispatch_assignment_changed?
    end
    p.data { course_broadcast_data }

    p.dispatch :assignment_created
    p.to do |assignment|
      BroadcastPolicies::AssignmentParticipants.new(assignment).to
    end
    p.whenever do |assignment|
      BroadcastPolicies::AssignmentPolicy.new(assignment)
                                         .should_dispatch_assignment_created?
    end
    p.data { course_broadcast_data }
    p.filter_asset_by_recipient do |assignment, user|
      assignment.overridden_for(user, skip_clone: true)
    end

    p.dispatch :submissions_posted
    p.to do |assignment|
      assignment.course.participating_instructors_by_date
    end
    p.whenever do |assignment|
      BroadcastPolicies::AssignmentPolicy.new(assignment)
                                         .should_dispatch_submissions_posted?
    end
    p.data do |record|
      if record.posting_params_for_notifications.present?
        record.posting_params_for_notifications.merge(course_broadcast_data)
      else
        course_broadcast_data
      end
    end
  end

  def effective_group_category_id
    group_category_id
  end

  private

  def governs_submittable?
    true
  end

  def sync_stream_items_hidden
    submission_ids = submissions.active.pluck(:id)
    stream_items = StreamItem.select(%i[id context_type context_id])
                             .where(asset_type: "Submission", asset_id: submission_ids)
                             .preload(:context).to_a
    stream_item_contexts = stream_items.map { |si| [si.context_type, si.context_id] }
    user_ids = submissions.map(&:user_id).uniq

    Shard.partition_by_shard(user_ids) do |user_ids_subset|
      StreamItemInstance.where(stream_item_id: stream_items, user_id: user_ids_subset)
                        .update_all_with_invalidation(stream_item_contexts, hidden: suppress_assignment?)
    end
  end

  def unpublish_ok?
    if has_student_submissions?
      errors.add :workflow_state, I18n.t("Can't unpublish if there are student submissions for the assignment")
    end
  end

  def a11y_scannable_attributes
    # We need to run the scan on title and workflow_state change as well otherwise AccessibilityResourceScan will be out of date
    # TODO: RCX-4463 remove title and workflow_state
    %i[title description workflow_state]
  end

  def excluded_from_accessibility_scan?
    # Check submission_types directly for online_quiz to catch assignments
    # created by quizzes before the quiz association is set
    submission_types == "online_quiz"
  end
end
