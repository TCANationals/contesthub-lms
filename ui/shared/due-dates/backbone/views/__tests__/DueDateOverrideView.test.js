/*
 * Copyright (C) 2026 - present Instructure, Inc.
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

import DueDateOverrideView from '../DueDateOverride'

describe('DueDateOverrideView', () => {
  let view
  let mockModel
  let mockOverrides

  beforeEach(() => {
    mockOverrides = {
      reset: jest.fn(),
      containsDefaultDueDate: jest.fn().mockReturnValue(false),
    }

    mockModel = {
      assignment: {
        isOnlyVisibleToOverrides: jest.fn(),
        importantDates: jest.fn(),
      },
      overrides: mockOverrides,
    }

    view = new DueDateOverrideView({
      model: mockModel,
    })
  })

  afterEach(() => {
    jest.clearAllMocks()
  })

  describe('setNewOverridesCollection', () => {
    const newOverrides = [{id: '1', due_at: '2025-01-15'}]
    const importantDates = true

    it('calls resetOverrides with newOverrides directly', () => {
      view.setNewOverridesCollection(newOverrides, importantDates)

      expect(mockOverrides.reset).toHaveBeenCalledWith(newOverrides)
      expect(mockModel.assignment.importantDates).toHaveBeenCalledWith(importantDates)
    })
  })
})
