/*
 * Copyright (C) 2013 - present Instructure, Inc.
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

import AssignmentGroup from '@canvas/assignments/backbone/models/AssignmentGroup'
import Assignment from '@canvas/assignments/backbone/models/Assignment'
import AssignmentGroupCollection from '@canvas/assignments/backbone/collections/AssignmentGroupCollection'
import Course from '@canvas/courses/backbone/models/Course'
import fakeENV from '@canvas/test-utils/fakeENV'
import {http, HttpResponse} from 'msw'
import {setupServer} from 'msw/node'

const ok = x => expect(x).toBeTruthy()
const equal = (x, y) => expect(x).toEqual(y)
const strictEqual = (x, y) => expect(x).toEqual(y)

const COURSE_SUBMISSIONS_URL = '/courses/1/submissions'

let assignments
let group
let collection

const server = setupServer()

describe('AssignmentGroupCollection', () => {
  beforeAll(() => {
    server.listen({
      onUnhandledRequest: 'error',
    })
  })

  afterAll(() => {
    server.close()
  })

  beforeEach(() => {
    fakeENV.setup()
    assignments = [1, 2, 3, 4].map(id => new Assignment({id}))
    group = new AssignmentGroup({assignments})
    collection = new AssignmentGroupCollection([group], {
      courseSubmissionsURL: COURSE_SUBMISSIONS_URL,
    })
  })

  afterEach(() => {
    fakeENV.teardown()
    server.resetHandlers()
  })

  test('::model is AssignmentGroup', () =>
    strictEqual(AssignmentGroupCollection.prototype.model, AssignmentGroup))

  test('optionProperties', () => {
    const course = new Course()
    const collection_ = new AssignmentGroupCollection([], {
      course,
      courseSubmissionsURL: COURSE_SUBMISSIONS_URL,
    })
    strictEqual(
      collection_.courseSubmissionsURL,
      COURSE_SUBMISSIONS_URL,
      'assigns courseSubmissionsURL to courseSubmissionsURL',
    )
    strictEqual(collection_.course, course, 'assigns course to course')
  })

  test('(#getGrades) loading grades from the server', async function () {
    ENV.PERMISSIONS.read_grades = true
    let triggeredChangeForAssignmentWithoutSubmission = false
    const submissions = [1, 2, 3].map(id => ({
      id,
      assignment_id: id,
      grade: id,
    }))

    server.use(
      http.get(`${COURSE_SUBMISSIONS_URL}`, ({request}) => {
        const url = new URL(request.url)
        if (url.searchParams.get('per_page') === '50') {
          return HttpResponse.json(submissions)
        }
      }),
    )

    const lastAssignment = assignments[3]
    lastAssignment.on(
      'change:submission',
      () => (triggeredChangeForAssignmentWithoutSubmission = true),
    )

    await collection.getGrades()

    for (const assignment of assignments) {
      if (assignment.get('id') === 4) continue
      equal(
        assignment.get('submission').get('grade'),
        assignment.get('id'),
        'sets submission grade for assignments with a matching submission',
      )
    }
    ok(
      triggeredChangeForAssignmentWithoutSubmission,
      'triggers change for assignments without a matching submission grade so the UI can update',
    )
  })
})
