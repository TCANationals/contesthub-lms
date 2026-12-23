/*
 * Copyright (C) 2020 - present Instructure, Inc.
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

import React, {type ComponentType} from 'react'
import {Responsive} from '@instructure/ui-responsive'

// from _breakpoints.scss
export const BREAKPOINTS = {
  miniTablet: {minWidth: '500px'},
  tablet: {minWidth: '768px'},
  desktop: {minWidth: '992px'},
  desktopNavOpen: {minWidth: '1140px'},
  desktopOnly: {minWidth: '768px'},
  mobileOnly: {maxWidth: '767px'},
  ICEDesktop: {minWidth: '1025px'},
}

const convertMatchesToProp = (matches: string[] | undefined) => {
  const breakpoints: Breakpoints = {}
  matches?.forEach(match => (breakpoints[match as keyof Breakpoints] = true))
  return breakpoints
}

export function WithBreakpoints<T extends object>(WrappedComponent: ComponentType<T>) {
  type Props = Omit<T, 'breakpoints'> & {breakpoints?: Breakpoints}
  const EnhancedComponent: ComponentType<Props> = props => {
    if (typeof window.matchMedia === 'function') {
      return (
        <Responsive
          match="media"
          query={BREAKPOINTS}
          render={(_addedProps, matches) => (
            <WrappedComponent breakpoints={convertMatchesToProp(matches)} {...(props as T)} />
          )}
        />
      )
    } else {
      return <WrappedComponent breakpoints={{}} {...(props as T)} />
    }
  }

  return EnhancedComponent
}

export type Breakpoints = Partial<Record<keyof typeof BREAKPOINTS, boolean>>
