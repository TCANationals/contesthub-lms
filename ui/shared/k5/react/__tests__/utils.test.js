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
import {setupServer} from 'msw/node'

import {
  fetchCourseInstructors,
  transformGrades,
  fetchGradesForGradingPeriod,
  readableRoleName,
  getAssignmentGroupTotals,
  getAssignmentGrades,
  getTotalGradeStringFromEnrollments,
  fetchImportantInfos,
} from '../utils'

const server = setupServer()

const USERS_URL = '/api/v1/courses/test/users'

const DEFAULT_GRADING_SCHEME = [
  ['A', 0.94],
  ['A-', 0.9],
  ['B+', 0.87],
  ['B', 0.84],
  ['B-', 0.8],
  ['C+', 0.77],
  ['C', 0.74],
  ['C-', 0.7],
  ['D+', 0.67],
  ['D', 0.64],
  ['D-', 0.61],
  ['F', 0.0],
]

beforeAll(() => server.listen())
afterAll(() => server.close())
afterEach(() => {
  server.resetHandlers()
})

describe('fetchCourseInstructors', () => {
  it('returns multiple instructors if applicable', async () => {
    server.use(
      http.get(USERS_URL, () => {
        return HttpResponse.json([{id: 14}, {id: 15}])
      }),
    )
    const instructors = await fetchCourseInstructors('test')
    expect(instructors).toHaveLength(2)
    expect(instructors[0].id).toBe(14)
    expect(instructors[1].id).toBe(15)
  })
})

describe('readableRoleName', () => {
  it('returns correct role names for standard enrollment types', () => {
    expect(readableRoleName('TeacherEnrollment')).toBe('Teacher')
    expect(readableRoleName('TaEnrollment')).toBe('Teaching Assistant')
    expect(readableRoleName('DesignerEnrollment')).toBe('Designer')
    expect(readableRoleName('StudentEnrollment')).toBe('Student')
    expect(readableRoleName('StudentViewEnrollment')).toBe('Student')
  })

  it('returns correct role name for custom role', () => {
    const customName = 'Super Cool Teacher'
    expect(readableRoleName(customName)).toBe(customName)
  })
})

