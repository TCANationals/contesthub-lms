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

import {FileContext, Permissions} from '@canvas/files_v2/react/modules/filesEnvFactory.types'

export const MULITPLE_CONTEXTS: FileContext[] = [
  {
    contextType: 'users',
    contextId: '1',
    root_folder_id: '2',
    asset_string: 'user_1',
    permissions: {},
    name: 'My Files',
  },
  {
    contextType: 'courses',
    contextId: '2',
    root_folder_id: '1',
    asset_string: 'course_2',
    permissions: {},
    name: 'Course 1',
  },
]

export const SINGLE_CONTEXT: FileContext[] = [
  {
    contextType: 'courses',
    contextId: '2',
    root_folder_id: '1',
    asset_string: 'course_2',
    permissions: {},
    name: 'Course 1',
  },
]

interface FileContextOptions {
  permissions?: Permissions
  isMultipleContexts?: boolean
  usageRightsRequired?: boolean
}

export const createFilesContexts = (options?: FileContextOptions): FileContext[] => {
  const sourceContexts = options?.isMultipleContexts ? MULITPLE_CONTEXTS : SINGLE_CONTEXT
  // Create a deep copy to avoid mutating the shared source arrays
  const contexts = sourceContexts.map(context => ({...context}))

  if (options?.permissions) {
    contexts.forEach(context => {
      context.permissions = options.permissions!
    })
  }

  if (options?.usageRightsRequired) {
    contexts.forEach(context => {
      context.usage_rights_required = options.usageRightsRequired
    })
  }

  return contexts
}
