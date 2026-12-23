/*
 * Copyright (C) 2014 - present Instructure, Inc.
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

import $ from 'jquery'
import GroupCategory from '@canvas/groups/backbone/models/GroupCategory'
import GroupCategoryEditView from '@canvas/groups/backbone/views/GroupCategoryEditView'
import {isAccessible} from '@canvas/test-utils/assertions'

// @ts-expect-error - Legacy Backbone typing
let view = null
// @ts-expect-error - Legacy Backbone typing
let groupCategory = null
// @ts-expect-error - Legacy Backbone typing
let $fixtures

const container = document.createElement('div')
container.setAttribute('id', 'fixtures')
document.body.appendChild(container)

describe('GroupCategoryEditView', () => {
  beforeEach(() => {
    // @ts-expect-error TS7 migration
    groupCategory = new GroupCategory()
    // @ts-expect-error TS7 migration
    view = new GroupCategoryEditView({model: groupCategory})
    view.render()
    $fixtures = $('#fixtures')
    view.$el.appendTo($('#fixtures'))
  })

  afterEach(() => {
    // @ts-expect-error - Legacy Backbone typing
    view.remove()
    // @ts-expect-error - Legacy Backbone typing
    document.getElementById('fixtures').innerHTML = ''
  })

  test('it should be accessible', async () => {
    // @ts-expect-error - Legacy Backbone typing
    await isAccessible($fixtures, {a11yReport: true})
  })

  test('validateFormData does not error when group_limit is null', () => {
    const data = {
      name: 'Valid Group Name',
      group_limit: null,
    }
    // @ts-expect-error - Legacy Backbone typing
    const errors = view.validateFormData(data, {})

    expect(errors.group_limit).toBeUndefined()
  })
})
