/*
 * Copyright (C) 2024 - present Instructure, Inc.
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

import $ from 'jquery'
import 'jquery-migrate'
import Assignment from '../Assignment'

describe('Assignment', () => {
  afterEach(() => {
    vi.clearAllMocks()
  })

  describe('#pollUntilFinishedDuplicating', () => {
    let assignment
    let clock

    beforeEach(() => {
      clock = vi.useFakeTimers()
      assignment = new Assignment({workflow_state: 'duplicating'})
      const dfd = $.Deferred()
      dfd.resolve()
      vi.spyOn(assignment, 'fetch').mockReturnValue(dfd)
    })

    afterEach(() => {
      clock.clearAllTimers()
      vi.useRealTimers()
      vi.restoreAllMocks()
    })

    it('polls for updates', () => {
      assignment.pollUntilFinishedDuplicating()
      vi.advanceTimersByTime(2000)
      expect(assignment.fetch).not.toHaveBeenCalled()
      vi.advanceTimersByTime(2000)
      expect(assignment.fetch).toHaveBeenCalled()
    })

    it('stops polling when the assignment has finished duplicating', () => {
      assignment.pollUntilFinishedDuplicating()
      assignment.set({workflow_state: 'unpublished'})
      vi.advanceTimersByTime(3000)
      expect(assignment.fetch).toHaveBeenCalledTimes(1)
      vi.advanceTimersByTime(3000)
      expect(assignment.fetch).toHaveBeenCalledTimes(1)
    })
  })

  describe('#pollUntilFinishedImporting', () => {
    let assignment
    let clock

    beforeEach(() => {
      clock = vi.useFakeTimers()
      assignment = new Assignment({workflow_state: 'importing'})
      const dfd = $.Deferred()
      dfd.resolve()
      vi.spyOn(assignment, 'fetch').mockReturnValue(dfd)
    })

    afterEach(() => {
      clock.clearAllTimers()
      vi.useRealTimers()
      vi.restoreAllMocks()
    })

    it('polls for updates', () => {
      assignment.pollUntilFinishedImporting()
      vi.advanceTimersByTime(2000)
      expect(assignment.fetch).not.toHaveBeenCalled()
      vi.advanceTimersByTime(2000)
      expect(assignment.fetch).toHaveBeenCalled()
    })

    it('stops polling when the assignment has finished importing', () => {
      assignment.pollUntilFinishedImporting()
      assignment.set({workflow_state: 'unpublished'})
      vi.advanceTimersByTime(3000)
      expect(assignment.fetch).toHaveBeenCalledTimes(1)
      vi.advanceTimersByTime(3000)
      expect(assignment.fetch).toHaveBeenCalledTimes(1)
    })
  })
})
