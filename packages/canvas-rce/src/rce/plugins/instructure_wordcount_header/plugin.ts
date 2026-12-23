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

import tinymce from 'tinymce'
import formatMessage from '../../../format-message'

const clickCallbackPromise = import('../instructure_wordcount/clickCallback')

function formatWordCount(count: number): string {
  return formatMessage(
    `{count, plural,
       =0 {0 words}
      one {1 word}
    other {# words}
  }`,
    {count},
  )
}

tinymce.PluginManager.add('instructure_wordcount_header', function (ed) {
  let words = 0
  ed.on('wordCountUpdate', ({wordCount}) => {
    words = wordCount.words
  })
  ed.addCommand('instructureWordCountHeader', () => {
    clickCallbackPromise.then(module => module.default(ed, document, {skipEditorFocus: false}))
  })

  ed.ui.registry.addButton('instructure_wordcount_header', {
    text: formatWordCount(0),
    tooltip: formatMessage('View word and character counts'),
    onAction: () => ed.execCommand('instructureWordCountHeader'),
    onSetup(api) {
      // A toolbar button can mount after the initial count, or remount in the overflow.
      const update = () => api.setText(formatWordCount(words))
      update()
      ed.on('wordCountUpdate', update)
      return () => ed.off('wordCountUpdate', update)
    },
  })
})