describe('transformGrades', () => {
  const defaultCourse = {
    id: '1',
    name: 'Intro to Everything',
    image_download_url: 'https://course.img',
    course_color: '#ace',
    has_grading_periods: true,
    homeroom_course: false,
    hide_final_grades: false,
    enrollments: [
      {
        current_grading_period_id: '1',
        current_grading_period_title: 'The first one',
        totals_for_all_grading_periods_option: false,
        current_period_computed_current_score: 80,
        current_period_computed_current_grade: 'B-',
        computed_current_score: 89,
        computed_current_grade: 'B+',
        type: 'student',
      },
    ],
    grading_periods: [
      {
        id: '1',
        title: 'The first one',
      },
      {
        id: '2',
        title: 'The second one',
      },
    ],
  }

  it('translates courses to just course and grade-relevant properties', async () => {
    const courseGrades = transformGrades([defaultCourse])
    expect(courseGrades).toEqual([
      {
        courseId: '1',
        courseName: 'Intro to Everything',
        courseImage: 'https://course.img',
        courseColor: '#ace',
        currentGradingPeriodId: '1',
        currentGradingPeriodTitle: 'The first one',
        enrollmentType: 'student',
        finalGradesHidden: false,
        gradingPeriods: [
          {
            id: '1',
            title: 'The first one',
          },
          {
            id: '2',
            title: 'The second one',
          },
        ],
        hasGradingPeriods: true,
        score: 80,
        grade: 'B-',
        isHomeroom: false,
        showTotalsForAllGradingPeriods: false,
        totalGradeForAllGradingPeriods: null,
        totalScoreForAllGradingPeriods: null,
        enrollments: [
          {
            current_grading_period_id: '1',
            current_grading_period_title: 'The first one',
            totals_for_all_grading_periods_option: false,
            current_period_computed_current_score: 80,
            current_period_computed_current_grade: 'B-',
            computed_current_score: 89,
            computed_current_grade: 'B+',
            type: 'student',
          },
        ],
      },
    ])
  })

  it("doesn't use current period score if the course has only one grading period", async () => {
    const courseGrades = transformGrades([{...defaultCourse, has_grading_periods: false}])
    expect(courseGrades).toEqual([
      {
        courseId: '1',
        courseName: 'Intro to Everything',
        courseImage: 'https://course.img',
        courseColor: '#ace',
        currentGradingPeriodId: '1',
        currentGradingPeriodTitle: 'The first one',
        enrollmentType: 'student',
        finalGradesHidden: false,
        gradingPeriods: [],
        hasGradingPeriods: false,
        score: 89,
        grade: 'B+',
        isHomeroom: false,
        showTotalsForAllGradingPeriods: false,
        totalGradeForAllGradingPeriods: null,
        totalScoreForAllGradingPeriods: null,
        enrollments: [
          {
            current_grading_period_id: '1',
            current_grading_period_title: 'The first one',
            totals_for_all_grading_periods_option: false,
            current_period_computed_current_score: 80,
            current_period_computed_current_grade: 'B-',
            computed_current_score: 89,
            computed_current_grade: 'B+',
            type: 'student',
          },
        ],
      },
    ])
  })

  it('populates totalGradeForAllGradingPeriods and totalScoreForAllGradingPeriods if totals option is true', async () => {
    const courseWithTotals = [
      {
        ...defaultCourse,
        enrollments: [
          {
            current_grading_period_id: '1',
            current_grading_period_title: 'The first one',
            totals_for_all_grading_periods_option: true,
            current_period_computed_current_score: 80,
            current_period_computed_current_grade: 'B-',
            computed_current_score: 89,
            computed_current_grade: 'B+',
            type: 'student',
          },
        ],
      },
    ]

    const courseGrades = transformGrades(courseWithTotals)
    expect(courseGrades).toEqual([
      {
        courseId: '1',
        courseName: 'Intro to Everything',
        courseImage: 'https://course.img',
        courseColor: '#ace',
        currentGradingPeriodId: '1',
        currentGradingPeriodTitle: 'The first one',
        enrollmentType: 'student',
        finalGradesHidden: false,
        gradingPeriods: [
          {
            id: '1',
            title: 'The first one',
          },
          {
            id: '2',
            title: 'The second one',
          },
        ],
        hasGradingPeriods: true,
        score: 80,
        grade: 'B-',
        isHomeroom: false,
        showTotalsForAllGradingPeriods: true,
        totalGradeForAllGradingPeriods: 'B+',
        totalScoreForAllGradingPeriods: 89,
        enrollments: [
          {
            current_grading_period_id: '1',
            current_grading_period_title: 'The first one',
            totals_for_all_grading_periods_option: true,
            current_period_computed_current_score: 80,
            current_period_computed_current_grade: 'B-',
            computed_current_score: 89,
            computed_current_grade: 'B+',
            type: 'student',
          },
        ],
      },
    ])
  })
})

describe('fetchGradesForGradingPeriod', () => {
  const defaultEnrollment = {
    course_id: '1',
    grades: {
      current_score: 76,
      current_grade: 'C',
    },
    role: 'StudentEnrollment',
    root_account_id: '1',
  }

  it('translates grading period grades to just the ones we care about', async () => {
    server.use(
      http.get('/api/v1/users/self/enrollments', () => {
        return HttpResponse.json([defaultEnrollment])
      }),
    )
    const enrollments = await fetchGradesForGradingPeriod(12)
    expect(enrollments).toEqual([
      {
        courseId: '1',
        score: 76,
        grade: 'C',
      },
    ])
  })

  it("doesn't include score and grade if the grades object is missing", async () => {
    server.use(
      http.get('/api/v1/users/self/enrollments', () => {
        return HttpResponse.json([{...defaultEnrollment, grades: undefined}])
      }),
    )
    const enrollments = await fetchGradesForGradingPeriod(12)
    expect(enrollments).toEqual([
      {
        courseId: '1',
        score: undefined,
        grade: undefined,
      },
    ])
  })
})

