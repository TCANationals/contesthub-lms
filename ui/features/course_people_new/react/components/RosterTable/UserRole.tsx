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

import React, {type FC} from 'react'
import {Text} from '@instructure/ui-text'
import {getRoleName} from '../../../util/utils'
import type {Enrollment} from '../../../types'

const UserRole: FC<{enrollments: Enrollment[]}> = ({enrollments}) =>
  enrollments.map(({_id, sisRole}) => (
    <Text as="div" key={`enrollment-${_id}`}>
      {getRoleName(sisRole)}
    </Text>
  ))

export default UserRole
