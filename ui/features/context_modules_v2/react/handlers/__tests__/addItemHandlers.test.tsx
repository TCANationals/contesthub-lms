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

import {
  prepareModuleItemData,
  buildFormData,
  createNewItemApiPath,
  sharedHandleFileDrop,
  createNewItem,
} from '../addItemHandlers'
import {http, HttpResponse} from 'msw'
import {setupServer} from 'msw/node'

const server = setupServer()

describe('addItemHandlers', () => {
  describe('prepareModuleItemData', () => {
    it('should prepare module item data', () => {
      const itemData = {
        type: 'assignment',
        itemCount: 1,
        indentation: 0,
        textHeaderValue: 'Assignment',
        externalUrlName: 'External URL',
        externalUrlValue: 'https://example.com',
        externalUrlNewTab: false,
        selectedItem: null,
        selectedTabIndex: 0,
      }
      const result = prepareModuleItemData('moduleId', itemData)
      expect(result).toEqual({
        'item[type]': 'assignment',
        'item[position]': 2,
        'item[indent]': 0,
        'content_details[]': 'items',
        type: 'assignment',
        new_tab: 0,
        graded: 0,
        _method: 'POST',
      })
    })

    it('should prepare module item data for classic quiz', () => {
      const itemData = {
        type: 'quiz',
        itemCount: 1,
        indentation: 0,
        textHeaderValue: 'Quiz',
        externalUrlName: 'External URL',
        externalUrlValue: 'https://example.com',
        externalUrlNewTab: false,
        selectedItem: null,
        selectedTabIndex: 0,
      }
      const result = prepareModuleItemData('moduleId', itemData)
      expect(result).toEqual({
        'item[type]': 'quiz',
        'item[position]': 2,
        'item[indent]': 0,
        'content_details[]': 'items',
        type: 'quiz',
        new_tab: 0,
        graded: 0,
        _method: 'POST',
      })
    })

    it('should prepare module item data for page', () => {
      const itemData = {
        type: 'page',
        itemCount: 1,
        indentation: 0,
        textHeaderValue: 'Page',
        externalUrlName: 'External URL',
        externalUrlValue: 'https://example.com',
        externalUrlNewTab: false,
        selectedItem: null,
        selectedTabIndex: 0,
      }
      const result = prepareModuleItemData('moduleId', itemData)
      expect(result).toEqual({
        'item[type]': 'page',
        'item[position]': 2,
        'item[indent]': 0,
        'content_details[]': 'items',
        type: 'page',
        new_tab: 0,
        graded: 0,
        _method: 'POST',
      })
    })

    it('should prepare module item data for text sub headers', () => {
      const itemData = {
        type: 'context_module_sub_header',
        itemCount: 1,
        indentation: 0,
        textHeaderValue: 'Text Sub Header',
        externalUrlName: 'External URL',
        externalUrlValue: 'https://example.com',
        externalUrlNewTab: false,
        selectedItem: null,
        selectedTabIndex: 0,
      }
      const result = prepareModuleItemData('moduleId', itemData)
      expect(result).toEqual({
        'item[type]': 'context_module_sub_header',
        'item[id]': 'new',
        'item[title]': 'Text Sub Header',
        title: 'Text Sub Header',
        'item[position]': 2,
        'item[indent]': 0,
        'content_details[]': 'items',
        type: 'context_module_sub_header',
        new_tab: 0,
        graded: 0,
        _method: 'POST',
      })
    })

    it('should prepare module item data for external url', () => {
      const itemData = {
        type: 'external_url',
        itemCount: 1,
        indentation: 0,
        textHeaderValue: 'External URL',
        externalUrlName: 'External URL',
        externalUrlValue: 'https://example.com',
        externalUrlNewTab: false,
        selectedItem: null,
        selectedTabIndex: 0,
      }
      const result = prepareModuleItemData('moduleId', itemData)
      expect(result).toEqual({
        'item[type]': 'external_url',
        'item[id]': 'new',
        'item[title]': 'External URL',
        title: 'External URL',
        'item[position]': 2,
        'item[indent]': 0,
        'item[new_tab]': '0',
        'item[url]': 'https://example.com',
        'content_details[]': 'items',
        type: 'external_url',
        new_tab: 0,
        graded: 0,
        _method: 'POST',
        url: 'https://example.com',
      })
    })
  })

  describe('buildFormData', () => {
    it('should build form data', () => {
      const type = 'assignment'
      const newItemName = 'New Assignment'
      const result = buildFormData(type, newItemName, '')
      const formData = new FormData()
      formData.append('item[id]', 'new')
      formData.append('item[title]', newItemName)
      formData.append('assignment[title]', newItemName)
      expect(result).toEqual(formData)
    })

    it('should build form data for quiz', () => {
      const type = 'quiz'
      const newItemName = 'New Quiz'
      const result = buildFormData(type, newItemName, '')
      const formData = new FormData()
      formData.append('item[id]', 'new')
      formData.append('item[title]', newItemName)
      formData.append('quiz[title]', newItemName)
      formData.append('quiz[assignment_group_id]', '')
      expect(result).toEqual(formData)
    })

    it('should build form data for page', () => {
      const type = 'page'
      const newItemName = 'New Page'
      const result = buildFormData(type, newItemName, '')
      const formData = new FormData()
      formData.append('item[id]', 'new')
      formData.append('item[title]', newItemName)
      formData.append('wiki_page[title]', newItemName)
      expect(result).toEqual(formData)
    })

  })

  describe('createNewItemApiPath', () => {
    it('should return correct API path', () => {
      const type = 'assignment'
      const courseId = '1'
      const result = createNewItemApiPath(type, courseId)
      expect(result).toEqual('/courses/1/assignments')
    })

    it('should return correct API path for classic quiz engine', () => {
      const type = 'quiz'
      const courseId = '1'
      const result = createNewItemApiPath(type, courseId)
      expect(result).toEqual('/courses/1/quizzes')
    })

    it('should return correct API path for page', () => {
      const type = 'page'
      const courseId = '1'
      const result = createNewItemApiPath(type, courseId)
      expect(result).toEqual('/api/v1/courses/1/pages')
    })
  })

  describe('sharedHandleFileDrop', () => {
    const dummyFile = new File(['hello'], 'hello.txt', {type: 'text/plain'})

    it('should call onChange and dispatch with File object', () => {
      const dummyFile = new File(['content'], 'test.txt', {type: 'text/plain'})
      const onChange = vi.fn()
      const dispatch = vi.fn()

      sharedHandleFileDrop([dummyFile], {onChange, dispatch})

      expect(onChange).toHaveBeenCalledWith('file', dummyFile)
      expect(dispatch).toHaveBeenCalledWith({
        type: 'SET_NEW_ITEM',
        field: 'file',
        value: dummyFile,
      })
    })

    it('should not call onChange or dispatch when given DataTransferItem', () => {
      const onChange = vi.fn()
      const dispatch = vi.fn()

      const mockItem: DataTransferItem = {
        kind: 'file',
        type: 'text/plain',
        getAsFile: () => dummyFile,
        getAsString: vi.fn(),
        webkitGetAsEntry: vi.fn(),
      }

      sharedHandleFileDrop([mockItem], {onChange, dispatch})

      expect(onChange).not.toHaveBeenCalled()
      expect(dispatch).not.toHaveBeenCalled()
    })

    it('should do nothing when no accepted files are provided', () => {
      const setFile = vi.fn()
      const onChange = vi.fn()
      const dispatch = vi.fn()

      sharedHandleFileDrop([], {onChange, dispatch})

      expect(setFile).not.toHaveBeenCalled()
      expect(onChange).not.toHaveBeenCalled()
    })
  })

  describe('createNewItem', () => {
    afterAll(() => {
      server.resetHandlers()
      server.close()
    })

    it('should create new item for classic quiz engine', async () => {
      const courseId = '1'
      const type = 'quiz'
      const newItemName = 'Classic Quiz'
      const responseData = {id: '123', title: newItemName}

      server.use(
        http.post('/courses/1/quizzes', () => {
          return HttpResponse.json({quiz: responseData})
        }),
      )
      server.listen()

      const result = await createNewItem(type, courseId, newItemName, '')
      expect(result).toEqual(responseData)
    })

  })
})
