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
import {render, act, fireEvent} from '@testing-library/react'
import {DashboardHeader} from '../DashboardHeader'
import injectGlobalAlertContainers from '@canvas/util/react/testing/injectGlobalAlertContainers'

injectGlobalAlertContainers()

vi.useFakeTimers()

const defaultEnv = {
  current_user: {id: '1'},
  current_user_roles: ['user', 'student'],
  MOMENT_LOCALE: 'en',
  TIMEZONE: 'UTC',
}

const defaultProps = {
  allowElementaryDashboard: false,
}

const FakeDashboardHeader = props => (
  <>
    <DashboardHeader id="dashboard_header_container" {...props} />
    <div id="flashalert_message_holder" style={{display: 'block'}} />
    <div id="dashboard-activity" style={{display: 'block'}} />
    <div id="DashboardCard_Container" style={{display: 'block'}} />
    <div id="application" />
  </>
)

describe('DashboardHeader', () => {
  let saveDashboardViewSpy
  let cardLoadSpy

  beforeEach(() => {
    window.ENV = {
      ...defaultEnv,
      MOMENT_LOCALE: 'en',
      TIMEZONE: 'UTC',
      PREFERENCES: {},
    }
    saveDashboardViewSpy = vi
      .spyOn(DashboardHeader.prototype, 'saveDashboardView')
      .mockImplementation(() => {})
    cardLoadSpy = vi.spyOn(DashboardHeader.prototype, 'loadCardDashboard')
    document.body.innerHTML = ''
    document.body.innerHTML = `
      <div id="dashboard-activity" style="display: block;"></div>
      <div id="DashboardCard_Container" style="display: none;"></div>
      <div id="right-side-wrapper" style="display: none;"></div>
    `
  })

  afterEach(() => {
    saveDashboardViewSpy.mockRestore()
    cardLoadSpy.mockRestore()
    document.body.innerHTML = ''
  })

  it('renders', () => {
    const {container} = render(
      <DashboardHeader />,
    )
    expect(container).toBeTruthy()
  })

  it('switches between dashboard views', async () => {
    const {getByRole} = render(
      <FakeDashboardHeader dashboard_view="activity" />,
    )

    const dashboardActivity = document.getElementById('dashboard-activity')
    const dashboardCards = document.getElementById('DashboardCard_Container')

    // Initial state should show activity view
    expect(dashboardActivity.style.display).toBe('block')
    expect(dashboardCards.style.display).toBe('none')

    // Open menu and switch to cards view
    const menuButton = getByRole('button', {name: /dashboard options/i})
    await act(async () => {
      fireEvent.click(menuButton)
    })

    const cardsButton = getByRole('menuitemradio', {name: /card view/i})
    await act(async () => {
      fireEvent.click(cardsButton)
    })

    // Should now show cards view
    expect(dashboardActivity.style.display).toBe('none')
    expect(dashboardCards.style.display).toBe('block')

    // Switch back to activity view
    await act(async () => {
      fireEvent.click(menuButton)
    })

    const activityButton = getByRole('menuitemradio', {name: /recent activity/i})
    await act(async () => {
      fireEvent.click(activityButton)
    })

    // Should show activity view again
    expect(dashboardActivity.style.display).toBe('block')
    expect(dashboardCards.style.display).toBe('none')
  })
})
