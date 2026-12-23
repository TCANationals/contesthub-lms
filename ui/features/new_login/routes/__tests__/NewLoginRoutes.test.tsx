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

import {act, render, screen, waitFor} from '@testing-library/react'
import React from 'react'
import {MemoryRouter, Routes, Outlet} from 'react-router-dom'
import {useNewLoginData} from '../../context'
import {NewLoginRoutes} from '../NewLoginRoutes'

vi.mock('../../assets/images/instructure.svg', () => ({default: 'instructure.svg'}))
vi.mock('../../pages/SignIn', () => ({default: () => <div>Sign In Page</div>}))
vi.mock('../../pages/ForgotPassword', () => ({default: () => <div>Forgot Password Page</div>}))
vi.mock('../../layouts/LoginLayout', () => ({
  default: () => {
    return <Outlet />
  },
}))
vi.mock('../../shared/HelpTray', () => ({default: () => null}))
vi.mock('@instructure/ui-img', () => {
  const Img = ({src, alt}: {src: string; alt: string}) => <img src={src} alt={alt} />
  return {Img}
})
vi.mock('react-router-dom', async () => {
  const originalModule = await vi.importActual('react-router-dom')
  return {
    ...originalModule,
    ScrollRestoration: () => null,
  }
})
vi.mock('../../context/NewLoginDataContext', async () => ({
  ...(await vi.importActual('../../context/NewLoginDataContext')),
  useNewLoginData: vi.fn(),
}))

const mockUseNewLoginData = useNewLoginData as ReturnType<typeof vi.fn>

describe('NewLoginRoutes', () => {
  beforeEach(() => {
    const marker = document.createElement('div')
    marker.setAttribute('id', 'new_login_safe_to_mount')
    document.body.appendChild(marker)

    mockUseNewLoginData.mockReturnValue({
    })
    vi.clearAllMocks()
  })

  afterEach(() => {
    document.getElementById('new_login_safe_to_mount')?.remove()
  })

  it('renders SignIn component at /login/canvas', async () => {
    await act(async () => {
      render(
        <MemoryRouter initialEntries={['/login/canvas']}>
          <Routes>{NewLoginRoutes}</Routes>
        </MemoryRouter>,
      )
    })
    await waitFor(() => expect(screen.getByText('Sign In Page')).toBeInTheDocument())
  })

  it('renders ForgotPassword component at /login/canvas/forgot-password', async () => {
    await act(async () => {
      render(
        <MemoryRouter initialEntries={['/login/canvas/forgot-password']}>
          <Routes>{NewLoginRoutes}</Routes>
        </MemoryRouter>,
      )
    })
    await waitFor(() => expect(screen.getByText('Forgot Password Page')).toBeInTheDocument())
  })

})
