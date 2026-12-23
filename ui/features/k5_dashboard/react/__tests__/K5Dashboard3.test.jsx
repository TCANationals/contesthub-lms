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
import {
  MOCK_QUERY_CARDS_RESPONSE,
} from '@canvas/k5/react/__tests__/fixtures'
import {render as testingLibraryRender} from '@testing-library/react'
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

import {queryClient} from '@canvas/query'
import {MockedQueryProvider} from '@canvas/test-utils/query'
import * as ReactQuery from '@tanstack/react-query'

vi.mock('@canvas/util/globalUtils', () => ({
  reloadWindow: vi.fn(),
}))

const render = children =>
  testingLibraryRender(<MockedQueryProvider>{children}</MockedQueryProvider>)

const server = setupServer()

// Track requests for assertions

// Mock data
const gradeCourses = [
  {
    id: '1',
    name: 'Economics 101',
    has_grading_periods: false,
    enrollments: [{computed_current_score: 82, computed_current_grade: 'B-', type: 'student'}],
    homeroom_course: false,
  },
  {
    id: '2',
    name: 'Homeroom Class',
    has_grading_periods: false,
    enrollments: [{computed_current_score: null, computed_current_grade: null, type: 'student'}],
    homeroom_course: true,
  },
]
const syllabus = {
  id: '2',
  syllabus_body: "<p>Here's the grading scheme for this class.</p>",
}
const staff = [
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
]

// Store for dynamic assignment responses

beforeAll(() => {
  server.listen()
})

beforeEach(() => {

  server.use(
    dashboardCardsHandler,
    http.get(/\/api\/v1\/users\/self\/courses.*/, () => HttpResponse.json(gradeCourses)),
    http.get('api/v1/courses/2', () =>
      HttpResponse.json({id: '2', syllabus_body: syllabus.syllabus_body}),
    ),
    http.get(/\/api\/v1\/courses\/2\/users.*/, () => HttpResponse.json(staff)),
    http.put('/api/v1/users/self/settings', () => HttpResponse.json({})),
    http.put(/\/api\/v1\/users\/\d+\/colors.*/, () => HttpResponse.json([])),
    http.post(/\/api\/graphql/, () => HttpResponse.json({data: MOCK_QUERY_CARDS_RESPONSE})),
  )
  fakeENV.setup(defaultEnv)
})

afterEach(() => {
  server.resetHandlers()
  fakeENV.teardown()
  resetCardCache()
  sessionStorage.clear()
  window.location.hash = ''
  destroyContainer()
})

afterAll(() => {
  server.close()
})

// These are the tests that needed to be modified when
// the dashboard_graphql_integration feature flag was turned on
describe('K-5 Dashboard with dashboard_graphql_integration on', () => {
  const queryKey = [
    'dashboard_cards',
    {userID: defaultEnv.current_user_id},
  ]

  beforeEach(() => {
    fakeENV.setup({
      ...defaultEnv,
      FEATURES: {
        ...defaultEnv?.FEATURES,
        dashboard_graphql_integration: true,
      },
    })
    queryClient.setQueryData(queryKey, MOCK_QUERY_CARDS_RESPONSE)
  })
  describe('Homeroom Section', () => {
    it('shows loading skeletons for course cards while they load', () => {
      queryClient.clear()
      // Create a new query client with default options to simulate loading state
      const loadingQueryClient = new ReactQuery.QueryClient({
        defaultOptions: {
          queries: {
            retry: false,
            // Force loading state
            enabled: false,
          },
        },
      })

      const {container} = testingLibraryRender(
        <ReactQuery.QueryClientProvider client={loadingQueryClient}>
          <K5Dashboard {...defaultProps} />
        </ReactQuery.QueryClientProvider>,
      )
      expect(container.querySelector('[data-testid="skeleton-wrapper"]')).toBeInTheDocument()
    })

  })
})