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

import {useScope as createI18nScope} from '@canvas/i18n'

const I18n = createI18nScope('Navigation')

export type ActiveTray =
  | 'accounts'
  | 'courses'
  | 'dashboard'
  | 'groups'
  | 'help'
  | 'history'
  | 'profile'

const ACTIVE_ROUTE_REGEX =
  /^\/(courses|groups|accounts|grades|conversations|profile)|^#history/
export function getActiveItem(): ActiveTray | '' {
  const path = window.location.pathname
  const matchData = path.match(ACTIVE_ROUTE_REGEX)
  return (matchData && (matchData[1] as ActiveTray)) ?? ''
}

export function getTrayLabel(type: string | null) {
  switch (type) {
    case 'courses':
      return I18n.t('Courses tray')
    case 'groups':
      return I18n.t('Groups tray')
    case 'accounts':
      return I18n.t('Admin tray')
    case 'profile':
      return I18n.t('Profile tray')
    case 'help':
      return I18n.t('%{title} tray', {title: window.ENV.help_link_name})
    case 'history':
      return I18n.t('Recent History tray')
    default:
      return I18n.t('Global navigation tray')
  }
}

// give the trays that slide out from the the nav bar
// a place to mount. It has to be outside the <div id=application>
// to aria-hide everything but the tray when open.
let portal: HTMLDivElement | undefined
export function getTrayPortal() {
  if (!portal) {
    portal = document.createElement('div')
    portal.id = 'nav-tray-portal'
    // the <header> has z-index: 100. This has to be behind it,
    portal.setAttribute('style', 'position: relative; z-index: 99;')
    document.body.appendChild(portal)
  }
  return portal
}

export function sideNavReducer(state: any, action: {type: any; payload?: any}) {
  switch (action.type) {
    case 'SET_ACTIVE_TRAY':
      return {
        ...state,
        activeTray: action.payload,
        isTrayOpen: !!action.payload,
        previousSelectedNavItem: action.payload
          ? state.selectedNavItem
          : state.previousSelectedNavItem,
      }
    case 'SET_SELECTED_NAV_ITEM':
      return {
        ...state,
        selectedNavItem: action.payload,
      }
    case 'SET_IS_TRAY_OPEN':
      return {
        ...state,
        isTrayOpen: action.payload,
      }
    case 'RESET_ACTIVE_TRAY':
      return {
        ...state,
        activeTray: null,
        selectedNavItem: state.previousSelectedNavItem,
      }
    default:
      return state
  }
}
