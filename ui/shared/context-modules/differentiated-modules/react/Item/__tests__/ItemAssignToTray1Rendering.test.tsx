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

import {cleanup} from '@testing-library/react'
import {
  renderComponent,
  server,
  setupBaseMocks,
  setupEnv,
  setupFlashHolder,
} from './ItemAssignToTrayTestUtils'

describe('ItemAssignToTray - Rendering', () => {
  const originalLocation = window.location

  beforeAll(() => {
    setupFlashHolder()
    server.listen()
  })

  beforeEach(() => {
    setupEnv()
    setupBaseMocks()
    vi.resetAllMocks()
  })

  afterEach(() => {
    Object.defineProperty(window, 'location', {value: originalLocation, writable: true})
    server.resetHandlers()
    cleanup()
  })

  afterAll(() => {
    server.close()
  })

  it('renders basic elements', () => {
    const {getByText, getByLabelText, container} = renderComponent()
    expect(getByText('Item Name')).toBeInTheDocument()
    expect(getByText('Assignment | 10 pts')).toBeInTheDocument()
    expect(getByLabelText('Edit assignment Item Name')).toBeInTheDocument()
    expect(container.querySelector('#manage-assign-to-container')).toBeInTheDocument()
  })

  it('renders icon correctly', async () => {
    const {getByTestId, findAllByTestId} = renderComponent()
    // Wait for cards to load
    await findAllByTestId('item-assign-to-card')
    const icon = getByTestId('icon-assignment')
    expect(icon).toBeInTheDocument()
  }, 30000)

  it('does not render header or footer if not a tray', async () => {
    const {queryByText, queryByLabelText, findAllByTestId, container} = renderComponent({
      isTray: false,
    })
    expect(queryByText('Item Name')).not.toBeInTheDocument()
    expect(queryByText('Assignment | 10 pts')).not.toBeInTheDocument()
    expect(queryByLabelText('Edit assignment Item Name')).not.toBeInTheDocument()
    expect(queryByText('Save')).not.toBeInTheDocument()
    expect(container.querySelector('#manage-assign-to-container')).toBeInTheDocument()
    const cards = await findAllByTestId('item-assign-to-card')
    expect(cards).toHaveLength(3)
    expect(cards[0]).toHaveTextContent('Dates for all assignees')
  })

  it('renders a quiz', () => {
    const {getByTestId, getByText} = renderComponent({itemType: 'quiz', iconType: 'quiz'})
    expect(getByText('Quiz | 10 pts')).toBeInTheDocument()
    const icon = getByTestId('icon-quiz')
    expect(icon).toBeInTheDocument()
  })

  it('renders a page', () => {
    const {getByTestId, getByText} = renderComponent({itemType: 'page', iconType: 'page'})
    expect(getByText('Page | 10 pts')).toBeInTheDocument()
    const icon = getByTestId('icon-page')
    expect(icon).toBeInTheDocument()
  })

  it('renders Save button', () => {
    const {getByText} = renderComponent({useApplyButton: false})
    expect(getByText('Save')).toBeInTheDocument()
  })

  it("renders Save button when it hasn't been passed", () => {
    const {getByText} = renderComponent()
    expect(getByText('Save')).toBeInTheDocument()
  })

  it('renders Apply button', () => {
    const {getByText} = renderComponent({useApplyButton: true})
    expect(getByText('Apply')).toBeInTheDocument()
  })

  describe('pointsPossible display', () => {
    it('does not render points display if undefined', () => {
      const {getByText, queryByText, getByLabelText} = renderComponent({pointsPossible: undefined})
      expect(getByText('Item Name')).toBeInTheDocument()
      expect(getByText('Assignment')).toBeInTheDocument()
      expect(getByLabelText('Edit assignment Item Name')).toBeInTheDocument()
      expect(queryByText('pts')).not.toBeInTheDocument()
      expect(queryByText('pt')).not.toBeInTheDocument()
    })

    it('renders with 0 points', () => {
      const {getByText} = renderComponent({pointsPossible: 0})
      expect(getByText('Assignment | 0 pts')).toBeInTheDocument()
    })

    it('renders singular with 1 point', () => {
      const {getByText} = renderComponent({pointsPossible: 1})
      expect(getByText('Assignment | 1 pt')).toBeInTheDocument()
    })

    it('renders fractional points', () => {
      const {getByText} = renderComponent({pointsPossible: 100.5})
      expect(getByText('Assignment | 100.5 pts')).toBeInTheDocument()
    })

    it('renders a normal amount of points', () => {
      const {getByText} = renderComponent({pointsPossible: 25})
      expect(getByText('Assignment | 25 pts')).toBeInTheDocument()
    })
  })

  it('calls onClose when close button is clicked', () => {
    const onClose = vi.fn()
    const {getByRole} = renderComponent({onClose})
    getByRole('button', {name: 'Close'}).click()
    expect(onClose).toHaveBeenCalled()
  })

  it('calls onDismiss when the cancel button is clicked', () => {
    const onDismiss = vi.fn()
    const {getByRole} = renderComponent({onDismiss})
    getByRole('button', {name: 'Cancel'}).click()
    expect(onDismiss).toHaveBeenCalled()
  })

  // TODO: flaky in Vitest - times out waiting for cards to load
  it.skip('calls customAddCard if passed when a card is added', async () => {
    const customAddCard = vi.fn()
    const {getAllByTestId, findAllByTestId} = renderComponent({onAddCard: customAddCard})

    // Wait for cards to load first
    await findAllByTestId('item-assign-to-card')

    getAllByTestId('add-card')[0].click()
    expect(customAddCard).toHaveBeenCalled()
  })
})
