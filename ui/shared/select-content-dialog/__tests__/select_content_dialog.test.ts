/*
 * Copyright (C) 2016 - present Instructure, Inc.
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
  selectContentDialog,
} from '../jquery/select_content_dialog'
import $ from 'jquery'
import 'jquery-migrate' // required
import {registerFixDialogButtonsPlugin} from '@canvas/enhanced-user-content/jquery'

// The tests here, and the code they test, use jQuery's is(":visible") method.
// In JSDOM, elements have no layout so offsetWidth/offsetHeight/getClientRects return 0.
// This mock makes visibility work based on computed CSS display/visibility properties.
function mockVisibility() {
  const isElementVisible = (el: Element): boolean => {
    let node: Element | null = el
    while (node) {
      if (node === document.documentElement) {
        break
      }
      if (!(node instanceof HTMLElement)) {
        return false
      }
      const computedStyle = window.getComputedStyle(node)
      if (computedStyle.display === 'none' || computedStyle.visibility === 'hidden') {
        return false
      }
      node = node.parentElement
    }
    return true
  }

  vi.spyOn($.expr.pseudos, 'visible').mockImplementation(function (el) {
    return isElementVisible(el)
  })

  vi.spyOn(Element.prototype, 'getClientRects').mockImplementation(function (this: Element) {
    if (isElementVisible(this)) {
      return [{} as DOMRect] as unknown as DOMRectList
    }
    return [] as unknown as DOMRectList
  })

  Object.defineProperty(HTMLElement.prototype, 'offsetWidth', {
    configurable: true,
    get(this: HTMLElement) {
      return isElementVisible(this) ? 100 : 0
    },
  })

  Object.defineProperty(HTMLElement.prototype, 'offsetHeight', {
    configurable: true,
    get(this: HTMLElement) {
      return isElementVisible(this) ? 100 : 0
    },
  })
}

beforeAll(() => {
  // Register jQuery plugin needed by dialogs
  registerFixDialogButtonsPlugin()
})

beforeEach(() => {
  document.body.innerHTML = `<div id="fixtures"></div>`
  mockVisibility()
})

afterEach(() => {
  document.body.innerHTML = ``
  vi.restoreAllMocks()
})

describe('SelectContentDialog: Dialog options', () => {
  beforeEach(() => {
    vi.spyOn($.fn, 'dialog')
    $('#fixtures').html("<div id='select_context_content_dialog'></div>")
  })

  afterEach(() => {
    $('.ui-dialog').remove()
    $('#fixtures').html('')
    vi.restoreAllMocks()
  })

  it('opens a dialog with the close button focused', () => {
    selectContentDialog({})
    expect($('.ui-dialog-titlebar-close').is(':focus')).toBe(true)
  })

  it('opens a dialog with the width option', () => {
    const width = 500
    selectContentDialog({width})
    expect($.fn.dialog).toHaveBeenCalledWith(expect.objectContaining({width}))
  })

  it('opens a dialog with the height option', () => {
    const height = 100
    selectContentDialog({height})
    expect($.fn.dialog).toHaveBeenCalledWith(expect.objectContaining({height}))
  })

  it('opens a dialog with the dialog_title option', () => {
    const dialogTitle = 'To be, or not to be?'
    selectContentDialog({dialog_title: dialogTitle})
    expect($.fn.dialog).toHaveBeenCalledWith(expect.objectContaining({title: dialogTitle}))
  })

  it('sets aria-modal attribute when ariaModal option is provided', () => {
    const ariaModal = 'true'
    selectContentDialog({ariaModal})

    // The aria-modal attribute should be set on the dialog container
    const dialogElement = $('#select_context_content_dialog').closest('.ui-dialog')
    expect(dialogElement.attr('aria-modal')).toBe(ariaModal)
  })

  it('does not set aria-modal attribute when ariaModal option is not provided', () => {
    selectContentDialog({})

    // The aria-modal attribute should not be set when option is not provided
    const dialogElement = $('#select_context_content_dialog').closest('.ui-dialog')
    expect(dialogElement.attr('aria-modal')).toBeUndefined()
  })

  it('sets aria-modal attribute to false when ariaModal option is false', () => {
    const ariaModal = 'false'
    selectContentDialog({ariaModal})

    // The aria-modal attribute should be set to false
    const dialogElement = $('#select_context_content_dialog').closest('.ui-dialog')
    expect(dialogElement.attr('aria-modal')).toBe(ariaModal)
  })
})
