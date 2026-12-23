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

import doFetchApi from '@canvas/do-fetch-api-effect'
import type {BlockTemplate} from '../types'
import {transformTemplate} from './transformations'

export const getTemplates = async (courseId: string, drafts: boolean) => {
  const {json} = await doFetchApi<BlockTemplate[]>({
    path: `/api/v1/courses/${courseId}/block_editor_templates?include[]=node_tree&include[]=thumbnail&sort=name${drafts ? '&drafts=1' : ''}`,
    method: 'GET',
  })
  return (json || []).map(transformTemplate)
}
