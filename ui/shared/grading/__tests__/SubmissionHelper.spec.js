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

import {isPostable, isHideable} from '../SubmissionHelper'

describe('SubmissionHelper', () => {
  let submission
  let snakeCasedSubmission

  beforeEach(() => {
    submission = {
      excused: false,
      hasPostableComments: false,
      score: null,
      submissionComments: [],
      workflowState: 'unsubmitted',
      postedAt: null,
    }

    snakeCasedSubmission = {
      excused: false,
      has_postable_comments: false,
      score: null,
      submission_comments: [],
      workflow_state: 'unsubmitted',
      posted_at: null,
    }
  })

  describe('isPostable', () => {
    describe('when submission is excused', () => {
      beforeEach(() => {
        submission.excused = true
      })

      it('returns true', () => {
        expect(isPostable(submission)).toBe(true)
      })
    })

    describe('when submission is not excused', () => {
      it('is true when submission workflow state is graded and score is present', () => {
        submission.score = 1
        submission.workflowState = 'graded'
        expect(isPostable(submission)).toBe(true)
      })

      it('is true when submission hasPostableComments is true', () => {
        submission.hasPostableComments = true
        expect(isPostable(submission)).toBe(true)
      })

      it('is false when workflow state is not graded and hasPostableComments is not true', () => {
        submission.score = 1
        expect(isPostable(submission)).toBe(false)
      })

      it('is false when score is not present and hasPostableComments is not true', () => {
        submission.workflowState = 'graded'
        expect(isPostable(submission)).toBe(false)
      })
    })

    it('handles snake_cased submission keys', () => {
      snakeCasedSubmission.score = 1
      snakeCasedSubmission.workflow_state = 'graded'
      expect(isPostable(snakeCasedSubmission)).toBe(true)
    })
  })

  describe('isHideable', () => {
    it('is true when submission is posted', () => {
      submission.postedAt = '2020-10-20T15:24:26Z'
      expect(isHideable(submission)).toBe(true)
    })

    it('is false when submission is not posted', () => {
      expect(isHideable(submission)).toBe(false)
    })

    it('handles snake_cased submission keys', () => {
      snakeCasedSubmission.posted_at = '2020-10-20T15:24:26Z'
      expect(isHideable(snakeCasedSubmission)).toBe(true)
    })
  })
})
