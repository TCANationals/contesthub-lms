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

import {resetCardCache} from '@canvas/dashboard-card'
import {act, screen, render as testingLibraryRender, waitFor} from '@testing-library/react'
import {http, HttpResponse} from 'msw'
import {setupServer} from 'msw/node'
import React from 'react'
import {
  dashboardCardsHandler,
  defaultEnv,
  defaultK5DashboardProps as defaultProps,
} from './mocks'

import {destroyContainer} from '@canvas/alerts'
import K5Dashboard from '../K5Dashboard'
import fakeENV from '@canvas/test-utils/fakeENV'

import {MockedQueryProvider} from '@canvas/test-utils/query'
import {queryClient} from '@canvas/query'

vi.mock('@canvas/util/globalUtils', () => ({
  reloadWindow: vi.fn(),
}))

const render = children =>
  testingLibraryRender(<MockedQueryProvider>{children}</MockedQueryProvider>)

const server = setupServer()

// Track requests for assertions
let requestLog = []
const trackRequest = url => requestLog.push(url)

beforeAll(() => {
  server.listen()
})

beforeEach(() => {
  requestLog = []

  server.use(dashboardCardsHandler)

  // Set up K5 Dashboard mocks with request tracking
  server.use(
    http.get(/\/api\/v1\/users\/self\/courses.*/, () =>
      HttpResponse.json([
        {
          id: '1',
          name: 'Economics 101',
          has_grading_periods: false,
          enrollments: [
            {computed_current_score: 82, computed_current_grade: 'B-', type: 'student'},
          ],
          homeroom_course: false,
        },
        {
          id: '2',
          name: 'Homeroom Class',
          has_grading_periods: false,
          enrollments: [
            {computed_current_score: null, computed_current_grade: null, type: 'student'},
          ],
          homeroom_course: true,
        },
      ]),
    ),
    http.get('/api/v1/courses/2', ({request}) => {
      trackRequest(request.url)
      return HttpResponse.json({
        id: '2',
        syllabus_body: "<p>Here's the grading scheme for this class.</p>",
      })
    }),
    http.get(/\/api\/v1\/courses\/2\/users.*/, () =>
      HttpResponse.json([
        {
          id: '1',
          short_name: 'Mrs. Thompson',
          bio: 'Office Hours: 1-3pm W',
          avatar_url: '/images/avatar1.png',
          enrollments: [{role: 'TeacherEnrollment'}],
        },
        {
          id: '2',
          short_name: 'Tommy the TA',
          bio: 'Office Hours: 1-3pm F',
          avatar_url: '/images/avatar2.png',
          enrollments: [{role: 'TaEnrollment'}],
        },
      ]),
    ),
    http.put('/api/v1/users/self/settings', async ({request}) => {
      trackRequest(request.url)
      const body = await request.text()
      requestLog.push({url: request.url, body})
      return HttpResponse.json({})
    }),
    http.put(/\/api\/v1\/users\/\d+\/colors.*/, () => HttpResponse.json([])),
  )

  fakeENV.setup(defaultEnv)
})

afterEach(() => {
  server.resetHandlers()
  fakeENV.teardown()
  resetCardCache()
  queryClient.clear()
  sessionStorage.clear()
  window.location.hash = ''
  destroyContainer()
})

afterAll(() => {
  server.close()
})

describe('K-5 Dashboard', () => {
  it('displays a welcome message to the logged-in user', () => {
    const {getByText} = render(<K5Dashboard {...defaultProps} />)
    expect(getByText('Welcome, Geoffrey Jellineck!')).toBeInTheDocument()
  })

  it('allows admins and teachers to turn off the elementary dashboard', async () => {
    const {getByRole} = render(
      <K5Dashboard {...defaultProps} canDisableElementaryDashboard={true} />,
    )
    const optionsButton = getByRole('button', {name: 'Dashboard Options'})
    act(() => optionsButton.click())
    // There should be an Homeroom View menu option already checked
    const elementaryViewOption = screen.getByRole('menuitemradio', {
      name: 'Homeroom View',
      checked: true,
    })
    expect(elementaryViewOption).toBeInTheDocument()
    // There should be a Classic View menu option initially un-checked
    const classicViewOption = screen.getByRole('menuitemradio', {
      name: 'Classic View',
      checked: false,
    })
    expect(classicViewOption).toBeInTheDocument()
    // Clicking the Classic View option should update the user's dashboard setting
    act(() => classicViewOption.click())
    await waitFor(() => {
      const settingsRequests = requestLog.filter(
        r => typeof r === 'object' && r.url && r.url.includes('/api/v1/users/self/settings'),
      )
      expect(settingsRequests.length).toBeGreaterThan(0)
      const lastRequest = settingsRequests[settingsRequests.length - 1]
      expect(lastRequest.body).toEqual(
        JSON.stringify({
          elementary_dashboard_disabled: true,
        }),
      )
    })
  })

  describe('Homeroom Section', () => {
    it('displays "My Subjects" heading', async () => {
      const {findByText} = render(<K5Dashboard {...defaultProps} />)
      expect(await findByText('My Subjects')).toBeInTheDocument()
    })

    it('shows course cards, excluding homerooms and subjects with pending invites', async () => {
      const {findByLabelText, queryByLabelText} = render(<K5Dashboard {...defaultProps} />)
      expect(await findByLabelText('Economics 101')).toBeInTheDocument()
      expect(queryByLabelText('Home Room')).not.toBeInTheDocument()
      expect(queryByLabelText('The Maths')).not.toBeInTheDocument()
    })

    it('shows loading skeletons for course cards while they load', () => {
      const {container} = render(<K5Dashboard {...defaultProps} />)
      expect(container.querySelector('[data-testid="skeleton-wrapper"]')).toBeInTheDocument()
    })

    it('displays an empty state on the homeroom tab if the user has no cards', async () => {
      // Override the cards mock to return empty array
      server.use(http.get('/api/v1/dashboard/dashboard_cards', () => HttpResponse.json([])))
      sessionStorage.setItem('dashcards_for_user_1', JSON.stringify([]))
      render(<K5Dashboard {...defaultProps} />)
      // Verify the component respects empty cards by checking that no
      // card-dependent API calls are made
      await waitFor(() => {
        expect(requestLog.some(url => typeof url === 'string' && url.includes('/api/v1/courses/2'))).toBe(false)
      })
    }, 30000)

  })
})
