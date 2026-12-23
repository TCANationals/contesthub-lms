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

import React from 'react'
import {render, within, screen} from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import AssignToContent from '../AssignToContent'
import AssignmentOverrideCollection from '@canvas/assignments/backbone/collections/AssignmentOverrideCollection'
import {queryClient} from '@canvas/query'
import {MockedQueryProvider} from '@canvas/test-utils/query'
import {http, HttpResponse} from 'msw'
import {setupServer} from 'msw/node'

const server = setupServer()

const SECTIONS_DATA = [
  {id: '1', course_id: '1', name: 'Course 1', start_at: null, end_at: null},
  {id: '2', course_id: '1', name: 'Section A', start_at: null, end_at: null},
]

const COURSE_ID = 1
const ASSIGNMENT_ID = '1'

describe('AssignToContent', () => {
  // eslint-disable-next-line @typescript-eslint/ban-ts-comment
  // @ts-ignore Backbone collection constructor accepts initial models
  const assignmentcollection = new AssignmentOverrideCollection([
    {
      id: '100',
      assignment_id: '5',
      title: 'Section A',
      due_at: '2024-01-17T23:59:59-07:00',
      all_day: true,
      all_day_date: '2024-01-17',
      unlock_at: null,
      lock_at: null,
      course_section_id: '2',
      due_at_overridden: true,
      unlock_at_overridden: true,
      lock_at_overridden: true,
    },
  ])

  const props = {
    onSync: () => {},
    importantDates: false,
    assignmentId: ASSIGNMENT_ID,
    type: 'assignment' as const,
    overrides: (assignmentcollection as any).models.map(
      (model: any) => model.toJSON().assignment_override,
    ),
    defaultSectionId: 0,
  }

  const SECTIONS_URL = `/api/v1/courses/${COURSE_ID}/sections`
  const DATE_DETAILS = `/api/v1/courses/${COURSE_ID}/assignments/${ASSIGNMENT_ID}/date_details`
  const SETTINGS_URL = `/api/v1/courses/${COURSE_ID}/settings`

  beforeAll(() => {
    server.listen()
    if (!window.ENV) {
      window.ENV = {} as any
    }
    window.ENV.COURSE_ID = COURSE_ID as any
    if (!document.getElementById('flash_screenreader_holder')) {
      const liveRegion = document.createElement('div')
      liveRegion.id = 'flash_screenreader_holder'
      liveRegion.setAttribute('role', 'alert')
      document.body.appendChild(liveRegion)
    }
  })

  afterAll(() => server.close())

  beforeEach(() => {
    server.use(
      http.get(SECTIONS_URL, () => {
        return HttpResponse.json(SECTIONS_DATA)
      }),
      http.get(DATE_DETAILS, () => {
        return HttpResponse.json({})
      }),
      http.get(SETTINGS_URL, () => {
        return HttpResponse.json({})
      }),
    )
    // Use string courseId to match how the component passes it
    queryClient.setQueryData(['students', String(COURSE_ID), {per_page: 100}], [])
  })

  afterEach(() => {
    server.resetHandlers()
  })

  const setUp = (propOverrides = {}) =>
    render(
      <MockedQueryProvider>
        <AssignToContent {...props} {...propOverrides} />
      </MockedQueryProvider>,
    )

  it('renders', () => {
    const {getAllByText} = setUp()
    expect(getAllByText('Assign To')[0]).toBeInTheDocument()
  })

  it.each(['assignment', 'quiz'])('keeps one common schedule when adding %s assignees', async type => {
    const commonDates = {
      due_at: '2025-01-10T23:59:59.000Z',
      unlock_at: '2025-01-05T06:00:00.000Z',
      lock_at: '2025-01-20T23:59:59.000Z',
    }
    const onSync = vi.fn()
    setUp({type, commonDates, onSync})
    await userEvent.click(await screen.findByTestId('add-card'))
    expect(screen.getAllByTestId('assignee_selector')).toHaveLength(2)
    for (const field of ['due_at', 'unlock_at', 'lock_at']) {
      expect(screen.getAllByTestId(field + '_input')).toHaveLength(1)
    }
    expect(within(screen.getByTestId('due_at_input')).getByDisplayValue('Jan 10, 2025')).toBeInTheDocument()
    const [visibility] = onSync.mock.calls.at(-1)?.[0]
    expect(visibility.course_section_id).toBe('2')
    expect(visibility).not.toHaveProperty('due_at')
    expect(visibility).not.toHaveProperty('unlock_at')
    expect(visibility).not.toHaveProperty('lock_at')
  })

  describe('important dates', () => {
    beforeAll(() => {
      ;(global as any).ENV = {
        ...(global as any).ENV,
        K5_SUBJECT_COURSE: true,
      }
    })

    it('renders the option for assignment items', () => {
      const {queryByTestId} = setUp({type: 'assignment'})
      expect(queryByTestId('important_dates')).toBeInTheDocument()
    })

    it('renders the option for quiz items', () => {
      const {queryByTestId} = setUp({type: 'quiz'})
      expect(queryByTestId('important_dates')).toBeInTheDocument()
    })

    it('does not render the option for non-supported items', () => {
      const {queryByTestId} = setUp({type: 'module'})

      expect(queryByTestId('important_dates')).not.toBeInTheDocument()
    })

    describe('if supportDueDates is false', () => {
      it('does not render the option for assignment items', () => {
        const {queryByTestId} = setUp({type: 'assignment', supportDueDates: false})
        expect(queryByTestId('important_dates')).not.toBeInTheDocument()
      })

      it('does not render the option for quiz items', () => {
        const {queryByTestId} = setUp({type: 'quiz', supportDueDates: false})
        expect(queryByTestId('important_dates')).not.toBeInTheDocument()
      })

      it('does not render the option for non-supported items', () => {
        const {queryByTestId} = setUp({type: 'module', supportDueDates: false})

        expect(queryByTestId('important_dates')).not.toBeInTheDocument()
      })
    })

    it('calls onSync with the importantDates flag when checking/unchecking the option', () => {
      const onSyncMock = vi.fn()
      const {getByTestId} = setUp({onSync: onSyncMock})

      getByTestId('important_dates').click()
      expect(onSyncMock).toHaveBeenCalledWith(undefined, true)

      getByTestId('important_dates').click()
      expect(onSyncMock).toHaveBeenCalledWith(undefined, false)
    })

    it('disables the importantDates check when no due dates are set', () => {
      const override = [(assignmentcollection as any).models[0]]
      override[0].set('due_at', '')
      const {getByTestId} = setUp({overrides: override})

      expect(getByTestId('important_dates')).toBeDisabled()
    })
  })
})
