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

import {render, screen} from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import React from 'react'
import CanvasModal from '../Modal'
import fakeENV from '@canvas/test-utils/fakeENV'

describe('CanvasModal', () => {
  beforeEach(() => {
    fakeENV.setup()
  })

  afterEach(() => {
    fakeENV.teardown()
  })
  it('renders a header, close button, and children', async () => {
    const handleDismiss = vi.fn()
    render(
      <CanvasModal
        open={true}
        label="Do the thing"
        closeButtonLabel="Dismiss dialog"
        onDismiss={handleDismiss}
        footer={<span>The Footer</span>}
      >
        Dialog Content
      </CanvasModal>,
    )

    const heading = screen.getByRole('heading', {name: 'Do the thing'})
    expect(heading.tagName).toBe('H2')
    expect(screen.getByText('Dialog Content')).toBeInTheDocument()
    expect(screen.getByText('The Footer')).toBeInTheDocument()

    const closeButton = screen.getByRole('button', {name: 'Dismiss dialog'})
    expect(closeButton).toBeInTheDocument()
    await userEvent.click(closeButton)
    expect(handleDismiss).toHaveBeenCalled()
  })

})
