/*
 * Copyright (C) 2025 - present Instructure, Inc.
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
import {Submission as ApiSubmission, GradingType, WorkflowState} from 'api.d'
import {Submission} from './getSubmissions'

const parseDateOrNull = (date: string | null) => (date ? new Date(date) : null)

export const transformSubmission = (it: Submission): ApiSubmission => {
  return {
    id: it._id,
    assignment_id: it.assignment._id ?? '',
    attempt: it.attempt === 0 ? null : it.attempt,
    cached_due_date: it.cachedDueDate,
    custom_grade_status_id: it.customGradeStatusId,
    points_deducted: it.deductedPoints,
    entered_grade: it.enteredGrade,
    entered_score: it.enteredScore,
    excused: Boolean(it.excused),
    grade: it.grade,
    grading_type: undefined as unknown as GradingType,
    gradingType: undefined as unknown as GradingType,
    grade_matches_current_submission: it.gradeMatchesCurrentSubmission !== false,
    grading_period_id: it.gradingPeriodId,
    grading_revision: it.gradingRevision,
    has_postable_comments: it.hasPostableComments,
    late: it.late,
    late_policy_status: it.latePolicyStatus === 'none' ? null : it.latePolicyStatus,
    missing: it.missing,
    posted_at: parseDateOrNull(it.postedAt),
    proxy_submitter: it.proxySubmitter ?? undefined,
    redo_request: it.redoRequest ?? false,
    score: it.score,
    seconds_late: it.secondsLate ?? 0,
    sticker: it.sticker,
    submission_type: it.submissionType as ApiSubmission['submission_type'],
    submitted_at: parseDateOrNull(it.submittedAt),
    updated_at: it.updatedAt ?? '',
    user_id: it.userId ?? '',
    workflow_state: it.state as WorkflowState,
    // @ts-expect-error
    attachments: it.attachments.map(x => ({id: x._id})),
    // The following attributes are either set by gradebook or not used
    assignment_visible: undefined,
    gradeLocked: undefined as unknown as boolean,
    versioned_attachments: undefined,
    rawGrade: null,
    graded_at: null,
    word_count: null,
    hidden: undefined as unknown as boolean,
    submission_comments: undefined as unknown as [],
  }
}
