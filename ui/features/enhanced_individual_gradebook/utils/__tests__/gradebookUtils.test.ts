/*
 * Copyright (C) 2026 - present Instructure, Inc.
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

import {
  mapAssignmentGroupQueryResults,
  filterAssignmentsByStudent,
  getLetterGrade,
} from '../gradebookUtils'
import type {
  AssignmentConnection,
  AssignmentGroupConnection,
  AssignmentGradingPeriodMap,
  GradebookUserSubmissionDetails,
} from '../../types'

describe('gradebookUtils', () => {
  // Shared helper functions for all tests
  const createAssignment = (
    id: string,
    name: string,
    overrides: Partial<AssignmentConnection> = {},
  ): AssignmentConnection => ({
    id,
    name,
    assignmentGroupId: '1',
    allowedAttempts: 1,
    courseId: '1',
    dueAt: null,
    gradeGroupStudentsIndividually: false,
    gradingType: 'points',
    htmlUrl: `/courses/1/assignments/${id}`,
    hasSubmittedSubmissions: false,
    omitFromFinalGrade: false,
    pointsPossible: 10,
    position: 1,
    postManually: false,
    submissionTypes: ['online_text_entry'],
    published: true,
    workflowState: 'published',
    gradingPeriodId: null,
    inClosedGradingPeriod: false,
    ...overrides,
  })

  const createAssignmentGroup = (
    id: string,
    assignments: AssignmentConnection[],
    position = 1,
  ): AssignmentGroupConnection => ({
    id,
    name: `Assignment Group ${id}`,
    groupWeight: 0,
    rules: {
      dropLowest: 0,
      dropHighest: 0,
      neverDrop: [],
    },
    sisId: null,
    state: 'available',
    position,
    assignmentsConnection: {
      nodes: assignments,
    },
  })

  const emptyGradingPeriodMap: AssignmentGradingPeriodMap = {}

  describe('mapAssignmentGroupQueryResults', () => {
    describe('with one assignment group', () => {
      it('maps assignments correctly', () => {
        const assignment1 = createAssignment('1', 'Assignment 1')
        const assignment2 = createAssignment('2', 'Assignment 2')
        const assignmentGroup = createAssignmentGroup('1', [assignment1, assignment2])

        const result = mapAssignmentGroupQueryResults([assignmentGroup], emptyGradingPeriodMap)

        expect(result.mappedAssignments).toHaveLength(2)
        expect(result.mappedAssignments[0].id).toBe('1')
        expect(result.mappedAssignments[0].name).toBe('Assignment 1')
        expect(result.mappedAssignments[1].id).toBe('2')
        expect(result.mappedAssignments[1].name).toBe('Assignment 2')
      })

      it('includes assignments in assignmentGroupMap', () => {
        const assignment1 = createAssignment('1', 'Assignment 1', {pointsPossible: 10})
        const assignment2 = createAssignment('2', 'Assignment 2', {pointsPossible: 20})
        const assignmentGroup = createAssignmentGroup('1', [assignment1, assignment2])

        const result = mapAssignmentGroupQueryResults([assignmentGroup], emptyGradingPeriodMap)

        expect(result.mappedAssignmentGroupMap['1'].assignments).toHaveLength(2)
        expect(result.mappedAssignmentGroupMap['1'].assignments[0].id).toBe('1')
        expect(result.mappedAssignmentGroupMap['1'].assignments[1].id).toBe('2')
      })
    })

    describe('with multiple assignment groups', () => {
      it('maps assignments from multiple groups', () => {
        const assignment1 = createAssignment('1', 'Assignment 1')
        const assignment2 = createAssignment('2', 'Assignment 2')
        const group1 = createAssignmentGroup('1', [assignment1], 1)
        const group2 = createAssignmentGroup('2', [assignment2], 2)

        const result = mapAssignmentGroupQueryResults([group1, group2], emptyGradingPeriodMap)

        expect(result.mappedAssignments).toHaveLength(2)
        expect(result.mappedAssignmentGroupMap['1']).toBeDefined()
        expect(result.mappedAssignmentGroupMap['2']).toBeDefined()
      })

    })
  })

  describe('filterAssignmentsByStudent', () => {
    const createSubmission = (assignmentId: string): GradebookUserSubmissionDetails => ({
      assignmentId,
      cachedDueDate: null,
      deductedPoints: null,
      enteredGrade: null,
      excused: false,
      grade: null,
      gradeMatchesCurrentSubmission: true,
      id: `submission-${assignmentId}`,
      late: false,
      missing: false,
      redoRequest: false,
      score: null,
      state: 'unsubmitted',
      sticker: null,
      submittedAt: null,
      userId: 'user-1',
    })

    it('filters assignments to only those with submissions', () => {
      const assignment1 = createAssignment('1', 'Assignment 1')
      const assignment2 = createAssignment('2', 'Assignment 2')
      const assignment3 = createAssignment('3', 'Assignment 3')

      const assignmentGroup = createAssignmentGroup('1', [assignment1, assignment2, assignment3])
      const {mappedAssignments} = mapAssignmentGroupQueryResults(
        [assignmentGroup],
        emptyGradingPeriodMap,
      )

      const submissions = [createSubmission('1'), createSubmission('3')]

      const filtered = filterAssignmentsByStudent(mappedAssignments, submissions)

      expect(filtered).toHaveLength(2)
      expect(filtered[0].id).toBe('1')
      expect(filtered[1].id).toBe('3')
    })

  })

  describe('getLetterGrade', () => {
    const gradingStandards: [string, number][] = [
      ['A', 0.9],
      ['B', 0.8],
      ['C', 0.7],
      ['D', 0.6],
      ['F', 0.0],
    ]

    it('returns the correct letter grade for a non-zero score', () => {
      expect(getLetterGrade(100, 95, gradingStandards)).toBe('A')
    })

    it('returns the correct letter grade when score is 0', () => {
      expect(getLetterGrade(100, 0, gradingStandards)).toBe('F')
    })

    it('returns - when score is null', () => {
      expect(getLetterGrade(100, null, gradingStandards)).toBe('-')
    })

    it('returns - when score is undefined', () => {
      expect(getLetterGrade(100, undefined, gradingStandards)).toBe('-')
    })

    it('returns - when gradingStandards is empty', () => {
      expect(getLetterGrade(100, 0, [])).toBe('-')
    })

    it('returns - when gradingStandards is null', () => {
      expect(getLetterGrade(100, 0, null)).toBe('-')
    })

    it('returns - when possible is 0', () => {
      expect(getLetterGrade(0, 0, gradingStandards)).toBe('-')
    })
  })
})
