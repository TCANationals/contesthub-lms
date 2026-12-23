/*
 * Copyright (C) 2019 - present Instructure, Inc.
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
import * as actions from '../media'
import {fetchMedia} from '../../../rcs/fake'

const sortBy = {sort: 'alphabetical', order: 'asc'}
const searchString = 'hello'

function getInitialState() {
  return {
    media: {
      course: {
        files: [],
        bookmark: null,
        isLoading: false,
        hasMore: true,
      },
    },
    contextType: 'course',
  }
}

describe('Media actions', () => {
  afterEach(() => {
    jest.clearAllMocks()
  })
  describe('fetchMedia', () => {
    it('fetches initial page', () => {
      const dispatchSpy = jest.fn()
      const getState = getInitialState
      actions.fetchInitialMedia(sortBy, searchString)(dispatchSpy, getState)
      expect(dispatchSpy).toHaveBeenCalled()
    })
    it('fetches next page if necessary', () => {
      const dispatchSpy = jest.fn()
      const getState = getInitialState
      actions.fetchNextMedia(sortBy, searchString)(dispatchSpy, getState)
      expect(dispatchSpy).toHaveBeenCalled()
    })
    it('always fetches initial fetch page', () => {
      const dispatchSpy = jest.fn()
      const getState = () => {
        const state = getInitialState()
        state.media.course.hasMore = false
        state.media.course.isLoading = true
        state.media.course.files = [{one: '1'}, {two: '2'}, {three: '3'}]
        return state
      }
      actions.fetchInitialMedia(sortBy, searchString)(dispatchSpy, getState)
      expect(dispatchSpy).toHaveBeenCalled()
    })
    it('fetches if there is more to load', () => {
      const dispatchSpy = jest.fn()
      const getState = () => {
        const state = getInitialState()
        state.media.course.files = [{one: '1'}, {two: '2'}, {three: '3'}]
        state.media.course.hasMore = true
        return state
      }
      actions.fetchNextMedia(sortBy, searchString)(dispatchSpy, getState)
      expect(dispatchSpy).toHaveBeenCalled()
    })
    it('does not fetch if requested but no more to load', () => {
      const dispatchSpy = jest.fn()
      const getState = () => {
        const state = getInitialState()
        state.media.course.files = [{one: '1'}, {two: '2'}, {three: '3'}]
        state.media.course.hasMore = false
        return state
      }
      actions.fetchNextMedia(sortBy, searchString)(dispatchSpy, getState)
      expect(dispatchSpy).not.toHaveBeenCalled()
    })
    it('fetches media', async () => {
      const fetchMediaSpy = jest.fn(fetchMedia)
      const dispatchSpy = jest.fn()
      const getState = () => {
        const state = getInitialState()
        state.source = {
          fetchMedia: fetchMediaSpy,
        }
        return state
      }
      await actions.fetchMedia(sortBy, searchString)(dispatchSpy, getState)
      expect(dispatchSpy).toHaveBeenCalledWith({
        type: actions.REQUEST_MEDIA,
        payload: {contextType: 'course'},
      })
      expect(fetchMediaSpy).toHaveBeenCalled()
    })
  })
  describe('requestInitialMedia', () => {
    it('returns the action object', () => {
      expect(actions.requestInitialMedia('course')).toEqual({
        type: actions.REQUEST_INITIAL_MEDIA,
        payload: {contextType: 'course'},
      })
    })
  })
  describe('requestMedia', () => {
    it('returns the action object', () => {
      expect(actions.requestMedia('course')).toEqual({
        type: actions.REQUEST_MEDIA,
        payload: {contextType: 'course'},
      })
    })
  })
  describe('receiveMedia', () => {
    it('returns the action object', () => {
      const fetchResponse = {
        files: [{one: 1}],
        bookmark: 'anotherurl',
      }
      expect(actions.receiveMedia({response: fetchResponse, contextType: 'course'})).toEqual({
        type: actions.RECEIVE_MEDIA,
        payload: {
          files: [{one: 1}],
          bookmark: 'anotherurl',
          contextType: 'course',
        },
      })
    })
  })
  describe('failMedia', () => {
    it('returns the action object', () => {
      expect(actions.failMedia({error: 'whoops', contextType: 'course'})).toEqual({
        type: actions.FAIL_MEDIA,
        payload: {
          error: 'whoops',
          contextType: 'course',
        },
      })
    })
  })
})
