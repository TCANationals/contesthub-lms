// Copyright (C) 2023 - present Instructure, Inc.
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
import {cleanup, fireEvent, render, screen} from '@testing-library/react'
import SideNav, {InformationIconEnum} from '../SideNav'
import {QueryClient} from '@tanstack/react-query'
import {MockedQueryClientProvider} from '@canvas/test-utils/query'
import fakeENV from '@canvas/test-utils/fakeENV'

const queryClient = new QueryClient()

const baseEnvConfig = {
  current_user: {
    id: '',
    avatar_image_url: 'testSrc',
    anonymous_id: '',
    display_name: 'Test DisplayName',
    html_url: '',
    pronouns: '',
  },
  SETTINGS: {
    collapse_global_nav: false,
  },
  K5_USER: false,
  help_link_icon: 'help',
}

describe('SideNav', () => {
  afterEach(() => {
    cleanup()
    fakeENV.teardown()
  })

  beforeEach(() => {
    fakeENV.setup(baseEnvConfig)
  })

  it('renders', () => {
    expect(() =>
      render(
        <MockedQueryClientProvider client={queryClient}>
          <SideNav />
        </MockedQueryClientProvider>,
      ),
    ).not.toThrow()
  })

  it('should render the sidenav div with full height', () => {
    render(
      <MockedQueryClientProvider client={queryClient}>
        <SideNav />
      </MockedQueryClientProvider>,
    )
    const sideNavContainer = screen.getByTestId('sidenav-container')
    expect(sideNavContainer).toHaveStyle('height: 100%;')
  })

  it('should render the logo component with canvas logo as default', () => {
    render(
      <MockedQueryClientProvider client={queryClient}>
        <SideNav />
      </MockedQueryClientProvider>,
    )
    const sideNavHeaderLogo = screen.getByTestId('sidenav-header-logo')
    expect(sideNavHeaderLogo).toBeInTheDocument()
    const iconCanvasLogo = screen.getByTestId('sidenav-canvas-logo')
    expect(iconCanvasLogo).toBeInTheDocument()
  })

  it('should render the avatar component with the corresponding src from ENV', () => {
    render(
      <MockedQueryClientProvider client={queryClient}>
        <SideNav />
      </MockedQueryClientProvider>,
    )
    const avatarComponent = screen.getByTestId('sidenav-user-avatar')
    expect(avatarComponent).toHaveAttribute('src', 'testSrc')
  })

  it('should set primary-nav-expanded class in body when sidenav is expanded', () => {
    render(
      <MockedQueryClientProvider client={queryClient}>
        <SideNav />
      </MockedQueryClientProvider>,
    )
    const sideNavContainer = screen.getByTestId('sidenav-container')
    fireEvent.click(sideNavContainer)
    expect(document.body).toHaveClass('primary-nav-expanded')
  })

  describe('Tests Custom Logo', () => {
    beforeEach(() => {
      window.ENV.active_brand_config = {variables: {'ic-brand-header-image': 'some-url'}}
    })

    afterEach(() => {
      window.ENV.active_brand_config = {variables: {}}
    })

    it('should render custom logo when theme has custom image', () => {
      fakeENV.setup({
        ...baseEnvConfig,
        active_brand_config: {variables: {'ic-brand-header-image': 'some-url'}},
      })
      render(
        <MockedQueryClientProvider client={queryClient}>
          <SideNav />
        </MockedQueryClientProvider>,
      )
      const sideNavHeaderImage = screen.getByTestId('sidenav-brand-logomark')
      expect(sideNavHeaderImage).toBeInTheDocument()
    })
  })

  describe('Tests K5 User Features', () => {
    it('should render text and icons for a K5 User', () => {
      fakeENV.setup({...baseEnvConfig, K5_USER: true})
      render(
        <MockedQueryClientProvider client={queryClient}>
          <SideNav />
        </MockedQueryClientProvider>,
      )
      expect(screen.getByText('Subjects')).toBeInTheDocument()
      expect(screen.getAllByText('Home')).toHaveLength(2)
      expect(screen.getByTestId('K5HomeIcon')).toBeInTheDocument()
    })
  })

  describe('Test Help Icon variations', () => {
    it('should render HelpInfo icon', () => {
      fakeENV.setup({...baseEnvConfig, help_link_icon: InformationIconEnum.INFORMATION})
      render(
        <MockedQueryClientProvider client={queryClient}>
          <SideNav />
        </MockedQueryClientProvider>,
      )
      expect(screen.getByTestId('HelpInfo')).toBeInTheDocument()
    })
    it('should render HelpFolder icon', () => {
      fakeENV.setup({...baseEnvConfig, help_link_icon: InformationIconEnum.FOLDER})
      render(
        <MockedQueryClientProvider client={queryClient}>
          <SideNav />
        </MockedQueryClientProvider>,
      )
      expect(screen.getByTestId('HelpFolder')).toBeInTheDocument()
    })

    it('should render HelpCog icon', () => {
      fakeENV.setup({...baseEnvConfig, help_link_icon: InformationIconEnum.COG})
      render(
        <MockedQueryClientProvider client={queryClient}>
          <SideNav />
        </MockedQueryClientProvider>,
      )
      expect(screen.getByTestId('HelpCog')).toBeInTheDocument()
    })
    it('should render HelpLifePreserver icon', () => {
      fakeENV.setup({...baseEnvConfig, help_link_icon: InformationIconEnum.LIFE_SAVER})
      render(
        <MockedQueryClientProvider client={queryClient}>
          <SideNav />
        </MockedQueryClientProvider>,
      )
      expect(screen.getByTestId('HelpLifePreserver')).toBeInTheDocument()
    })
    it('should render default icon', () => {
      fakeENV.setup({...baseEnvConfig, help_link_icon: 'help'})
      render(
        <MockedQueryClientProvider client={queryClient}>
          <SideNav />
        </MockedQueryClientProvider>,
      )
      expect(screen.getByTestId('HelpQuestion')).toBeInTheDocument()
    })
  })

  describe('Release Notes Badge', () => {
    it('displays release notes badge when badge is enabled', () => {
      queryClient.setQueryData(['unread_count', 'release_notes'], 2)
      queryClient.setQueryData(['settings', 'release_notes_badge_disabled'], false)

      render(
        <MockedQueryClientProvider client={queryClient}>
          <SideNav />
        </MockedQueryClientProvider>,
      )

      const helpTray = screen.getByTestId('sidenav-container')
      expect(helpTray).toBeInTheDocument()
      expect(screen.getByText(/unread release notes/i)).toBeInTheDocument()
    })

    it('does not display release notes badge when badge is disabled', () => {
      queryClient.setQueryData(['unread_count', 'release_notes'], 2)
      queryClient.setQueryData(['settings', 'release_notes_badge_disabled'], true)

      render(
        <MockedQueryClientProvider client={queryClient}>
          <SideNav />
        </MockedQueryClientProvider>,
      )

      const helpTray = screen.getByTestId('sidenav-container')
      expect(helpTray).toBeInTheDocument()
      expect(screen.queryByText(/unread release notes/i)).not.toBeInTheDocument()
    })
  })
})
