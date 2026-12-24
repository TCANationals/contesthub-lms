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

import React, {useCallback, useEffect, useLayoutEffect, useReducer, useState} from 'react'
import {SideNavBar} from '@instructure/ui-side-nav-bar'
import {CloseButton} from '@instructure/ui-buttons'
import {Spinner} from '@instructure/ui-spinner'
import {Tray} from '@instructure/ui-tray'
import {View} from '@instructure/ui-view'
import {Avatar} from '@instructure/ui-avatar'
import {Img} from '@instructure/ui-img'
import {
  IconAdminLine,
  IconCanvasLogoSolid,
  IconClockLine,
  IconCoursesLine,
  IconDashboardLine,
  IconHomeLine,
} from '@instructure/ui-icons'
import {ScreenReaderContent} from '@instructure/ui-a11y-content'
import {useScope as createI18nScope} from '@canvas/i18n'
import {useMutation, useQueryClient} from '@tanstack/react-query'
import {
  getActiveItem,
  getTrayLabel,
  getTrayPortal,
  sideNavReducer,
} from './utils'
import {setSetting} from '@canvas/settings-query/react/settingsQuery'

const I18n = createI18nScope('sidenav')

const CoursesTray = React.lazy(() => import('./trays/CoursesTray'))
const GroupsTray = React.lazy(() => import('./trays/GroupsTray'))
const AccountsTray = React.lazy(() => import('./trays/AccountsTray'))
const ProfileTray = React.lazy(() => import('./trays/ProfileTray'))
const HistoryTray = React.lazy(() => import('./trays/HistoryTray'))

const defaultActiveItem = getActiveItem()

const initialState = {
  isTrayOpen: false,
  activeTray: null,
  selectedNavItem: defaultActiveItem,
  previousSelectedNavItem: defaultActiveItem,
}

