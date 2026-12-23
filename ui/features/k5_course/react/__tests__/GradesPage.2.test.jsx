/*
 * Copyright (C) 2021 - present Instructure, Inc.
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

import React from 'react'
import {render, waitFor} from '@testing-library/react'
import {http, HttpResponse} from 'msw'
import {setupServer} from 'msw/node'
import {GradesPage} from '../GradesPage'
import {
  MOCK_GRADING_PERIODS_EMPTY,
  MOCK_ASSIGNMENT_GROUPS,
  MOCK_ENROLLMENTS,
} from './mocks'

const server = setupServer()

beforeAll(() => {
  server.listen()
})

afterAll(() => {
  server.close()
})

const dtf = new Intl.DateTimeFormat('en', {
  // MMM D, YYYY h:mma
  weekday: 'short',
  month: 'short',
  day: 'numeric',
  year: 'numeric',
  hour: 'numeric',
  minute: 'numeric',
  timeZone: ENV.TIMEZONE,
})

const dateFormatter = d => dtf.format(d instanceof Date ? d : new Date(d))

describe('GradesPage', () => {
  const DEFAULT_GRADING_SCHEME = [
    ['A', 0.94],
    ['A-', 0.9],
    ['B+', 0.87],
    ['B', 0.84],
    ['B-', 0.8],
    ['C+', 0.77],
    ['C', 0.74],
    ['C-', 0.7],
    ['D+', 0.67],
    ['D', 0.64],
    ['D-', 0.61],
    ['F', 0.0],
  ]

  const getProps = (overrides = {}) => ({
    courseId: '12',
    courseName: 'History',
    userIsStudent: true,
    userIsCourseAdmin: false,
    hideFinalGrades: false,
    currentUser: {
      id: '1',
    },
    ...overrides,
  })

  afterEach(() => {
    server.resetHandlers()
    localStorage.clear()
  })

  describe('with Restrict Quantitative Data enabled', () => {
    let mockAssignmentGroups = []
    beforeEach(() => {
      server.use(
        http.get('*/api/v1/courses/12', ({request}) => {
          const url = new URL(request.url)
          const include = url.searchParams.getAll('include[]')
          if (include.includes('grading_periods')) {
            return HttpResponse.json(MOCK_GRADING_PERIODS_EMPTY)
          }
          return HttpResponse.json({})
        }),
        http.get('*/api/v1/courses/12/enrollments', () => {
          return HttpResponse.json(MOCK_ENROLLMENTS)
        }),
      )
      window.ENV = {
        RESTRICT_QUANTITATIVE_DATA: true,
        GRADING_SCHEME: DEFAULT_GRADING_SCHEME,
      }
      mockAssignmentGroups = JSON.parse(JSON.stringify(MOCK_ASSIGNMENT_GROUPS))
    })

    it('renders the returned assignment details as a letter grade only', async () => {
      server.use(
        http.get('*/api/v1/courses/12/assignment_groups', () => {
          return HttpResponse.json(mockAssignmentGroups)
        }),
      )

      const {findByText, queryByText} = render(<GradesPage {...getProps()} />)
      await waitFor(() => expect(queryByText('Loading grades for History')).not.toBeInTheDocument())
      const formattedDueDate = dateFormatter('2020-04-18T05:59:59Z')

      const expectedValues = ['WWII Report', formattedDueDate, 'Reports', 'A']
      await Promise.all(expectedValues.map(value => findByText(value)))

      const removedValues = ['9.5 pts', 'Out of 10 pts']
      removedValues.forEach(value => {
        expect(queryByText(value)).not.toBeInTheDocument()
      })
    })

    it('renders a pass_fail assignment correctly', async () => {
      mockAssignmentGroups[0].assignments[0].submission.score = 10
      mockAssignmentGroups[0].assignments[0].submission.grade = 'complete'
      mockAssignmentGroups[0].assignments[0].grading_type = 'pass_fail'
      server.use(
        http.get('*/api/v1/courses/12/assignment_groups', () => {
          return HttpResponse.json(mockAssignmentGroups)
        }),
      )

      const {findByText, queryByText} = render(<GradesPage {...getProps()} />)
      await waitFor(() => expect(queryByText('Loading grades for History')).not.toBeInTheDocument())
      const formattedDueDate = dateFormatter('2020-04-18T05:59:59Z')

      const expectedValues = ['WWII Report', formattedDueDate, 'Reports', 'Complete']
      await Promise.all(expectedValues.map(value => findByText(value)))

      const removedValues = ['10 pts', 'Out of 10 pts']
      removedValues.forEach(value => {
        expect(queryByText(value)).not.toBeInTheDocument()
      })
    })

    it('renders assignments with 10/0 points possible correctly', async () => {
      mockAssignmentGroups[0].assignments[0].submission.score = 10
      mockAssignmentGroups[0].assignments[0].submission.grade = '10'
      mockAssignmentGroups[0].assignments[0].points_possible = 0
      server.use(
        http.get('*/api/v1/courses/12/assignment_groups', () => {
          return HttpResponse.json(mockAssignmentGroups)
        }),
      )

      const {findByText, queryByText} = render(<GradesPage {...getProps()} />)
      await waitFor(() => expect(queryByText('Loading grades for History')).not.toBeInTheDocument())
      const formattedDueDate = dateFormatter('2020-04-18T05:59:59Z')

      const expectedValues = ['WWII Report', formattedDueDate, 'Reports', 'A']
      await Promise.all(expectedValues.map(value => findByText(value)))

      const removedValues = ['10 pts', 'Out of 0 pts']
      removedValues.forEach(value => {
        expect(queryByText(value)).not.toBeInTheDocument()
      })
    })

    it('renders assignments with 0/0 points possible correctly', async () => {
      mockAssignmentGroups[0].assignments[0].submission.score = 0
      mockAssignmentGroups[0].assignments[0].submission.grade = '0'
      mockAssignmentGroups[0].assignments[0].points_possible = 0

      server.use(
        http.get('*/api/v1/courses/12/assignment_groups', () => {
          return HttpResponse.json(mockAssignmentGroups)
        }),
      )

      const {findByText, queryByText} = render(<GradesPage {...getProps()} />)
      await waitFor(() => expect(queryByText('Loading grades for History')).not.toBeInTheDocument())
      const formattedDueDate = dateFormatter('2020-04-18T05:59:59Z')

      const expectedValues = ['WWII Report', formattedDueDate, 'Reports', 'Complete']
      await Promise.all(expectedValues.map(value => findByText(value)))

      const removedValues = ['0 pts', 'Out of 0 pts', 'A', 'F']
      removedValues.forEach(value => {
        expect(queryByText(value)).not.toBeInTheDocument()
      })
    })
  })
})
