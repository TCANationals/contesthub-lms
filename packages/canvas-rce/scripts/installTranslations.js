#!/usr/bin/env node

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

/*
 * For each locale there are 2 files we need. One is a .json file with the RCE
 * translations that's managed by the canvas-lms translation process and lives in
 * @instructure/translations. The other is a .js file downloaded from
 * https://www.tiny.cloud/get-tiny/language-packages/.
 * The generated files in src/translations/locales are checked in. The Spanish
 * file imports its TinyMCE pack; English is built into TinyMCE.
 */

const fs = require('fs')
const path = require('path')
const {getTranslationList, readTranslationFile} = require('@instructure/translations')
const {editorLanguage} = require('../src/rce/editorLanguage.js')

// Here we go.
installTranslations()
  .then(() => {
    console.log('Translations installed.')
    process.exit(0)
  })
  .catch(err => {
    console.error('Failed installing translations', err)
    process.exit(1)
  })

// The driver that does all the work.
async function installTranslations() {
  const canvasTranslations = await getTranslationList('canvas-rce')
  const locales = canvasTranslations.map(t => t.replace('.json', ''))
  removeStaleTranslationFiles(locales)

  for (const basename of locales) {
    const filepath = path.resolve(__dirname, `../src/translations/locales/${basename}.js`)
    const content = localeFileContent(basename, editorLanguage(basename))
    fs.writeFileSync(filepath, content, {flag: 'w'})
  }
}

// if there are any existing src/translations/locales files
// for locales no longer in the new list, remove them
function removeStaleTranslationFiles(locales) {
  const newLocalesFiles = locales.map(l => `${l}.js`)
  const localesDir = path.resolve(__dirname, '../src/translations/locales')
  const curLocalesFiles = fs.readdirSync(localesDir)
  const staleFiles = curLocalesFiles.filter(f => !newLocalesFiles.includes(f))
  for (const f of staleFiles) {
    fs.rmSync(path.resolve(localesDir, f))
  }
}

const copyright = `/*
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
`

function localeFileContent(canvasLocale, tinyLocale) {
  const localeData = readTranslationFile('canvas-rce', canvasLocale)

  const preface = `${copyright}
import formatMessage from '../../format-message'
`
  const tinyimport = tinyLocale
    ? `import '../tinymce/${tinyLocale}'
`
    : ''

  const rceLocaleDef = `
const locale = ${localeData}
`

  const trailer = `
formatMessage.addLocale({${canvasLocale}: locale})
`

  return `${preface}${tinyimport}${rceLocaleDef}${trailer}`
}
