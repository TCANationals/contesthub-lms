/*
 * Copyright (C) 2019 - present Instructure, Inc.
 *
 * This file is part of Canvas.
 *
 * Canvas is free software: you can redistribute it and/or modify it under
 * the terms of the GNU Affero General Public License as published by the Free
 * Software Foundation, version 3 of the License.
 *
 * Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
 * WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
 * A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
 * details.
 *
 * You should have received a copy of the GNU Affero General Public License along
 * with this program. If not, see <http://www.gnu.org/licenses/>.
 */

// @ts-expect-error
export function isGraded(submission) {
  // TODO: remove when we no longer camelize data in Gradebook
  const workflow_state = submission.workflow_state || submission.workflowState
  return (submission.score != null && workflow_state === 'graded') || submission.excused
}

// @ts-expect-error
export function isPostable(submission) {
  // TODO: remove when we no longer camelize data in Gradebook
  const posted_at = submission.posted_at || submission.postedAt
  const has_postable_comments = submission.has_postable_comments || submission.hasPostableComments
  return !posted_at && (isGraded(submission) || !!has_postable_comments || !!submission.sticker)
}

// @ts-expect-error
export function isHideable(submission) {
  // TODO: remove when we no longer camelize data in Gradebook
  const posted_at = submission.posted_at || submission.postedAt
  return !!posted_at
}
