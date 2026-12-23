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
import {render, screen} from '@testing-library/react'
import {QueryClient, QueryClientProvider} from '@tanstack/react-query'
import {setupServer} from 'msw/node'
import {graphql, HttpResponse} from 'msw'
import ModulesStudentContainer from '../ModulesStudentContainer'
import {ContextModuleProvider} from '../hooks/useModuleContext'

interface ENVConfig {
  current_user?: {id: string; name: string}
  current_user_roles?: string[]
}

// MSW server for mocking GraphQL requests
const server = setupServer(
  // Mock GetModulesStudentQuery to return empty modules
  graphql.query('GetModulesStudentQuery', () => {
    return HttpResponse.json({
      data: {
        course: {
          modules: {
            nodes: [],
            pageInfo: {
              hasNextPage: false,
              endCursor: null,
            },
          },
        },
      },
    })
  }),
  // Mock GetCourseStudentQuery to return minimal course data
  graphql.query('GetCourseStudentQuery', () => {
    return HttpResponse.json({
      data: {
        course: {
          id: '1',
          name: 'Test Course',
        },
      },
    })
  }),
)

// Context module default props
const contextModuleDefaultProps = {
  courseId: '1',
  permissions: {
    readAsAdmin: false,
    canAdd: false,
    canEdit: false,
    canDelete: false,
    canView: false,
    canViewUnpublished: false,
    canDirectShare: false,
  },
  teacherViewEnabled: false,
  studentViewEnabled: false,
  restrictQuantitativeData: false,
}

describe('ModulesStudentContainer', () => {
  const originalEnv = (window as any).ENV
  let queryClient: QueryClient

  // Build default ENV configuration with overrides pattern
  const buildDefaultENV = (overrides: ENVConfig = {}): ENVConfig => ({
    current_user: {id: '1', name: 'Test User'},
    current_user_roles: ['student'],
    ...overrides,
  })

  // Setup function for consistent rendering with providers
  const setup = async (envOverrides: ENVConfig = {}) => {
    ;(window as any).ENV = buildDefaultENV(envOverrides)
    queryClient = new QueryClient({
      defaultOptions: {
        queries: {
          retry: false,
        },
      },
    })

    const result = render(
      <QueryClientProvider client={queryClient}>
        <ContextModuleProvider {...contextModuleDefaultProps}>
          <ModulesStudentContainer />
        </ContextModuleProvider>
      </QueryClientProvider>,
    )

    // Wait for initial loading to complete
    await screen.findByText('No modules found')
    return result
  }

  beforeAll(() => {
    server.listen({onUnhandledRequest: 'error'})
  })

  beforeEach(() => {
    server.resetHandlers()
  })

  afterEach(() => {
    queryClient?.clear()
    ;(window as any).ENV = originalEnv
  })

  afterAll(() => {
    server.close()
  })

  describe('Component Structure', () => {
    it('always renders the main container and differentiated modules mount point', async () => {
      await setup()

      expect(screen.getByTestId('modules-rewrite-student-container')).toBeInTheDocument()
      expect(screen.getByText('No modules found')).toBeInTheDocument()
      expect(document.getElementById('differentiated-modules-mount-point')).toBeInTheDocument()
    })
  })

  describe('Edge Cases', () => {
    it('handles malformed ENV data gracefully', async () => {
      ;(window as any).ENV = {}
      queryClient = new QueryClient({
        defaultOptions: {
          queries: {
            retry: false,
          },
        },
      })

      render(
        <QueryClientProvider client={queryClient}>
          <ContextModuleProvider {...contextModuleDefaultProps}>
            <ModulesStudentContainer />
          </ContextModuleProvider>
        </QueryClientProvider>,
      )

      await screen.findByText('No modules found')

      expect(screen.getByTestId('modules-rewrite-student-container')).toBeInTheDocument()
      expect(screen.queryByText('Select a student to view')).not.toBeInTheDocument()
      expect(screen.getByText('No modules found')).toBeInTheDocument()
    })

    it('maintains semantic structure', async () => {
      await setup()

      const container = screen.getByTestId('modules-rewrite-student-container')
      expect(container).toBeInTheDocument()
      expect(container.tagName).toBe('DIV')
    })
  })
})
