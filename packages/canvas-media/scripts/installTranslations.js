#!/usr/bin/env node
/* eslint-disable import/no-nodejs-modules */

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
 * The generated files in src/translations/locales are checked in.
 */

const fs = require('fs')
const path = require('path')
const {getTranslationList, readTranslationFile} = require('@instructure/translations')

const PACKAGE_NAME = 'canvas-media'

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
  const canvasTranslations = await getTranslationList(PACKAGE_NAME)
  const canvasLocaleFileBasenames = canvasTranslations.map(t => t.replace('.json', ''))
  // We copy the translations over for users of our npm package.
  copyCanvasTranslations(canvasLocaleFileBasenames)
}

// there's one file in src/translations/locales for each canvas locale
function copyCanvasTranslations(canvasLocaleFileBasenames) {
  removeStaleTranslationFiles(canvasLocaleFileBasenames)

  for (const basename of canvasLocaleFileBasenames) {
    const filepath = path.resolve(
      __dirname,
      path.join('../src/translations/locales', `${basename}.js`),
    )
    const content = localeFileContent(basename)
    fs.writeFileSync(filepath, content, {flag: 'w'})
  }
}

// if there are any existing src/translations/locales files
// for locales no longer in the new list, remove them
function removeStaleTranslationFiles(locales) {
  const newLocalesFiles = locales.map(l => `${l}.js`)
  const curLocalesFiles = fs.readdirSync(path.resolve(__dirname, `../src/translations/locales`))
  const staleFiles = curLocalesFiles.filter(f => !newLocalesFiles.includes(f))
  for (const f of staleFiles) {
    fs.rmSync(path.resolve(__dirname, path.join('../src/translations/locales/', f)))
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

// the content of the file being generated in copyCanvasTranslations
function localeFileContent(canvasLocale) {
  const localeData = readTranslationFile(PACKAGE_NAME, canvasLocale)

  const preface = `${copyright}
import formatMessage from '../../format-message'
`

  const localeDef = `
const locale = ${localeData}
`

  const trailer = `
formatMessage.addLocale({${canvasLocale}: locale})
`

  return `${preface}${localeDef}${trailer}`
}