describe('getAssignmentGroupTotals', () => {
  it('returns an array of objects that have id, name, and score', () => {
    const data = [
      {
        id: '49',
        name: 'Assignments',
        rules: {},
        group_weight: 0.0,
        assignments: [
          {
            id: 149,
            name: '1',
            points_possible: 10.0,
            grading_type: 'points',
            submission: {
              score: 7.0,
              grade: '7.0',
              late: false,
              excused: false,
              missing: false,
            },
          },
          {
            id: 150,
            name: '2',
            points_possible: 5.0,
            grading_type: 'points',
            submission: {
              score: 5.0,
              grade: '5.0',
              late: false,
              excused: false,
              missing: false,
            },
          },
        ],
      },
    ]
    const totals = getAssignmentGroupTotals(data)
    expect(totals).toHaveLength(1)
    expect(totals[0].id).toBe('49')
    expect(totals[0].name).toBe('Assignments')
    expect(totals[0].score).toBe('80.00%')
  })

  it('returns an array of objects that have id, name, and letter grade as score when Restrict Quantitative Data', () => {
    const data = [
      {
        id: '49',
        name: 'Assignments',
        rules: {},
        group_weight: 0.0,
        assignments: [
          {
            id: 149,
            name: '1',
            points_possible: 10.0,
            grading_type: 'points',
            submission: {
              score: 7.0,
              grade: '7.0',
              late: false,
              excused: false,
              missing: false,
            },
          },
          {
            id: 150,
            name: '2',
            points_possible: 5.0,
            grading_type: 'points',
            submission: {
              score: 5.0,
              grade: '5.0',
              late: false,
              excused: false,
              missing: false,
            },
          },
        ],
      },
    ]
    const totals = getAssignmentGroupTotals(data, null, true, DEFAULT_GRADING_SCHEME)
    expect(totals).toHaveLength(1)
    expect(totals[0].id).toBe('49')
    expect(totals[0].name).toBe('Assignments')
    expect(totals[0].score).toBe('B-')
  })

  it('returns n/a for assignment groups with no assignments', () => {
    const data = [
      {
        id: '49',
        name: 'Assignments',
        rules: {},
        group_weight: 0.0,
        assignments: [],
      },
    ]
    const totals = getAssignmentGroupTotals(data)
    expect(totals[0].score).toBe('n/a')
  })

  it('excludes assignment groups without assignments in provided gradingPeriodId', () => {
    const data = [
      {
        id: '49',
        name: 'Assignments',
        rules: {},
        group_weight: 0.0,
        assignments: [
          {
            id: 149,
            name: '1',
            points_possible: 10.0,
            grading_type: 'points',
            submission: {
              score: 7.0,
              grade: '7.0',
              grading_period_id: 1,
            },
          },
        ],
      },
      {
        id: '55',
        name: 'Papers',
        rules: {},
        group_weight: 0.0,
        assignments: [
          {
            id: 178,
            name: '2',
            points_possible: 10.0,
            grading_type: 'points',
            submission: {
              score: 7.0,
              grade: '7.0',
              grading_period_id: 2,
            },
          },
        ],
      },
    ]
    const totals = getAssignmentGroupTotals(data, 1)
    expect(totals).toHaveLength(1)
    expect(totals[0].name).toBe('Assignments')
  })
})

describe('getAssignmentGrades', () => {
  it('includes assignments from different groups in returned array', () => {
    const data = [
      {
        id: '49',
        name: 'Assignments',
        assignments: [
          {
            id: 149,
            name: '1',
            html_url: 'http://localhost/1',
            due_at: null,
            points_possible: 10.0,
            grading_type: 'points',
          },
        ],
      },
      {
        id: '50',
        name: 'Essays',
        assignments: [
          {
            id: 150,
            name: '2',
            html_url: 'http://localhost/2',
            due_at: '2020-04-18T05:59:59Z',
            points_possible: 10.0,
            grading_type: 'points',
          },
        ],
      },
    ]
    const totals = getAssignmentGrades(data)
    expect(totals).toHaveLength(2)
    expect(totals[0].assignmentName).toBe('2')
    expect(totals[1].assignmentName).toBe('1')
  })

  it('saves unread as true if read_state is unread', () => {
    const data = [
      {
        id: '49',
        name: 'Assignments',
        assignments: [
          {
            id: 149,
            name: '1',
            points_possible: 10.0,
            grading_type: 'points',
            submission: {
              read_state: 'unread',
            },
          },
        ],
      },
    ]
    const totals = getAssignmentGrades(data)
    expect(totals[0].unread).toBeTruthy()
  })

  it('sets hasComments appropriately', () => {
    const data = [
      {
        id: '49',
        assignments: [
          {
            id: 149,
            submission: {
              submission_comments: [
                {
                  id: 1,
                },
              ],
            },
          },
          {
            id: 150,
            submission: {
              submission_comments: [],
            },
          },
          {
            id: 151,
          },
        ],
      },
    ]
    const totals = getAssignmentGrades(data)
    expect(totals.find(({id}) => id === 149).hasComments).toBe(true)
    expect(totals.find(({id}) => id === 150).hasComments).toBe(false)
    expect(totals.find(({id}) => id === 151).hasComments).toBe(false)
  })
})

