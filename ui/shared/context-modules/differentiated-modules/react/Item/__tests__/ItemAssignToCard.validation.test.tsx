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

import {createRef} from 'react'
import {render, waitFor} from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import ItemAssignToCard, {
  type ItemAssignToCardProps,
  type ItemAssignToCardRef,
} from '../ItemAssignToCard'
import {SECTIONS_DATA, STUDENTS_DATA} from '../../__tests__/mocks'
import fetchMock from 'fetch-mock'
import {queryClient} from '@canvas/query'
import {MockedQueryProvider} from '@canvas/test-utils/query'
import fakeEnv from '@canvas/test-utils/fakeENV'

const props: ItemAssignToCardProps = {
  courseId: '1',
  disabledOptionIdsRef: {current: []},
  selectedAssigneeIds: [],
  onCardAssignmentChange: () => {},
  cardId: 'assign-to-card-001',
  due_at: null,
  original_due_at: null,
  unlock_at: null,
  lock_at: null,
  onDelete: undefined,
  removeDueDateInput: false,
  onValidityChange: () => {},
}
const renderComponent = (
  overrides: Partial<ItemAssignToCardProps> = {},
  ref = createRef<ItemAssignToCardRef>(),
) => {
  const result = render(
    <MockedQueryProvider>
      <ItemAssignToCard {...props} {...overrides} ref={ref} />
    </MockedQueryProvider>,
  )
  return {...result, ref}
}

describe('ItemAssignToCard - Validation', () => {
  const ASSIGNMENT_OVERRIDES_URL = `/api/v1/courses/1/modules/2/assignment_overrides?per_page=100`
  const COURSE_SETTINGS_URL = `/api/v1/courses/1/settings`
  const SECTIONS_URL = /\/api\/v1\/courses\/.+\/sections\?per_page=\d+/

  beforeAll(() => {
    if (!document.getElementById('flash_screenreader_holder')) {
      const liveRegion = document.createElement('div')
      liveRegion.id = 'flash_screenreader_holder'
      liveRegion.setAttribute('role', 'alert')
      document.body.appendChild(liveRegion)
    }
  })

  beforeEach(() => {
    fakeEnv.setup()
    fetchMock.get(SECTIONS_URL, SECTIONS_DATA)
    queryClient.setQueryData(['students', props.courseId, {per_page: 100}], STUDENTS_DATA)
    fetchMock.get(ASSIGNMENT_OVERRIDES_URL, [])
    fetchMock.get(COURSE_SETTINGS_URL, {hide_final_grades: false})
  })

  afterEach(() => {
    fetchMock.restore()
    fakeEnv.teardown()
  })

  it('show error when date field is blank and time field has value on blur', async () => {
    const {getAllByLabelText, getAllByText} = renderComponent()
    const timeInput = getAllByLabelText('Time')[0]

    await userEvent.type(timeInput, '3:30 PM')
    await userEvent.tab()

    await waitFor(async () => {
      expect(timeInput).toHaveValue('3:30 PM')
      expect(await getAllByText('Invalid date')[0]).toBeInTheDocument()
    })
  })

  it('clears date field and time field when date field is manually cleared on blur', async () => {
    const due_at = '2023-10-05T12:00:00Z'
    const {getAllByLabelText, getByLabelText} = renderComponent({due_at})
    const dateInput = getByLabelText('Due Date')
    const timeInput = getAllByLabelText('Time')[0]

    await userEvent.clear(dateInput)
    await userEvent.tab()

    await waitFor(async () => {
      expect(dateInput).toHaveValue('')
      expect(timeInput).toHaveValue('')
    })
  })

  describe('focusInputs - date ordering errors', () => {
    it('focuses the due date input when unlock_at is after due_at', async () => {
      const onValidityChange = vi.fn()
      const {ref, getByLabelText} = renderComponent({
        selectedAssigneeIds: ['course_1'],
        due_at: '2023-10-05T12:00:00Z',
        unlock_at: '2023-10-10T12:00:00Z', // unlock after due: invalid
        lock_at: null,
        onValidityChange,
      })

      // Wait for validation errors to be populated
      await waitFor(() => {
        expect(onValidityChange).toHaveBeenCalledWith(expect.any(String), false)
      })

      ref.current?.focusInputs()
      expect(getByLabelText('Due Date')).toHaveFocus()
    })

    it('focuses the lock date input when lock_at is before unlock_at (unlock > lock)', async () => {
      const onValidityChange = vi.fn()
      const {ref, getByLabelText} = renderComponent({
        selectedAssigneeIds: ['course_1'],
        due_at: null,
        unlock_at: '2023-10-10T12:00:00Z',
        lock_at: '2023-10-05T12:00:00Z', // lock before unlock: error on unlock_at
        onValidityChange,
      })

      await waitFor(() => {
        expect(onValidityChange).toHaveBeenCalledWith(expect.any(String), false)
      })

      ref.current?.focusInputs()
      expect(getByLabelText('Until')).toHaveFocus()
    })

    it('focuses the lock date input when lock_at is before due_at', async () => {
      const onValidityChange = vi.fn()
      const {ref, getByLabelText} = renderComponent({
        selectedAssigneeIds: ['course_1'],
        due_at: '2023-10-10T12:00:00Z',
        unlock_at: null,
        lock_at: '2023-10-05T12:00:00Z', // lock before due: error on lock_at
        onValidityChange,
      })

      await waitFor(() => {
        expect(onValidityChange).toHaveBeenCalledWith(expect.any(String), false)
      })

      ref.current?.focusInputs()
      expect(getByLabelText('Until')).toHaveFocus()
    })
  })
})
