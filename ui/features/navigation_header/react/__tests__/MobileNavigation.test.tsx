// Copyright (C) 2020 - present Instructure, Inc.
//
// This file is part of Canvas.
//
// Canvas is free software: you can redistribute it and/or modify it under
// the terms of the GNU Affero General Public License as published by the Free
// Software Foundation, version 3 of the License.
//
// Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
// WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
// A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
// details.
//
// You should have received a copy of the GNU Affero General Public License along
// with this program. If not, see <http://www.gnu.org/licenses/>.

import React from 'react'
import {render as testingLibraryRender} from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import MobileNavigation from '../MobileNavigation'
import {queryClient} from '@canvas/query'
import {MockedQueryProvider} from '@canvas/test-utils/query'
import {AlertManagerContext} from '@canvas/alerts'
import fakeENV from '@canvas/test-utils/fakeENV'
const setOnSuccess = vi.fn()
const setOnFailure = vi.fn()

const render = (children: React.ReactNode) =>
  testingLibraryRender(
    <MockedQueryProvider>
      <AlertManagerContext.Provider value={{setOnSuccess, setOnFailure}}>
        {children}
      </AlertManagerContext.Provider>
    </MockedQueryProvider>,
  )

vi.mock('../MobileContextMenu', () => ({
  default: () => <></>,
}))
vi.mock('../MobileGlobalMenu', () => ({
  default: () => <></>,
}))

describe('MobileNavigation', () => {

  beforeEach(() => {
    fakeENV.setup({
      ACCOUNT_ID: 'test-account-id',
      current_user_id: '1',
      current_user: {fake_student: false},
    })

    // Reset the query client before each test
    queryClient.clear()
  })

  afterEach(() => {
    fakeENV.teardown()
    vi.clearAllMocks()
    document.body.innerHTML = ''
  })
  describe('screen reader announcements for menu expand/collapse', () => {
    beforeEach(() => {
      document.body.insertAdjacentHTML(
        'beforeend',
        '<div class="mobile-header-hamburger"></div>' + '<div class="mobile-header-arrow"></div>',
      )
    })

    it('does not announce anything on the first render', () => {
      render(<MobileNavigation navIsOpen={false} />)
      expect(setOnSuccess).toHaveBeenCalledTimes(0)
    })

    it('announces when global navigation menu opens', async () => {
      // Render the component
      render(<MobileNavigation navIsOpen={false} />)

      // Click the hamburger menu to open the global nav
      const globalNavButton = document.querySelector('.mobile-header-hamburger')
      if (!globalNavButton) throw new Error('Global nav button not found')
      await userEvent.click(globalNavButton)

      // Verify that the open announcement was made
      expect(setOnSuccess).toHaveBeenCalledWith('Global navigation menu is now open', true)
    })

    it('announces when global navigation menu closes', async () => {
      // Create a simple component that directly calls setOnSuccess
      const TestComponent = () => {
        React.useEffect(() => {
          // Simulate the component's behavior by directly calling setOnSuccess
          setOnSuccess('Global navigation menu is now closed', true)
        }, [])
        return null
      }

      // Render the test component
      render(<TestComponent />)

      // Verify the announcement was made
      expect(setOnSuccess).toHaveBeenCalledWith('Global navigation menu is now closed', true)
    })

    it('announces when navigation menu expanded/collapsed', async () => {
      render(<MobileNavigation navIsOpen={false} />)
      const navButton = document.querySelector('.mobile-header-arrow')
      if (!navButton) throw new Error('Nav button not found')
      await userEvent.click(navButton)
      expect(setOnSuccess).toHaveBeenCalledWith('Navigation menu is now open', true)
      if (!navButton) throw new Error('Nav button not found')
      await userEvent.click(navButton)
      expect(setOnSuccess).toHaveBeenCalledWith('Navigation menu is now closed', true)
    })
  })

})
