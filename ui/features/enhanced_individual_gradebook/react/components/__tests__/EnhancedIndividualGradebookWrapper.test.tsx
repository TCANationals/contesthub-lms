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
import {render, screen, within} from '@testing-library/react'
import {MemoryRouter} from 'react-router-dom'
import {MockedQueryProvider} from '@canvas/test-utils/query'
import fakeENV from '@canvas/test-utils/fakeENV'
import {setGradebookOptions, setupCanvasQueries} from './fixtures'
import EnhancedIndividualGradebookWrapper from '../EnhancedIndividualGradebookWrapper'

vi.mock('@canvas/grading/FinalGradeOverrideApi', () => ({
  getFinalGradeOverrides: async () => ({finalGradeOverrides: {}}),
}))

describe('EnhancedIndividualGradebookWrapper', () => {
  beforeEach(() => {
    fakeENV.setup({...setGradebookOptions(), FEATURES: {instui_nav: true}})
    setupCanvasQueries()
  })

  afterEach(() => {
    fakeENV.teardown()
  })

  it('opens individual grading with student and assignment selectors', async () => {
    render(
      <MemoryRouter>
        <MockedQueryProvider>
          <EnhancedIndividualGradebookWrapper />
        </MockedQueryProvider>
      </MemoryRouter>,
    )

    expect(
      await screen.findByText('Select a student and an assignment to view and edit grades.'),
    ).toBeInTheDocument()
    const student = within(screen.getByTestId('content-selection-student'))
    const assignment = within(screen.getByTestId('content-selection-assignment'))
    expect(await student.findByText('No Student Selected')).toBeInTheDocument()
    expect(await assignment.findByText('No Assignment Selected')).toBeInTheDocument()
  })
})
