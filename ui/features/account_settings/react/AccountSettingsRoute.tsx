/*
 * Copyright (C) 2025 - present Instructure, Inc.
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
import {Portal} from '@instructure/ui-portal'
import FeatureFlags from '@canvas/feature-flags'
import QuizIPFilters, {type IPFilterSpec} from './components/QuizIPFilters'

type PortalMount = {
  mountPoint: HTMLElement
  component: JSX.Element
}

// This is set up so it can be used to render multiple portals across the
// entire settings page settings page React code! Just repeat the pattern
// for each tab or bundle you want to render.

// Quiz IP Filters section on Settings tab
function quizIPFilters(portals: PortalMount[]): void {
  const id = 'account_settings_quiz_ip_filters'
  const mountPoint = document.getElementById(id)
  if (!mountPoint) return
  let filters: IPFilterSpec[] = []
  try {
    filters = JSON.parse(mountPoint.dataset.filters ?? '[]').map((e: [string, string]) => ({
      name: e[0],
      filter: e[1],
    }))
  } catch (e) {
    console.error('Error parsing quiz IP filters:', e)
  }
  portals.push({
    mountPoint,
    component: <QuizIPFilters parentNodeId={id} filters={filters} />,
  })
}

// Feature Flags tab
function featureFlagsTab(portals: PortalMount[]): void {
  const mountPoint = document.getElementById('tab-features-mount')
  if (!mountPoint) return
  portals.push({
    mountPoint,
    component: <FeatureFlags disableDefaults={undefined} hiddenFlags={undefined} />,
  })
}

export function Component(): JSX.Element | null {
  const portals: Array<PortalMount> = []

  quizIPFilters(portals)
  featureFlagsTab(portals)

  return (
    <>
      {portals.map(({mountPoint, component}) => (
        <Portal key={mountPoint.id} open={true} mountNode={mountPoint}>
          {component}
        </Portal>
      ))}
    </>
  )
}
