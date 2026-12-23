/*
 * Copyright (C) 2016 - present Instructure, Inc.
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

import {tabIdFromElement} from '../course_settings_helper'

describe('course_settings_helper', () => {
  test('standard navigation items', () => {
    const tab = document.createElement('li')
    tab.id = 'nav_edit_tab_id_4'
    const tabId = tabIdFromElement(tab)
    expect(tabId).toBe(4)
  })
})
