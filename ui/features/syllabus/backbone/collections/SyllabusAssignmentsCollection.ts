//
// Copyright (C) 2013 - present Instructure, Inc.
//
// This file is part of Canvas.
//
// Canvas is free software: you can redistribute it and/or modify it under
// the terms of the GNU Affero General Public License as published by the Free
// Software Foundation, version 3 of the License.
//
// Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
// WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
// A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
// details.
//
// You should have received a copy of the GNU Affero General Public License along
// with this program. If not, see <http://www.gnu.org/licenses/>.
//

import PaginatedCollection from '@canvas/pagination/backbone/collections/PaginatedCollection'
import type {SyllabusEventApi, SyllabusFetchOptions} from '../types'

interface AssignmentDate {
  id?: string | number
  due_at: string | null
  title?: string
}

interface Assignment {
  id: string | number
  name: string
  html_url: string
  submission_types: string[]
  due_at: string | null
  all_dates?: AssignmentDate[]
  published: boolean
}

// PaginatedCollection is a legacy Backbone constructor without a TS construct signature.
const AssignmentPages = PaginatedCollection as unknown as new () => {
  fetch(options: SyllabusFetchOptions): JQuery.jqXHR
  canFetch(page: string): boolean
}

export default class SyllabusAssignmentsCollection extends AssignmentPages {
  declare url: string

  constructor(courseId: string) {
    super()
    this.url = `/api/v1/courses/${courseId}/assignments`
  }

  fetch(options: SyllabusFetchOptions = {}) {
    return super.fetch({
      ...options,
      remove: false,
      data: {...options.data, include: ['all_dates']},
    })
  }

  parse(assignments: Assignment[]): SyllabusEventApi[] {
    return assignments.flatMap(assignment => {
      const dates: AssignmentDate[] = assignment.all_dates?.length
        ? assignment.all_dates
        : [{due_at: assignment.due_at}]
      const related_id = `assignment_${assignment.id}`
      return dates.map(date => ({
        id: date.id == null ? related_id : `${related_id}_override_${date.id}`,
        related_id,
        type: 'assignment',
        title: assignment.name,
        html_url: assignment.html_url,
        start_at: date.due_at ?? undefined,
        submission_types: assignment.submission_types.join(','),
        workflow_state: assignment.published ? 'published' : 'unpublished',
        assignment_overrides: date.title ? [{id: date.id ?? related_id, title: date.title}] : [],
      }))
    })
  }
}
