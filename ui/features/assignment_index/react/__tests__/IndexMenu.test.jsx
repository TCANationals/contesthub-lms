import {fireEvent, render} from '@testing-library/react'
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
import React from 'react'
import IndexMenu from '../IndexMenu'
import Actions from '../actions/IndexMenuActions'

function createFakeStore(initialState) {
  const store = {
    dispatchedActions: [],
    subscribe() {
      return function () {}
    },
    getState() {
      return initialState
    },
    dispatch(action) {
      if (typeof action === 'function') {
        return action(store.dispatch)
      }
      store.dispatchedActions.push(action)
    },
  }
  return store
}

const generateProps = (overrides, initialState = {}) => {
  const state = {
    ...initialState,
  }
  return {
    store: createFakeStore(state),
    setTrigger: () => {},
    registerWeightToggle: () => {},
    hasAssignments: ENV.HAS_ASSIGNMENTS,
    ...overrides,
  }
}

const renderComponent = (overrides = {}, initialState = {}) => {
  return render(<IndexMenu {...generateProps(overrides, initialState)} />)
}

describe('AssignmentsIndexMenu', () => {
  let oldEnv

  beforeEach(() => {
    oldEnv = {...window.ENV}
  })

  afterEach(() => {
    window.ENV = oldEnv
    vi.restoreAllMocks()
  })

  it('renders a dropdown menu trigger and options list', () => {
    const {container} = renderComponent()

    const triggers = container.querySelectorAll('.al-trigger')
    expect(triggers).toHaveLength(1)

    const options = container.querySelectorAll('.al-options')
    expect(options).toHaveLength(1)
  })

  it('renders a bulk edit option if property is specified', () => {
    const requestBulkEditFn = vi.fn()
    const {getAllByText} = renderComponent({requestBulkEdit: requestBulkEditFn})
    const menuitem = getAllByText('Edit Assignment Dates')
    expect(menuitem).toHaveLength(1)
    // click menuitem:
    fireEvent.click(menuitem[0])
    expect(requestBulkEditFn).toHaveBeenCalled()
  })

  it('does not render a bulk edit option if property is not specified', () => {
    const {queryByText} = renderComponent()
    // expect no element with text "Edit Assignment Dates":
    expect(queryByText('Edit Assignment Dates')).toBeNull()
  })

  test('onWeightedToggle dispatches expected actions', () => {
    const props = generateProps()
    const store = props.store
    const component = new IndexMenu(props)
    const actionsCount = store.dispatchedActions.length

    component.onWeightedToggle(true)
    expect(store.dispatchedActions).toHaveLength(actionsCount + 1)
    expect(store.dispatchedActions[actionsCount].type).toBe(Actions.SET_WEIGHTED)
    expect(store.dispatchedActions[actionsCount].payload).toBe(true)

    component.onWeightedToggle(false)
    expect(store.dispatchedActions).toHaveLength(actionsCount + 2)
    expect(store.dispatchedActions[actionsCount + 1].type).toBe(Actions.SET_WEIGHTED)
    expect(store.dispatchedActions[actionsCount + 1].payload).toBe(false)
  })

})