describe('getTotalGradeStringFromEnrollments', () => {
  it("returns n/a if there's no score or grade", () => {
    const enrollments = [
      {
        user_id: '2',
        grades: {
          current_score: null,
          current_grade: null,
        },
      },
    ]
    expect(getTotalGradeStringFromEnrollments(enrollments, '2')).toBe('n/a')
  })

  it('returns just the B Letter Grade if Restrict Quantitative Data is true', () => {
    const enrollments = [
      {
        user_id: '2',
        grades: {
          current_score: 84,
          current_grade: null,
        },
      },
    ]
    expect(
      getTotalGradeStringFromEnrollments(enrollments, '2', true, DEFAULT_GRADING_SCHEME),
    ).toBe('B')
  })

  it('returns just the F Letter Grade if Restrict Quantitative Data is true', () => {
    const enrollments = [
      {
        user_id: '2',
        grades: {
          current_score: 0,
          current_grade: null,
        },
      },
    ]

    expect(
      getTotalGradeStringFromEnrollments(enrollments, '2', true, DEFAULT_GRADING_SCHEME),
    ).toBe('F')
  })

  it("returns just the percent with 2 decimals if there's no grade", () => {
    const enrollments = [
      {
        user_id: '2',
        grades: {
          current_score: 84,
          current_grade: null,
        },
      },
    ]

    expect(getTotalGradeStringFromEnrollments(enrollments, '2')).toBe('84.00%')
  })

  it('returns formatted score and grade if both exist', () => {
    const enrollments = [
      {
        user_id: '2',
        grades: {
          current_score: 87.34,
          current_grade: 'B+',
        },
      },
    ]
    expect(getTotalGradeStringFromEnrollments(enrollments, '2')).toBe('87.34% (B+)')
  })

  it('finds the correct enrollment if multiple are returned', () => {
    const enrollments = [
      {
        user_id: '1',
        grades: {
          current_score: 1,
        },
      },
      {
        user_id: '2',
        grades: {
          current_score: 2,
        },
      },
      {
        user_id: '3',
        grades: {
          current_score: 3,
        },
      },
    ]
    expect(getTotalGradeStringFromEnrollments(enrollments, '2')).toBe('2.00%')
  })
})

describe('fetchImportantInfos', () => {
  it('returns syllabus objects for each homeroom course', async () => {
    server.use(
      http.get('/api/v1/courses/:courseId', ({params}) => {
        if (params.courseId === '32') {
          return HttpResponse.json({syllabus_body: 'Hello!'})
        }
        if (params.courseId === '35') {
          return HttpResponse.json({syllabus_body: 'Welcome'})
        }
        return HttpResponse.json({})
      }),
    )
    const response = await fetchImportantInfos([
      {
        id: '32',
        shortName: 'Course 1',
        canManage: true,
      },
      {
        id: '35',
        shortName: 'Course 2',
        canManage: false,
      },
    ])

    expect(response[0].courseId).toBe('32')
    expect(response[0].courseName).toBe('Course 1')
    expect(response[0].canEdit).toBe(true)
    expect(response[0].content).toBe('Hello!')

    expect(response[1].courseId).toBe('35')
    expect(response[1].courseName).toBe('Course 2')
    expect(response[1].canEdit).toBe(false)
    expect(response[1].content).toBe('Welcome')
  })

  it("doesn't return data for homerooms with no syllabus content", async () => {
    server.use(
      http.get('/api/v1/courses/:courseId', () => {
        return HttpResponse.json({syllabus_body: null})
      }),
    )
    const response = await fetchImportantInfos([
      {
        id: '32',
        shortName: 'Course 1',
        canManage: true,
      },
    ])
    expect(response).toHaveLength(0)
  })
})