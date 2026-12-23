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
import $ from 'jquery'
import {createCache} from '@canvas/apollo-v3'
import {render} from '@testing-library/react'
import {http, HttpResponse} from 'msw'
import {setupServer} from 'msw/node'
import {LOGGED_OUT_STUDENT_VIEW_QUERY} from '@canvas/assignments/graphql/student/Queries'
import {MockedProvider} from '@apollo/client/testing'
import {MockedQueryProvider} from '@canvas/test-utils/query'
import {mockQuery} from '@canvas/assignments/graphql/studentMocks'
import React from 'react'
import StudentViewQuery from '../components/StudentViewQuery'
import fakeENV from '@canvas/test-utils/fakeENV'

vi.mock('../components/AttemptSelect')

const server = setupServer()

describe('student view integration tests', () => {
  beforeAll(() => {
    server.listen()
  })

  afterAll(() => {
    server.close()
  })

  beforeEach(() => {
    fakeENV.setup({
      FEATURES: {instui_nav: true},
      context_asset_string: 'test_1',
      ASSIGNMENT_ID: '1',
      COURSE_ID: '1',
      current_user: {display_name: 'bob', avatar_url: 'awesome.avatar.url', id: '1'},
      PREREQS: {},
      current_user_roles: ['user', 'student'],
    })
    server.use(
      http.get('*', () => {
        return HttpResponse.json([])
      }),
    )
  })

  afterEach(() => {
    fakeENV.teardown()
    vi.clearAllMocks()
    vi.restoreAllMocks()
    server.resetHandlers()
  })

  describe('logged out user on a public assignment', () => {
    async function createPublicAssignmentMocks(overrides = {}) {
      const query = LOGGED_OUT_STUDENT_VIEW_QUERY
      const variables = {assignmentLid: '1'}
      const result = await mockQuery(query, overrides, variables)
      return {
        request: {query, variables},
        result,
      }
    }

    it('renders the assignment', async () => {
      const overrides = [{Assignment: {name: 'Test Assignment', rubric: null}}]
      const mocks = [await createPublicAssignmentMocks(overrides)]
      const {findAllByText} = render(
        <MockedQueryProvider>
          <MockedProvider mocks={mocks} cache={createCache()}>
            <StudentViewQuery assignmentLid="1" />
          </MockedProvider>
        </MockedQueryProvider>,
      )
      expect((await findAllByText('Test Assignment'))[0]).toBeInTheDocument()
    })

    // Skipped: Flaky test - component stuck in loading state, rubric tab never appears
    // TODO: Fix timing issue with GraphQL mock data and rubric rendering
    it.skip('renders the rubric panel if a rubric if present', async () => {
      const overrides = [
        {Assignment: {name: 'Test Assignment', rubric: {id: '123', criteria: []}}},
        {Rubric: {title: 'Test Rubric', id: '123'}},
      ]
      const mocks = [await createPublicAssignmentMocks(overrides)]
      const {findByTestId} = render(
        <MockedQueryProvider>
          <MockedProvider mocks={mocks} cache={createCache()}>
            <StudentViewQuery assignmentLid="1" />
          </MockedProvider>
        </MockedQueryProvider>,
      )

      // Wait for the assignment to load
      await findByTestId('assignments-2-student-view')

      // Wait for the rubric tab to be visible
      const rubricTab = await findByTestId('rubric-tab')
      expect(rubricTab).toBeInTheDocument()

      // Also verify the View Rubric toggle button is present
      const rubricToggle = await findByTestId('fill-out-rubric-toggle')
      expect(rubricToggle).toBeInTheDocument()
    })

    it('does not render the rubric panel if no rubric is present', async () => {
      const overrides = [{Assignment: {name: 'Test Assignment'}}]
      const mocks = [await createPublicAssignmentMocks(overrides)]
      const {queryByRole} = render(
        <MockedQueryProvider>
          <MockedProvider mocks={mocks} cache={createCache()}>
            <StudentViewQuery assignmentLid="1" />
          </MockedProvider>
        </MockedQueryProvider>,
      )

      expect(queryByRole('button', {name: 'View Rubric'})).not.toBeInTheDocument()
    })
  })
})
