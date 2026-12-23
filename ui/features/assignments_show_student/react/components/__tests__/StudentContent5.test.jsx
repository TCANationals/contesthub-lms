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

  it('keeps the judge masking preference out of posted grade details', async () => {
    const props = await mockAssignmentAndSubmission()
    props.submission = {...props.submission, hideGradeFromStudent: false, grade: '10'}
    const {queryByText} = render(
      <MockedQueryProvider>
        <StudentContent {...props} />
      </MockedQueryProvider>,
    )
    expect(queryByText(/Anonymous Grading/)).not.toBeInTheDocument()
  })
})