const SideNav: React.FC = () => {
  const [collapseSideNav, setCollapseSideNav] = useState(window.ENV.SETTINGS.collapse_global_nav)
  const [state, dispatch] = useReducer(sideNavReducer, initialState)
  const {isTrayOpen, activeTray, selectedNavItem, previousSelectedNavItem} = state

  const {mutate: setCollapseGlobalNav} = useMutation({
    mutationFn: setSetting,
    onSuccess: () =>
      queryClient.invalidateQueries({
        queryKey: ['settings', 'collapse_global_nav'],
      }),
  })

  const updateCollapseGlobalNav = (newState: boolean) => {
    setCollapseSideNav(newState)
    setCollapseGlobalNav({
      setting: 'collapse_global_nav',
      newState,
    })
  }

  const handleActiveTray = useCallback((tray: string | null, showActiveTray = false) => {
    if (showActiveTray) {
      dispatch({type: 'SET_ACTIVE_TRAY', payload: tray})
    }

    dispatch({type: 'SET_SELECTED_NAV_ITEM', payload: tray})
  }, [])

  useEffect(() => {
    if (!isTrayOpen) {
      const timer = setTimeout(() => {
        dispatch({type: 'RESET_ACTIVE_TRAY'})
        dispatch({type: 'SET_SELECTED_NAV_ITEM', payload: previousSelectedNavItem})
      }, 100)
      return () => clearTimeout(timer)
    }
  }, [isTrayOpen, previousSelectedNavItem])

  const [trayShouldContainFocus, setTrayShouldContainFocus] = useState(false)
  const [overrideDismiss] = useState(false)

  let logoUrl = null
  const queryClient = useQueryClient()
  const isK5User = window.ENV.K5_USER
  const brandConfig =
    (window.ENV.active_brand_config as {
      variables: {'ic-brand-header-image': string}
    }) ?? null
  if (brandConfig) {
    const variables = brandConfig.variables
    logoUrl = variables['ic-brand-header-image']
  }

  useLayoutEffect(() => {
    const collapseDiv = document.querySelectorAll('[aria-label="Main navigation"]')[0]
      .childNodes[1] as HTMLElement
    const collapseButton = collapseDiv.childNodes[0] as HTMLElement
    collapseButton.id = 'sidenav-toggle'

    if (collapseSideNav) document.body.classList.remove('primary-nav-expanded')
    else document.body.classList.add('primary-nav-expanded')
  }, [collapseSideNav, selectedNavItem])

  return (
    <>
      <a href="#content" id="skip_navigation_link">
        {I18n.t('Skip To Content')}
      </a>
      <div
        role="region"
        className="ic-app-header__main-navigation"
        aria-label={I18n.t('Global Navigation')}
      >
        <SideNavBar
          id="instui-sidenav"
          label="Main navigation"
          toggleLabel={{
            expandedLabel: 'Minimize Navigation',
            minimizedLabel: 'Expand Navigation',
          }}
          defaultMinimized={collapseSideNav}
          onMinimized={e =>
            e.nativeEvent.type === 'click' && updateCollapseGlobalNav(!collapseSideNav)
          }
          themeOverride={{
            minimizedWidth: '100%',
            toggleTransition: '200ms',
          }}
          data-testid="sidenav-container"
        >
          <SideNavBar.Item
            id="logomark"
            icon={
              !logoUrl ? (
                <IconCanvasLogoSolid
                  data-testid="sidenav-canvas-logo"
                  size={collapseSideNav ? 'small' : 'medium'}
                  // unsure why this is necessary?
                  style={{display: 'none'}}
                />
              ) : (
                <Img
                  display="inline-block"
                  alt="sidenav-brand-logomark"
                  src={logoUrl}
                  data-testid="sidenav-brand-logomark"
                />
              )
            }
            label={<ScreenReaderContent>{I18n.t('Home')}</ScreenReaderContent>}
            href="/"
            minimized={collapseSideNav}
            data-testid="sidenav-header-logo"
          />
          <SideNavBar.Item
            id="profile-tray"
            icon={
              <Avatar
                id="user-avatar"
                name={window.ENV.current_user.display_name}
                size={collapseSideNav ? 'x-small' : 'small'}
                src={window.ENV.current_user.avatar_image_url}
                data-testid="sidenav-user-avatar"
                showBorder="always"
                frameBorder={4}
                themeOverride={{
                  background: 'transparent',
                  borderColor: '#ffffff',
                  borderWidthSmall: '2px',
                  borderWidthMedium: '2px',
                }}
              />
            }
            label={I18n.t('Account')}
            href="/profile/settings"
            onClick={event => {
              event.preventDefault()
              handleActiveTray('profile', true)
            }}
            selected={selectedNavItem === 'profile'}
            data-selected={selectedNavItem === 'profile'}
            themeOverride={{
              fontWeight: 400,
            }}
            minimized={collapseSideNav}
          />
          <SideNavBar.Item
            id="accounts-tray"
            icon={<IconAdminLine />}
            label={I18n.t('Admin')}
            href="/accounts"
            onClick={event => {
              event.preventDefault()
              handleActiveTray('accounts', true)
            }}
            selected={selectedNavItem === 'accounts'}
            data-selected={selectedNavItem === 'accounts'}
            themeOverride={{
              fontWeight: 400,
            }}
            minimized={collapseSideNav}
          />
          <SideNavBar.Item
            id="dashboard-tray"
            icon={isK5User ? <IconHomeLine data-testid="K5HomeIcon" /> : <IconDashboardLine />}
            label={isK5User ? I18n.t('Home') : I18n.t('Dashboard')}
            href="/"
            onClick={() => handleActiveTray('dashboard')}
            selected={selectedNavItem === 'dashboard' || selectedNavItem === ''}
            data-selected={selectedNavItem === 'dashboard' || selectedNavItem === ''}
            themeOverride={{
              fontWeight: 400,
            }}
            minimized={collapseSideNav}
          />
          <SideNavBar.Item
            id="courses-tray"
            icon={<IconCoursesLine />}
            label={isK5User ? I18n.t('Subjects') : I18n.t('Courses')}
            href="/courses"
            onClick={event => {
              event.preventDefault()
              handleActiveTray('courses', true)
            }}
            selected={selectedNavItem === 'courses'}
            data-selected={selectedNavItem === 'courses'}
            themeOverride={{
              fontWeight: 400,
            }}
            minimized={collapseSideNav}
          />
          <SideNavBar.Item
            id="history-tray"
            icon={<IconClockLine />}
            label={I18n.t('History')}
            href={window.ENV.page_view_update_url}
            onClick={event => {
              event.preventDefault()
              handleActiveTray('history', true)
            }}
            selected={selectedNavItem === 'history'}
            data-selected={selectedNavItem === 'history'}
            themeOverride={{
              fontWeight: 400,
            }}
            minimized={collapseSideNav}
          />
        </SideNavBar>
        <Tray
          key={activeTray}
          label={getTrayLabel(activeTray)}
          size="small"
          open={isTrayOpen}
          // We need to override closing trays
          // so the tour can properly go through them
          // without them unexpectedly closing.
          onDismiss={
            overrideDismiss
              ? () => {}
              : () => {
                  dispatch({type: 'SET_IS_TRAY_OPEN', payload: false})
                  setTrayShouldContainFocus(false)
                }
          }
          shouldCloseOnDocumentClick={true}
          shouldContainFocus={trayShouldContainFocus}
          mountNode={getTrayPortal()}
          themeOverride={{smallWidth: '28em'}}
        >
          <div className={`navigation-tray-container ${activeTray}-tray`}>
            <CloseButton
              placement="end"
              onClick={() => {
                dispatch({type: 'SET_IS_TRAY_OPEN', payload: false})
                setTrayShouldContainFocus(false)
              }}
              screenReaderLabel={I18n.t('Close')}
            />
            <div className="tray-with-space-for-global-nav">
              <React.Suspense
                fallback={
                  <View display="block" textAlign="center">
                    <Spinner
                      size="large"
                      delay={200}
                      margin="large auto"
                      renderTitle={() => I18n.t('Loading')}
                    />
                  </View>
                }
              >
                {activeTray === 'accounts' && <AccountsTray />}
                {activeTray === 'courses' && <CoursesTray />}
                {activeTray === 'groups' && <GroupsTray />}
                {activeTray === 'profile' && <ProfileTray />}
                {activeTray === 'history' && <HistoryTray />}
              </React.Suspense>
            </div>
          </div>
        </Tray>
      </div>
    </>
  )
}

export default SideNav
