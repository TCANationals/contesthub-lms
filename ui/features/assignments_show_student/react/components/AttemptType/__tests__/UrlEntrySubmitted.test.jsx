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

import {USER_GROUPS_QUERY} from '@canvas/assignments/graphql/student/Queries'
import {render} from '@testing-library/react'
import React from 'react'
import {mockAssignmentAndSubmission, mockQuery} from '@canvas/assignments/graphql/studentMocks'
import {MockedProvider} from '@apollo/client/testing'

import UrlEntry from '../UrlEntry'

async function createGraphqlMocks() {
  const userGroupOverrides = [{Node: () => ({__typename: 'User'})}]

  const userGroupsResult = await mockQuery(USER_GROUPS_QUERY, userGroupOverrides, {userID: '1'})
  return [
    {
      request: {
        query: USER_GROUPS_QUERY,
        variables: {userID: '1'},
      },
      result: userGroupsResult,
    },
  ]
}

async function makeProps(overrides) {
  const assignmentAndSubmission = await mockAssignmentAndSubmission(overrides)
  const props = {
    ...assignmentAndSubmission,
    createSubmissionDraft: vi.fn().mockResolvedValue({}),
    updateEditingDraft: vi.fn(),
    focusOnInit: false,
    errorMessage: '',
  }
  return props
}

describe('UrlEntry - Submitted', () => {
  it('renders a link to the submitted url', async () => {
    const props = await makeProps({
      Submission: {
        attachment: {_id: '1'},
        state: 'submitted',
        url: 'http://www.google.com',
      },
    })
    const {getByText} = render(<UrlEntry {...props} />)

    expect(getByText('http://www.google.com')).toBeInTheDocument()
  })
})

describe('UrlEntry - Graded', () => {
  it('renders a link to the submitted url when graded post-submission', async () => {
    const props = await makeProps({
      Submission: {
        attachment: {_id: '1'},
        state: 'graded',
        attempt: 1,
        url: 'http://www.google.com',
      },
    })
    const {getByText} = render(<UrlEntry {...props} />)

    expect(getByText('http://www.google.com')).toBeInTheDocument()
  })

  it('renders the URL input when graded pre-submission', async () => {
    const props = await makeProps({
      Submission: {
        state: 'graded',
        attempt: 0,
      },
    })
    const mocks = await createGraphqlMocks()
    const {getByTestId} = render(
      <MockedProvider mocks={mocks}>
        <UrlEntry {...props} />
      </MockedProvider>,
    )

    expect(getByTestId('url-entry')).toBeInTheDocument()
  })
})
