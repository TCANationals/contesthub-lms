/*
 * Copyright (C) 2018 - present Instructure, Inc.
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
import {render} from '@testing-library/react'
import {MockedQueryProvider} from '@canvas/test-utils/query'
import {mockAssignmentAndSubmission} from '@canvas/assignments/graphql/studentMocks'
import injectGlobalAlertContainers from '@canvas/util/react/testing/injectGlobalAlertContainers'
import StudentContent from '../StudentContent'
import ContextModuleApi from '../../apis/ContextModuleApi'

injectGlobalAlertContainers()

vi.mock('../AttemptSelect')

vi.mock('../../apis/ContextModuleApi')

describe('Assignment Student Content View', () => {
  let oldEnv

  beforeEach(() => {
    oldEnv = window.ENV
    window.ENV = {...window.ENV}
    ContextModuleApi.getContextModuleData.mockResolvedValue({})
  })

  afterEach(() => {
    window.ENV = oldEnv
  })

  describe('concluded enrollment notice', () => {
    const concludedMatch = /your enrollment in this course has been concluded/

    beforeEach(() => {
      oldEnv = window.ENV
      window.ENV.can_submit_assignment_from_section = true
      window.ENV = {...window.ENV}
    })

    afterEach(() => {
      window.ENV = oldEnv
    })

    it('renders when the current enrollment is concluded', async () => {
      window.ENV.enrollment_state = 'completed'

      const props = await mockAssignmentAndSubmission()
      const {getByText} = render(
        <MockedQueryProvider>
          <StudentContent {...props} />
        </MockedQueryProvider>,
      )

      expect(getByText(concludedMatch)).toBeInTheDocument()
    })

    it('renders when the enrollment for the section the assignment is assigned to is concluded', async () => {
      window.ENV.can_submit_assignment_from_section = false
      const props = await mockAssignmentAndSubmission()
      const {getByText} = render(
        <MockedQueryProvider>
          <StudentContent {...props} />
        </MockedQueryProvider>,
      )

      expect(getByText(concludedMatch)).toBeInTheDocument()
    })

    it('does not render when the current enrollment is not concluded', async () => {
      const props = await mockAssignmentAndSubmission()
      const {queryByText} = render(
        <MockedQueryProvider>
          <StudentContent {...props} />
        </MockedQueryProvider>,
      )

      expect(queryByText(concludedMatch)).not.toBeInTheDocument()
    })
  })

  describe('Unpublished module', () => {
    it('renders UnpublishedModule', async () => {
      const props = await mockAssignmentAndSubmission()
      props.assignment.env.belongsToUnpublishedModule = true
      const {getByText} = render(
        <MockedQueryProvider>
          <StudentContent {...props} />
        </MockedQueryProvider>,
      )
      expect(
        getByText('This assignment is part of an unpublished module and is not available yet.'),
      ).toBeInTheDocument()
    })
  })
})
