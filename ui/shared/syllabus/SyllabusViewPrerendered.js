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

export default {
  assignments: [
    {
      id: '1',
      name: 'Contest submission',
      html_url: '/courses/1/assignments/1',
      submission_types: ['online_upload'],
      published: true,
      all_dates: [
        {base: true, title: 'Everyone Else', due_at: '2012-01-11T13:30:00-07:00'},
        {id: '4', title: 'Section B', due_at: '2012-01-23T13:30:00-07:00'},
      ],
    },
    {
      id: '2',
      name: 'Practice quiz',
      html_url: '/courses/1/assignments/2',
      submission_types: ['online_quiz'],
      due_at: null,
      published: true,
    },
  ],

  /* HTML */
  jumpToToday: '<a href="#" class="jump_to_today_link">Jump to Today</a>',
  syllabusContainer: `
    <div id="syllabusContainer">
      <div id="syllabus_links">
      </div>
      <table id="syllabus" class="ic-Table ic-Table--condensed">
        <thead>
          <tr>
            <th scope="col">Date</th>
            <th scope="col">Details</th>
            <th scope="col" class='due'>Due</th>
          </tr>
        </thead>
        <tbody id="syllabusTableBody">
        </tbody>
      </table>
    </div>
  `,
}