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

import React from 'react'
import {render} from '@testing-library/react'
import ContextModulesHeader from '../ContextModulesHeader'

const defaultProps = {
  title: 'Modules',
  publishMenu: {
    courseId: '1',
    runningProgressId: null,
    disabled: false,
    visible: true,
  },
  viewProgress: {
    label: 'View Progress',
    url: '/courses/1/modules/progress',
    visible: true,
  },
  expandCollapseAll: {
    onExpandCollapseAll: vi.fn(),
    anyModuleExpanded: true,
  },
  addModule: {
    label: 'Add Module',
    visible: true,
  },
} as const

describe('ContextModulesHeader', () => {
  let originalInnerWidth: number

  beforeEach(() => {
    originalInnerWidth = window.innerWidth
  })

  afterEach(() => {
    document.body.innerHTML = ''
    window.innerWidth = originalInnerWidth
  })

  describe('basic rendering', () => {
    it('renders the title', () => {
      // @ts-expect-error
      const {getByRole} = render(<ContextModulesHeader {...defaultProps} />)
      expect(getByRole('heading', {level: 1, name: defaultProps.title})).toBeInTheDocument()
    })

    it('"Publish All" is visible', () => {
      // @ts-expect-error
      const {getByText} = render(<ContextModulesHeader {...defaultProps} />)
      expect(getByText('Publish All')).toBeInTheDocument()
    })

    it('"Publish All" is disabled', () => {
      window.innerWidth = 500
      window.dispatchEvent(new Event('resize'))

      const props = {
        ...defaultProps,
        publishMenu: {...defaultProps.publishMenu, disabled: true},
      }
      // @ts-expect-error
      const {container} = render(<ContextModulesHeader {...props} />)
      expect(
        container.querySelector('.context-modules-header-publish-menu-responsive button'),
      ).toBeDisabled()
    })

    it('"Publish All" is not visible', () => {
      const props = {
        ...defaultProps,
        publishMenu: {...defaultProps.publishMenu, visible: false},
      }
      // @ts-expect-error
      const {getByText} = render(<ContextModulesHeader {...props} />)
      expect(() => getByText('Publish All')).toThrow(/Unable to find an element/)
    })

    it('"View Progress" is visible', () => {
      // @ts-expect-error
      const {getByText} = render(<ContextModulesHeader {...defaultProps} />)
      expect(getByText(defaultProps.viewProgress.label)).toBeInTheDocument()
    })

    it('"View Progress" is not visible', () => {
      const props = {
        ...defaultProps,
        viewProgress: {...defaultProps.viewProgress, visible: false},
      }
      // @ts-expect-error
      const {getByText} = render(<ContextModulesHeader {...props} />)
      expect(() => getByText(defaultProps.viewProgress.label)).toThrow(/Unable to find an element/)
    })

    it('Expand All is hidden when no modules present', () => {
      const props = {
        ...defaultProps,
        overrides: {
          hasModules: false,
        },
      }
      // @ts-expect-error
      const {queryByText} = render(<ContextModulesHeader {...props} />)
      expect(queryByText('Expand All')).not.toBeInTheDocument()
    })

    it('"Expand All" is visible', () => {
      const {getByText} = render(
        // @ts-expect-error
        <ContextModulesHeader
          {...defaultProps}
          expandCollapseAll={{
            ...defaultProps.expandCollapseAll,
            anyModuleExpanded: false,
            disabled: false,
          }}
        />,
      )
      expect(getByText('Expand All')).toBeInTheDocument()
    })

    it('"Collapse All" is visible', () => {
      // @ts-expect-error
      const {getByText} = render(<ContextModulesHeader {...defaultProps} />)
      expect(getByText('Collapse All')).toBeInTheDocument()
    })

    it('"Add Module" is visible', () => {
      // @ts-expect-error
      const {getByText} = render(<ContextModulesHeader {...defaultProps} />)
      expect(getByText(defaultProps.addModule.label)).toBeInTheDocument()
    })

    it('"Add Module" is not visible', () => {
      const props = {
        ...defaultProps,
        addModule: {...defaultProps.addModule, visible: false},
      }
      // @ts-expect-error
      const {getByText} = render(<ContextModulesHeader {...props} />)
      expect(() => getByText(defaultProps.addModule.label)).toThrow(/Unable to find an element/)
    })
  })
})
