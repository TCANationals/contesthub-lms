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

import 'jquery-migrate'
import '@canvas/jquery/jquery.ajaxJSON'
import Assignment from '../Assignment'

describe('Assignment', () => {
  describe('submission type detection', () => {
    it('identifies quiz assignments', () => {
      const assignment = new Assignment({name: 'foo'})
      assignment.set('submission_types', ['online_quiz'])
      expect(assignment.isQuiz()).toBe(true)

      assignment.set('submission_types', ['on_paper'])
      expect(assignment.isQuiz()).toBe(false)
    })

    it('identifies not graded assignments', () => {
      const assignment = new Assignment({name: 'foo'})
      assignment.submissionTypes(['not_graded'])
      expect(assignment.isNotGraded()).toBe(true)

      assignment.gradingType('percent')
      assignment.submissionTypes(['online_url'])
      expect(assignment.isNotGraded()).toBe(false)
    })
  })

  describe('default submission types', () => {
    it('handles none submission type', () => {
      const assignment = new Assignment({name: 'foo'})
      assignment.submissionTypes(['none'])
      expect(assignment.defaultToNone()).toBe(true)
    })

    it('handles online submission type', () => {
      const assignment = new Assignment({name: 'foo'})
      assignment.submissionTypes(['online'])
      expect(assignment.defaultToOnline()).toBe(true)
    })

    it('handles on_paper submission type', () => {
      const assignment = new Assignment({name: 'foo'})
      assignment.submissionTypes(['on_paper'])
      expect(assignment.defaultToOnPaper()).toBe(true)
    })
  })

  describe('assignment type handling', () => {
    describe('as a setter', () => {
      it('sets submission_types to the provided value', () => {
        const assignment = new Assignment({name: 'foo'})
        assignment.set('submission_types', 'online_quiz')
        assignment.assignmentType('online_upload')
        expect(assignment.assignmentType()).toBe('online_upload')
        expect(assignment.get('submission_types')).toEqual(['online_upload'])
      })
      it('sets submission_types to none when value is assignment', () => {
        const assignment = new Assignment({name: 'foo'})
        assignment.set('submission_types', 'online_quiz')
        assignment.assignmentType('assignment')
        expect(assignment.assignmentType()).toBe('assignment')
        expect(assignment.get('submission_types')).toEqual(['none'])
      })
    })

    describe('as a getter', () => {
      it('returns assignment for standard submission types', () => {
        const assignment = new Assignment({name: 'foo'})
        assignment.set('submission_types', ['on_paper'])
        expect(assignment.assignmentType()).toBe('assignment')
      })

      it('returns specific type for non-standard assignments', () => {
        const assignment = new Assignment({name: 'foo'})
        assignment.set('submission_types', ['online_quiz'])
        expect(assignment.assignmentType()).toBe('online_quiz')
      })
    })
  })

  describe('date handling', () => {
    it('gets and sets due_at', () => {
      const date = Date.now()
      const assignment = new Assignment({name: 'foo'})
      assignment.set('due_at', null)
      assignment.dueAt(date)
      expect(assignment.dueAt()).toBe(date)
    })

    it('gets unlock_at', () => {
      const date = Date.now()
      const assignment = new Assignment({name: 'foo'})
      assignment.set('unlock_at', date)
      expect(assignment.unlockAt()).toBe(date)
    })
  })
})
