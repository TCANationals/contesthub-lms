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

import Actions from '../../actions/IndexMenuActions'
import Reducer from '../indexMenuReducer'

describe('AssignmentsIndexMenuReducer', () => {
  test('SET_WEIGHTED actions result in expected state', () => {
    const initialState1 = {weighted: false}
    const action1 = {
      type: Actions.SET_WEIGHTED,
      payload: true,
    }
    const expectedState1 = {weighted: true}
    const newState1 = Reducer(initialState1, action1)
    expect(newState1).toEqual(expectedState1)

    const initialState2 = {weighted: true}
    const action2 = {
      type: Actions.SET_WEIGHTED,
      payload: false,
    }
    const expectedState2 = {weighted: false}
    const newState2 = Reducer(initialState2, action2)
    expect(newState2).toEqual(expectedState2)
  })
})
