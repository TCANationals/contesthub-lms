/*
 * Copyright (C) 2023 - present Instructure, Inc.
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
import {fireEvent, render, waitFor} from '@testing-library/react'
import {MockedQueryProvider} from '@canvas/test-utils/query'
import {RubricForm, type RubricFormComponentProp} from '../index'
import {destroyContainer as destroyFlashAlertContainer} from '@canvas/alerts'
import fakeEnv from '@canvas/test-utils/fakeENV'

vi.mock('../queries/RubricFormQueries', async () => ({
  ...(await vi.importActual('../queries/RubricFormQueries')),
  saveRubric: vi.fn(),
}))

/**
 * Tests for save button validation that require opening the criterion modal.
 * These are split out from RubricForm2.test.tsx to avoid CI timeouts.
 * Additional slow whitespace validation tests moved to separate files:
 * - RubricFormSaveButtonWhitespace255.test.tsx
 * - RubricFormSaveButtonWhitespace254.test.tsx
 */
describe('RubricForm Save Button with Criteria Tests', () => {
  beforeEach(() => {
    fakeEnv.setup({
      context_asset_string: 'user_1',
    })
  })

  afterEach(() => {
    vi.resetAllMocks()
    fakeEnv.teardown()
    destroyFlashAlertContainer()
  })

  const renderComponent = (props?: Partial<RubricFormComponentProp>) => {
    return render(
      <MockedQueryProvider>
        <RubricForm
          criterionUseRangeEnabled={false}
          canManageRubrics={true}
          onCancel={() => {}}
          onSaveRubric={() => {}}
          accountId="1"
          showAdditionalOptions={true}
          {...props}
        />
      </MockedQueryProvider>,
    )
  }

  const addCriterionToRubric = async (getByTestId: ReturnType<typeof render>['getByTestId']) => {
    fireEvent.click(getByTestId('add-criterion-button'))
    await waitFor(() => {
      expect(getByTestId('rubric-criterion-modal')).toBeInTheDocument()
    })
    fireEvent.change(getByTestId('rubric-criterion-name-input'), {
      target: {value: 'New Criterion Test'},
    })
    fireEvent.click(getByTestId('rubric-criterion-save'))
  }

  it('save button is enabled when title is not empty and there is criteria', async () => {
    const {getByTestId} = renderComponent()
    const titleInput = getByTestId('rubric-form-title')
    fireEvent.change(titleInput, {target: {value: 'Rubric 1'}})

    await addCriterionToRubric(getByTestId)

    await waitFor(() => {
      expect(getByTestId('save-rubric-button')).toBeEnabled()
    })
  }, 30000)
})
