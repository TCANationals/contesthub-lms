/*
 * Copyright (C) 2021 - present Instructure, Inc.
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
import {http, HttpResponse} from 'msw'
import {
  MOCK_CARDS,
} from '@canvas/k5/react/__tests__/fixtures'

export const dashboardCardsHandler =
  http.get('/api/v1/dashboard/dashboard_cards', () => HttpResponse.json(MOCK_CARDS))
// Common test data for K5 Dashboard tests

export const k5DashboardGradeCourses = [
  {
    id: '1',
    name: 'Economics 101',
    has_grading_periods: false,
    enrollments: [
      {
        computed_current_score: 82,
        computed_current_grade: 'B-',
        type: 'student',
      },
    ],
    homeroom_course: false,
  },
  {
    id: '2',
    name: 'Homeroom Class',
    has_grading_periods: false,
    enrollments: [
      {
        computed_current_score: null,
        computed_current_grade: null,
        type: 'student',
      },
    ],
    homeroom_course: true,
  },
]

export const k5DashboardSyllabus = {
  id: '2',
  syllabus_body: "<p>Here's the grading scheme for this class.</p>",
}

export const k5DashboardStaff = [
  {
    id: '1',
    short_name: 'Mrs. Thompson',
    bio: 'Office Hours: 1-3pm W',
    avatar_url: '/images/avatar1.png',
    enrollments: [
      {
        role: 'TeacherEnrollment',
      },
    ],
  },
  {
    id: '2',
    short_name: 'Tommy the TA',
    bio: 'Office Hours: 1-3pm F',
    avatar_url: '/images/avatar2.png',
    enrollments: [
      {
        role: 'TaEnrollment',
      },
    ],
  },
]

/**
 * Creates a request tracker for MSW handlers.
 * Use this to track API calls similar to fetchMock.calls()
 */
export function createRequestTracker() {
  const requests = []
  return {
    track: request => {
      requests.push({
        url: request.url,
        method: request.method,
        body: request.body,
      })
    },
    calls: pattern => {
      if (!pattern) return requests
      const regex = pattern instanceof RegExp ? pattern : new RegExp(pattern)
      return requests.filter(r => regex.test(r.url))
    },
    lastUrl: pattern => {
      const calls = pattern ? this.calls(pattern) : requests
      return calls.length > 0 ? calls[calls.length - 1].url : null
    },
    called: pattern => this.calls(pattern).length > 0,
    reset: () => {
      requests.length = 0
    },
  }
}

/**
 * Creates MSW handlers for K5 Dashboard API endpoints.
 * @param {Object} overrides - Optional overrides for default mock data
 * @returns {Array} Array of MSW request handlers
 */
export function createK5DashboardMocks(overrides = {}) {
  const {
    gradeCourses = k5DashboardGradeCourses,
    syllabus = k5DashboardSyllabus,
    staff = k5DashboardStaff,
  } = overrides

  return [
    http.get(/\/api\/v1\/users\/self\/courses.*/, () => HttpResponse.json(gradeCourses)),
    http.get('api/v1/courses/2', ({request}) => {
      const url = new URL(request.url, 'http://localhost')
      if (url.searchParams.get('include[]') === 'syllabus_body') {
        return HttpResponse.json(syllabus)
      }
      return HttpResponse.json({id: '2'})
    }),
    http.get(/\/api\/v1\/courses\/2\/users.*/, () => HttpResponse.json(staff)),
    http.put('/api/v1/users/self/settings', () => HttpResponse.json({})),
    http.put(/\/api\/v1\/users\/\d+\/colors.*/, () => HttpResponse.json([])),
  ]
}

const currentUser = {
  id: '1',
  display_name: 'Geoffrey Jellineck',
  name: 'Geoffrey Jellineck',
  avatar_image_url: 'http://avatar',
}

export const defaultEnv = {
  current_user: currentUser,
  current_user_id: '1',
  K5_USER: true,
  PREFERENCES: {
    hide_dashcard_color_overlays: false,
  },
  MOMENT_LOCALE: 'en',
  TIMEZONE: 'America/Denver',
  USE_CLASSIC_FONT: false,
}

export const defaultK5DashboardProps = {
  canDisableElementaryDashboard: false,
  currentUser,
  currentUserRoles: ['admin'],
  createPermission: null,
  restrictCourseCreation: false,
  hideGradesTabForStudents: false,
}